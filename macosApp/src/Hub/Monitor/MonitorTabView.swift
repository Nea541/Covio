import SwiftUI

/// 实时监控。设备控制优先，下一行显示资源占用，末行显示传输速率。
///
/// 页面只在自己出现时运行采样任务。`HubView` 切到别的页后，SwiftUI 会取消
/// `.task`，采样器随之停止。
struct MonitorTabView: View {
    let language: AppLanguage
    let powerModel: (any PowerManagementModel)?
    let runtime: AppRuntime?
    let popoverCoordinator: HubPopoverCoordinator?
    private let runsSampling: Bool
    private let powerPopoverInitiallyPresented: Bool
    private let displayPopoverInitiallyPresented: Bool
    private let screenPowerRequest: ScreenPowerSearchRequest?
    private let onConsumeScreenPowerRequest: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var snapshot: MonitorSnapshot
    @State private var history: MonitorHistory
    @State private var powerHistory = MonitorPowerHistory()
    @State private var sampler = MonitorSampler()
    @State private var reportPresented = false
    @StateObject private var fanControlModel = MonitorFanControlModel()

    init(
        language: AppLanguage,
        powerModel: (any PowerManagementModel)? = nil,
        runtime: AppRuntime? = nil,
        popoverCoordinator: HubPopoverCoordinator? = nil,
        initialSnapshot: MonitorSnapshot = .empty,
        initialHistory: MonitorHistory = MonitorHistory(),
        initialPowerHistory: MonitorPowerHistory = MonitorPowerHistory(),
        runsSampling: Bool = true,
        powerPopoverInitiallyPresented: Bool = false,
        displayPopoverInitiallyPresented: Bool = false,
        screenPowerRequest: ScreenPowerSearchRequest? = nil,
        onConsumeScreenPowerRequest: @escaping (Int) -> Void = { _ in }
    ) {
        self.language = language
        self.powerModel = powerModel ?? runtime
        self.runtime = runtime
        self.popoverCoordinator = popoverCoordinator
        self.runsSampling = runsSampling
        self.powerPopoverInitiallyPresented = powerPopoverInitiallyPresented
        self.displayPopoverInitiallyPresented = displayPopoverInitiallyPresented
        self.screenPowerRequest = screenPowerRequest
        self.onConsumeScreenPowerRequest = onConsumeScreenPowerRequest
        #if DEBUG
        if !runsSampling {
            _fanControlModel = StateObject(wrappedValue: MonitorFanControlModel(
                previewConfiguration: .defaultValue, availability: .ready
            ))
        }
        #endif
        _snapshot = State(initialValue: initialSnapshot)
        _history = State(initialValue: initialHistory)
        _powerHistory = State(initialValue: initialPowerHistory)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MacTheme.space4) {
            toolbarRow
            HStack(spacing: MacTheme.space4) {
                powerCard
                displayCard
                fanCard
            }
            HStack(spacing: MacTheme.space4) {
                cpuCard
                gpuCard
                memoryCard
            }
            HStack(spacing: MacTheme.space4) {
                diskCard
                networkCard
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task {
            fanControlModel.updateGlobalHelperStatus(runtime?.helperStatus ?? powerModel?.helperStatus)
            guard runsSampling else { return }
            await runSamples()
        }
        .task {
            guard runsSampling else { return }
            await runPowerSamples()
        }
        .sheet(isPresented: $reportPresented) {
            if let reportModel = runtime?.monitorHistoryReport {
                MonitorReportView(model: reportModel, language: language)
            }
        }
        .onChange(of: runtime?.helperStatus) { _, _ in
            fanControlModel.updateGlobalHelperStatus(runtime?.helperStatus ?? powerModel?.helperStatus)
        }
    }

    private var toolbarRow: some View {
        HStack(spacing: MacTheme.space4) {
            if snapshot.sampledAt == .distantPast {
                Label(ContractCopy.copyMonitorPowerHistoryAccumulating.text(for: language),
                      systemImage: "clock")
            } else {
                HStack(spacing: 7) {
                    Circle().fill(.green).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(ContractCopy.copyMonitorLive.text(for: language)).fontWeight(.semibold)
                    Text(snapshot.sampledAt, format: .dateTime.hour().minute().second())
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Divider().frame(height: 14)
                Label {
                    HStack(spacing: 4) {
                        Text(ContractCopy.copyMonitorThermal.text(for: language))
                        Text(thermalLabel.text(for: language)).fontWeight(.medium)
                    }
                } icon: {
                    Image(systemName: "thermometer.medium")
                }
                .foregroundStyle(thermalColor)
                .accessibilityElement(children: .combine)
                if let cpu = snapshot.cpu {
                    Label {
                        HStack(spacing: 4) {
                            Text(ContractCopy.copyMonitorUptime.text(for: language))
                            Text(MonitorFormat.duration(cpu.uptime)).monospacedDigit()
                        }
                    } icon: {
                        Image(systemName: "clock")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if runtime?.monitorHistoryReport != nil || !runsSampling {
                Button { reportPresented = true } label: {
                    Label(ContractCopy.copyMonitorReportOpen.text(for: language),
                          systemImage: "chart.xyaxis.line")
                }
                .buttonStyle(.bordered)
                .allowsHitTesting(runtime?.monitorHistoryReport != nil)
                .accessibilityHint(ContractCopy.copyMonitorReportSummary.text(for: language))
            }
        }
        .font(.callout)
        .frame(height: HubMetrics.monitorToolbarHeight)
    }

    private var thermalLabel: LocalizedCopy {
        switch snapshot.thermal {
        case .nominal: ContractCopy.copyMonitorThermalNominal
        case .fair: ContractCopy.copyMonitorThermalFair
        case .serious: ContractCopy.copyMonitorThermalSerious
        case .critical: ContractCopy.copyMonitorThermalCritical
        }
    }

    private var thermalColor: Color {
        switch snapshot.thermal {
        case .nominal: .secondary
        case .fair: MacTheme.warningText
        case .serious, .critical: MacTheme.errorText
        }
    }

    // MARK: - 采样

    private func runSamples() async {
        while !Task.isCancelled {
            let next = await sampler.sample()
            guard !Task.isCancelled else { break }
            await MainActor.run {
                snapshot = next
                if let fan = next.fan {
                    fanControlModel.updatePowerSource(next.fanPowerSource, reading: fan)
                }
                history.append(
                    next,
                    fanControlTemperature: next.fan.flatMap {
                        fanControlModel.configuration.controlTemperature(in: $0)
                    }
                )
            }
            do {
                try await Task.sleep(for: .seconds(MonitorCadence.interval(for: next)))
            } catch {
                break
            }
        }
    }

    /// 电源数据独立刷新。耗电窗口内部每 10 秒扫描一次进程。
    private func runPowerSamples() async {
        while !Task.isCancelled {
            let power = await sampler.samplePowerOnly()
            guard !Task.isCancelled else { break }
            await MainActor.run {
                snapshot = snapshot.replacingPower(power)
                if let fan = snapshot.fan {
                    fanControlModel.updatePowerSource(snapshot.fanPowerSource, reading: fan)
                }
                powerHistory.append(power)
            }
            do {
                try await Task.sleep(for: .seconds(MonitorPowerFormat.powerRefreshSeconds))
            } catch {
                break
            }
        }
    }

    // MARK: - 卡片

    @ViewBuilder
    private var cpuCard: some View {
        if let cpu = snapshot.cpu {
            MonitorGaugeCard(
                kind: .cpu,
                value: MonitorFormat.percent(cpu.usage),
                history: history.cpu,
                accent: MonitorCardKind.cpu.accent,
                language: language,
                perCore: cpu.perCore,
                details: [
                    .init(ContractCopy.copyMonitorLoad1.text(for: language), MonitorFormat.load(cpu.loadAverage)),
                    .init(ContractCopy.copyMonitorCores.text(for: language), "\(cpu.coreCount)"),
                ]
            )
        } else {
            MonitorUnavailableCard(kind: .cpu, language: language)
        }
    }

    @ViewBuilder
    private var gpuCard: some View {
        if let gpu = snapshot.gpu {
            MonitorGaugeCard(
                kind: .gpu,
                value: MonitorFormat.percent(gpu.usage),
                history: history.gpu,
                accent: MonitorCardKind.gpu.accent,
                language: language,
                perCore: nil,
                details: [
                    .init(ContractCopy.copyMonitorGpuMemory.text(for: language), MonitorFormat.bytes(gpu.memoryUsed)),
                    .init(ContractCopy.copyMonitorGpuDevice.text(for: language), gpu.model),
                ]
            )
        } else {
            MonitorUnavailableCard(kind: .gpu, language: language)
        }
    }

    @ViewBuilder
    private var memoryCard: some View {
        if let memory = snapshot.memory, memory.total > 0 {
            let fraction = memory.used / memory.total
            MonitorGaugeCard(
                kind: .memory,
                value: MonitorFormat.percent(fraction),
                history: history.memory,
                accent: memory.pressure == .critical ? MacTheme.errorText
                    : memory.pressure == .warning ? MacTheme.warningText : MonitorCardKind.memory.accent,
                language: language,
                perCore: nil,
                details: [
                    .init(ContractCopy.copyMonitorMemoryUsed.text(for: language), MonitorFormat.bytes(memory.used)),
                    .init(ContractCopy.copyMonitorMemoryTotal.text(for: language), MonitorFormat.bytes(memory.total)),
                    .init(ContractCopy.copyMonitorMemorySwap.text(for: language), MonitorFormat.bytes(memory.swapUsed)),
                    .init(ContractCopy.copyMonitorMemoryPressure.text(for: language), pressureText(memory.pressure)),
                ]
            )
        } else {
            MonitorUnavailableCard(kind: .memory, language: language)
        }
    }

    @ViewBuilder
    private var diskCard: some View {
        if let disk = snapshot.disk, disk.total > 0 {
            MonitorDiskCard(disk: disk, history: history, language: language)
        } else {
            MonitorUnavailableCard(kind: .disk, language: language)
        }
    }

    private var powerCard: some View {
        MonitorPowerCard(
            power: snapshot.power ?? .empty,
            history: powerHistory,
            language: language,
            reduceMotion: reduceMotion,
            powerModel: powerModel,
            popoverCoordinator: popoverCoordinator,
            popoverInitiallyPresented: powerPopoverInitiallyPresented,
            screenPowerRequest: screenPowerRequest,
            onConsumeScreenPowerRequest: onConsumeScreenPowerRequest,
            onOpenApp: openApplication
        )
    }

    @ViewBuilder
    private var fanCard: some View {
        if let fan = snapshot.fan, !fan.units.isEmpty {
            MonitorFanCard(
                reading: fan,
                temperatureHistory: history.fanTemperature,
                language: language,
                model: fanControlModel,
                popoverCoordinator: popoverCoordinator
            )
        }
    }

    private var displayCard: some View {
        MonitorDisplayCard(
            display: snapshot.display ?? .empty,
            language: language,
            powerModel: powerModel,
            popoverCoordinator: popoverCoordinator,
            popoverInitiallyPresented: displayPopoverInitiallyPresented
        )
    }

    @ViewBuilder
    private var networkCard: some View {
        if let network = snapshot.network {
            MonitorTransferCard(
                kind: .network, language: language, info: network.interfaceName,
                primary: .init(label: ContractCopy.copyMonitorNetworkDownload, symbol: "arrow.down",
                               current: network.downloadRate, history: history.download, color: .blue),
                secondary: .init(label: ContractCopy.copyMonitorNetworkUpload, symbol: "arrow.up",
                                 current: network.uploadRate, history: history.upload, color: .teal)
            )
        } else {
            MonitorUnavailableCard(kind: .network, language: language)
        }
    }

    private func pressureText(_ pressure: MonitorSnapshot.MemoryPressure) -> String {
        switch pressure {
        case .normal: ContractCopy.copyMonitorMemoryPressureNormal.text(for: language)
        case .warning: ContractCopy.copyMonitorMemoryPressureWarning.text(for: language)
        case .critical: ContractCopy.copyMonitorMemoryPressureCritical.text(for: language)
        }
    }

    private func openApplication(at path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.openApplication(
            at: url,
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, _ in }
    }
}

// MARK: - 卡片种类

enum MonitorCardKind {
    case cpu
    case gpu
    case memory
    case disk
    case network
    case power
    case display
    case fan

    var title: LocalizedCopy {
        switch self {
        case .cpu: ContractCopy.copyMonitorTitleCpu
        case .gpu: ContractCopy.copyMonitorTitleGpu
        case .memory: ContractCopy.copyMonitorTitleMemory
        case .disk: ContractCopy.copyMonitorTitleDisk
        case .network: ContractCopy.copyMonitorTitleNetwork
        case .power: ContractCopy.copyMonitorTitleBattery
        case .display: ContractCopy.copyMonitorTitleDisplay
        case .fan: ContractCopy.copyMonitorFanTitle
        }
    }

    var symbolName: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up.fill"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .power: "powerplug.fill"
        case .display: "display"
        case .fan: "fanblades.fill"
        }
    }

    var accent: Color {
        switch self {
        case .cpu: .blue
        case .gpu: .purple
        case .memory: .teal
        case .disk: .orange
        case .network: .blue
        case .power: .mint
        case .display: .indigo
        case .fan: .orange
        }
    }

    var height: CGFloat {
        switch self {
        case .power, .display, .fan: HubMetrics.monitorCardHeight
        case .cpu, .gpu, .memory: HubMetrics.monitorPerformanceHeight
        case .disk, .network: HubMetrics.monitorTransferHeight
        }
    }
}

// MARK: - 电源卡片

private struct MonitorPowerCard: View {
    let power: MonitorSnapshot.Power
    let history: MonitorPowerHistory
    let language: AppLanguage
    let reduceMotion: Bool
    let powerModel: (any PowerManagementModel)?
    let popoverCoordinator: HubPopoverCoordinator?
    let popoverInitiallyPresented: Bool
    let screenPowerRequest: ScreenPowerSearchRequest?
    let onConsumeScreenPowerRequest: (Int) -> Void
    let onOpenApp: (String) -> Void

    @AppStorage("monitor.power.detailsExpanded") private var detailsExpanded = false
    @State private var detailsPresented = false
    @State private var screenPowerTarget: ScreenPowerControlTarget = .currentState
    @State private var popoverID = UUID().uuidString
    @State private var chargingPulse = false
    @FocusState private var isFocused: Bool

    private var lowBattery: Bool {
        guard let percent = power.batteryPercent else { return false }
        return percent < MonitorPowerFormat.lowBatteryPercent
    }

    private var criticalBattery: Bool {
        guard let percent = power.batteryPercent else { return false }
        return percent < MonitorPowerFormat.criticalBatteryPercent
    }

    private var highTemperature: Bool {
        guard let value = power.temperatureCelsius else { return false }
        return value >= MonitorPowerFormat.highTemperatureCelsius
    }

    private var accent: Color {
        switch power.supply {
        case .charging, .adapter:
            MacTheme.successText
        case .battery:
            lowBattery ? MacTheme.errorText : MacTheme.brand
        case .unknown:
            MacTheme.textSecondary
        }
    }

    private var temperatureAccent: Color {
        highTemperature ? MacTheme.errorText : MacTheme.warningText
    }

    private var statusText: String {
        switch power.supply {
        case .battery: ContractCopy.copyMonitorPowerStateBattery.text(for: language)
        case .charging: ContractCopy.copyMonitorStateCharging.text(for: language)
        case .adapter: ContractCopy.copyMonitorPowerStateConnected.text(for: language)
        case .unknown: ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var configuredLimit: String? {
        guard power.hasBattery, let model = powerModel as? any ChargeLimitControlModel,
              model.chargeLimitEnabled else { return nil }
        return "\(ContractCopy.copyMonitorPowerChargeLimitTitle.text(for: language))  \(model.chargeLimitPercent)%"
    }

    private var detailActionText: String {
        if detailsPresented {
            return powerModel == nil
                ? ContractCopy.copyMonitorPowerDetailsCollapse.text(for: language)
                : ContractCopy.copyMonitorPowerDetailsCollapseSettings.text(for: language)
        }
        return powerModel == nil
            ? ContractCopy.copyMonitorPowerDetailsExpand.text(for: language)
            : ContractCopy.copyMonitorPowerDetailsExpandSettings.text(for: language)
    }

    var body: some View {
        Button {
            toggleDetails()
        } label: {
            MonitorCardShell(
                kind: .power,
                accent: accent,
                language: language,
                combinesAccessibility: false,
                action: detailActionText,
                expanded: detailsPresented
            ) {
                HStack(spacing: MacTheme.space4) {
                    if power.hasBattery {
                        MonitorPowerRing(fraction: batteryFraction, accent: accent, value: batteryValue,
                                         isCharging: power.supply == .charging, chargingPulse: chargingPulse,
                                         reduceMotion: reduceMotion)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(statusText).font(.headline)
                        if let warning = warningHint {
                            Label(warning.text, systemImage: warning.symbol)
                                .font(.caption).foregroundStyle(warning.color)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let configuredLimit {
                            Text(configuredLimit)
                                .font(.callout).monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 9) {
                            Label(MonitorPowerFormat.watts(power.watts), systemImage: "bolt.fill")
                                .foregroundStyle(accent)
                            if power.hasBattery {
                                Label(MonitorPowerFormat.temperature(power.temperatureCelsius),
                                      systemImage: "thermometer.medium")
                                    .foregroundStyle(temperatureAccent)
                            }
                        }
                        .font(.callout.weight(.medium)).monospacedDigit()
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                MonitorPowerDualLineChart(
                    powerValues: history.recentPower.map(Optional.some),
                    temperatureValues: power.hasBattery ? history.recentTemperature.map(Optional.some) : [],
                    powerAccent: accent, temperatureAccent: temperatureAccent,
                    emptyText: ContractCopy.copyMonitorPowerHistoryAccumulating.text(for: language)
                )
                .frame(height: 39)
                .help(ContractCopy.copyMonitorPowerTrendWindow.text(for: language))
            }
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .onKeyPress(.return) {
            toggleDetails()
            return .handled
        }
        .onKeyPress(.space) {
            toggleDetails()
            return .handled
        }
        .onAppear {
            if let screenPowerRequest {
                screenPowerTarget = screenPowerRequest.target
                setDetailsPresented(true)
                onConsumeScreenPowerRequest(screenPowerRequest.id)
            } else {
                setDetailsPresented(popoverInitiallyPresented || shouldRestoreStoredPresentation)
            }
        }
        .onChange(of: screenPowerRequest?.id) { _, _ in
            guard let screenPowerRequest else { return }
            screenPowerTarget = screenPowerRequest.target
            setDetailsPresented(true)
            onConsumeScreenPowerRequest(screenPowerRequest.id)
        }
        .onChange(of: detailsPresented) { _, presented in
            detailsExpanded = presented
            if !presented {
                popoverCoordinator?.setPresented(false, id: popoverID)
            }
        }
        .onChange(of: popoverCoordinator?.dismissalRequest) { _, _ in
            setDetailsPresented(false)
        }
        .popover(isPresented: $detailsPresented, arrowEdge: .trailing) {
            Group {
                if let powerModel {
                    ScreenPowerControlPanel(
                        model: powerModel,
                        onClose: { setDetailsPresented(false) },
                        initialTarget: screenPowerTarget
                    )
                } else {
                    MonitorPowerDetailPanel(
                        power: power,
                        history: history,
                        language: language,
                        onOpenApp: onOpenApp,
                        onClose: { setDetailsPresented(false) }
                    )
                }
            }
            .onAppear {
                popoverCoordinator?.setPresented(true, id: popoverID)
            }
            .onDisappear {
                popoverCoordinator?.setPresented(false, id: popoverID)
            }
        }
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: MacTheme.cardRadius, style: .continuous)
                    .stroke(MacTheme.focusRing, lineWidth: 2)
                    .padding(1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(detailActionText)
        .onDisappear {
            popoverCoordinator?.setPresented(false, id: popoverID)
        }
        .task(id: power.supply) {
            chargingPulse = false
            guard power.supply == .charging, !reduceMotion else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.7)) {
                    chargingPulse.toggle()
                }
                do {
                    try await Task.sleep(for: .milliseconds(700))
                } catch {
                    break
                }
            }
        }
    }

    private var accessibilityLabel: String {
        let percent = MonitorPowerFormat.percent(power.batteryPercent)
        let readings = [ContractCopy.copyMonitorTitleBattery.text(for: language), statusText,
                        power.hasBattery ? percent : nil, MonitorPowerFormat.watts(power.watts),
                        power.hasBattery ? MonitorPowerFormat.temperature(power.temperatureCelsius) : nil,
                        warningHint?.text ?? configuredLimit]
        return readings.compactMap { $0 }.joined(separator: ", ")
    }

    private func toggleDetails() {
        if !detailsPresented {
            screenPowerTarget = .currentState
        }
        setDetailsPresented(!detailsPresented)
    }

    private var shouldRestoreStoredPresentation: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["COVIO_MONITOR_PREVIEW"] != "1" && detailsExpanded
        #else
        detailsExpanded
        #endif
    }

    /// 同时更新 Popover 与协调器。先登记再等窗口出现，避免指针事件抢先启动收起。
    private func setDetailsPresented(_ presented: Bool) {
        detailsPresented = presented
        popoverCoordinator?.setPresented(presented, id: popoverID)
    }

    private var batteryFraction: Double {
        min(1, max(0, (power.batteryPercent ?? 0) / 100))
    }

    private var batteryValue: String {
        power.hasBattery ? MonitorPowerFormat.percent(power.batteryPercent) : "—"
    }

    private var warningHint: MonitorPowerWarning? {
        if criticalBattery {
            return MonitorPowerWarning(
                text: ContractCopy.copyMonitorPowerCriticalBattery.text(for: language),
                symbol: "exclamationmark.octagon.fill",
                color: MacTheme.errorText
            )
        }
        if lowBattery {
            return MonitorPowerWarning(
                text: ContractCopy.copyMonitorPowerLowBattery.text(for: language),
                symbol: "exclamationmark.triangle.fill",
                color: MacTheme.errorText
            )
        }
        if highTemperature {
            return MonitorPowerWarning(
                text: ContractCopy.copyMonitorPowerHighTemperature.text(for: language),
                symbol: "thermometer.high",
                color: MacTheme.errorText
            )
        }
        if power.hasReadFailure {
            return MonitorPowerWarning(
                text: ContractCopy.copyMonitorPowerReadFailed.text(for: language),
                symbol: "exclamationmark.triangle.fill",
                color: MacTheme.warningText
            )
        }
        return nil
    }
}

private struct MonitorPowerWarning {
    let text: String
    let symbol: String
    let color: Color
}

private struct MonitorPowerRing: View {
    let fraction: Double
    let accent: Color
    let value: String
    let isCharging: Bool
    let chargingPulse: Bool
    let reduceMotion: Bool

    var body: some View {
        MonitorRing(fraction: fraction, accent: accent, value: value)
            .overlay(alignment: .bottomTrailing) {
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(MacTheme.successText)
                        .padding(3)
                        .background(MacTheme.successBackground, in: Circle())
                        .opacity(reduceMotion || chargingPulse ? 1 : 0.38)
                        .scaleEffect(reduceMotion || chargingPulse ? 1 : 0.86)
                        .offset(x: 2, y: 2)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct MonitorPowerDualLineChart: View {
    let powerValues: [Double?]
    let temperatureValues: [Double?]
    let powerAccent: Color
    let temperatureAccent: Color
    let emptyText: String

    var body: some View {
        GeometryReader { proxy in
            let powerCount = validCount(powerValues)
            let temperatureCount = validCount(temperatureValues)
            let hasAnyData = powerCount + temperatureCount > 0
            let hasEnoughData = max(powerCount, temperatureCount) >= 2
            ZStack {
                linePath(values: powerValues, in: proxy.size, zeroBaseline: true)
                    .stroke(
                        powerAccent,
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                    )
                linePath(values: temperatureValues, in: proxy.size, zeroBaseline: false)
                    .stroke(
                        temperatureAccent.opacity(0.9),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                    )
                markerPath(values: powerValues, in: proxy.size, zeroBaseline: true)
                    .fill(powerAccent)
                markerPath(values: temperatureValues, in: proxy.size, zeroBaseline: false)
                    .fill(temperatureAccent)

                if !hasAnyData {
                    Text(emptyText)
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !hasEnoughData {
                    Text(emptyText)
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(MacTheme.surface.opacity(0.72), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func validCount(_ values: [Double?]) -> Int {
        values.filter { $0?.isFinite == true }.count
    }

    private func markerPath(
        values: [Double?],
        in size: CGSize,
        zeroBaseline: Bool
    ) -> Path {
        let finiteValues = values.compactMap { value -> Double? in
            guard let value, value.isFinite else { return nil }
            return value
        }
        guard let lastIndex = values.lastIndex(where: { $0?.isFinite == true }),
              let lastValue = values[lastIndex],
              !finiteValues.isEmpty
        else { return Path() }

        let minimum = zeroBaseline ? 0 : (finiteValues.min() ?? 0) - 1
        let maximum = zeroBaseline
            ? max(finiteValues.max() ?? 1, 0.1)
            : max((finiteValues.max() ?? 1) + 1, minimum + 1)
        let span = max(0.001, maximum - minimum)
        let denominator = max(1, values.count - 1)
        let x = values.count == 1
            ? size.width
            : size.width * CGFloat(lastIndex) / CGFloat(denominator)
        let normalized = min(1, max(0, (lastValue - minimum) / span))
        let y = size.height - CGFloat(normalized) * max(0, size.height - 2) - 1
        var path = Path()
        path.addEllipse(in: CGRect(x: x - 1.8, y: y - 1.8, width: 3.6, height: 3.6))
        return path
    }

    private func linePath(
        values: [Double?],
        in size: CGSize,
        zeroBaseline: Bool
    ) -> Path {
        let finiteValues = values.compactMap { value -> Double? in
            guard let value, value.isFinite else { return nil }
            return value
        }
        guard !finiteValues.isEmpty else { return Path() }

        let minimum = zeroBaseline ? 0 : (finiteValues.min() ?? 0) - 1
        let maximum = zeroBaseline
            ? max(finiteValues.max() ?? 1, 0.1)
            : max((finiteValues.max() ?? 1) + 1, minimum + 1)
        let span = max(0.001, maximum - minimum)
        let denominator = max(1, values.count - 1)
        var path = Path()
        var hasCurrentPoint = false

        for (index, raw) in values.enumerated() {
            guard let value = raw, value.isFinite else {
                hasCurrentPoint = false
                continue
            }
            let x = values.count == 1
                ? size.width
                : size.width * CGFloat(index) / CGFloat(denominator)
            let normalized = min(1, max(0, (value - minimum) / span))
            let y = size.height - CGFloat(normalized) * max(0, size.height - 2) - 1
            let point = CGPoint(x: x, y: y)
            if hasCurrentPoint {
                path.addLine(to: point)
            } else {
                path.move(to: point)
            }
            hasCurrentPoint = true
        }
        return path
    }
}

// MARK: - 可展开详情

struct MonitorPowerDetailPanel: View {
    let power: MonitorSnapshot.Power
    let history: MonitorPowerHistory
    let language: AppLanguage
    let onOpenApp: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            MonitorPopoverHeader(
                systemImage: "powerplug.fill",
                title: ContractCopy.copyMonitorPowerDetailsTitle.text(for: language),
                subtitle: supplyText,
                tint: accent,
                closeLabel: ContractCopy.copyMonitorPowerDetailsClose.text(for: language),
                onClose: onClose
            )

            MonitorPopoverForm {
                if power.hasBattery {
                    Section {
                        LabeledContent(ContractCopy.copyHubWidgetBatteryTitle.text(for: language)) {
                            Text(MonitorPowerFormat.percent(power.batteryPercent))
                                .monospacedDigit()
                        }
                        LabeledContent(ContractCopy.copyMonitorPowerTemperature.text(for: language)) {
                            Text(MonitorPowerFormat.temperature(power.temperatureCelsius))
                                .monospacedDigit()
                        }
                        LabeledContent(ContractCopy.copyMonitorPowerDraw.text(for: language)) {
                            Text(MonitorPowerFormat.watts(power.watts))
                                .monospacedDigit()
                        }
                    }
                }

                topAppsSection
                historySection

                if power.hasBattery {
                    estimateSection
                    if power.supply == .charging || power.supply == .adapter {
                        chargingSection
                    }
                }

                eventsSection
            }
        }
        .frame(
            width: MonitorPopoverMetrics.width,
            height: MonitorPopoverMetrics.height()
        )
    }

    private var supplyText: String {
        switch power.supply {
        case .battery:
            ContractCopy.copyMonitorPowerStateBattery.text(for: language)
        case .charging:
            ContractCopy.copyMonitorStateCharging.text(for: language)
        case .adapter:
            ContractCopy.copyMonitorPowerStateConnected.text(for: language)
        case .unknown:
            ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var accent: Color {
        switch power.supply {
        case .charging, .adapter:
            MacTheme.successText
        case .battery:
            MacTheme.brand
        case .unknown:
            MacTheme.textSecondary
        }
    }

    private var topAppsSection: some View {
        Section {
            if power.energyDataAvailable, !power.topApps.isEmpty {
                ForEach(Array(power.topApps.prefix(3))) { app in
                    if let bundlePath = app.bundlePath {
                        Button {
                            onOpenApp(bundlePath)
                        } label: {
                            topAppRow(app)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .accessibilityLabel(
                            "\(app.name), \(MonitorPowerFormat.energy(app.energyMilliwattHours)), \(MonitorPowerFormat.share(app.share))"
                        )
                    } else {
                        topAppRow(app)
                    }
                }
            } else {
                emptyRow(ContractCopy.copyMonitorPowerNoData.text(for: language))
            }
        } header: {
            Text(ContractCopy.copyMonitorPowerTopApps.text(for: language))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func topAppRow(_ app: MonitorSnapshot.Power.TopApp) -> some View {
        HStack(spacing: MacTheme.space2) {
            Text(app.name)
                .font(.callout)
                .foregroundStyle(MacTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: MacTheme.space2)
            Text(MonitorPowerFormat.energy(app.energyMilliwattHours))
                .font(.caption)
                .foregroundStyle(MacTheme.textSecondary)
                .monospacedDigit()
            Text(MonitorPowerFormat.share(app.share))
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
    }

    private var historySection: some View {
        let points = history.minutePoints
        return Section {
            HStack(spacing: MacTheme.space3) {
                detailLegend(
                    symbol: "bolt.fill",
                    value: MonitorPowerFormat.watts(points.last?.watts),
                    color: MacTheme.successText
                )
                if power.hasBattery {
                    detailLegend(
                        symbol: "thermometer.medium",
                        value: MonitorPowerFormat.temperature(points.last?.temperatureCelsius),
                        color: MacTheme.warningText
                    )
                }
                Spacer(minLength: 0)
            }
            MonitorPowerDualLineChart(
                powerValues: points.map(\.watts),
                temperatureValues: power.hasBattery ? points.map(\.temperatureCelsius) : [],
                powerAccent: MacTheme.successText,
                temperatureAccent: MacTheme.warningText,
                emptyText: ContractCopy.copyMonitorPowerHistoryAccumulating.text(for: language)
            )
            .frame(height: 104)
        } header: {
            Text(ContractCopy.copyMonitorPowerHistoryTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var estimateSection: some View {
        Section {
            LabeledContent(ContractCopy.copyMonitorPowerRemaining.text(for: language)) {
                Text(MonitorPowerFormat.remaining(power.remainingSeconds, language: language))
                    .monospacedDigit()
            }
            LabeledContent(ContractCopy.copyMonitorPowerAverageDraw.text(for: language)) {
                Text(MonitorPowerFormat.watts(power.averageWatts))
                    .monospacedDigit()
            }
        } footer: {
            Text(ContractCopy.copyMonitorPowerEstimateBasis.text(for: language))
                .font(.caption)
                .foregroundStyle(MacTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var chargingSection: some View {
        Section {
            LabeledContent(ContractCopy.copyMonitorPowerChargePower.text(for: language)) {
                Text(MonitorPowerFormat.watts(power.chargePowerWatts))
                    .monospacedDigit()
            }
            LabeledContent(ContractCopy.copyMonitorPowerChargeTimeToFull.text(for: language)) {
                Text(MonitorPowerFormat.remaining(power.timeToFullSeconds, language: language))
                    .monospacedDigit()
            }
            LabeledContent(ContractCopy.copyMonitorPowerChargeHealth.text(for: language)) {
                Text(MonitorPowerFormat.percent(power.batteryHealthPercent))
                    .monospacedDigit()
            }
        } header: {
            Text(ContractCopy.copyMonitorPowerChargeTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var eventsSection: some View {
        Section {
            if power.events.isEmpty {
                emptyRow(ContractCopy.copyMonitorPowerNoData.text(for: language))
            } else {
                ForEach(Array(power.events.suffix(3).reversed())) { event in
                    HStack(spacing: MacTheme.space2) {
                        Image(systemName: eventSymbol(event.kind))
                            .font(.caption)
                            .foregroundStyle(eventColor(event.kind))
                            .frame(width: 16)
                        Text(eventText(event.kind))
                            .font(.callout)
                            .foregroundStyle(MacTheme.textPrimary)
                        Spacer(minLength: MacTheme.space2)
                        Text(MonitorPowerFormat.eventTime(event.at, language: language))
                            .font(.caption)
                            .foregroundStyle(MacTheme.textSecondary)
                            .monospacedDigit()
                    }
                    .frame(minHeight: 24)
                }
            }
        } header: {
            Text(ContractCopy.copyMonitorPowerEventsTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func detailLegend(symbol: String, value: String, color: Color) -> some View {
        HStack(spacing: MacTheme.space1) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(color)
            Text(value)
                .font(.caption)
                .foregroundStyle(MacTheme.textPrimary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func emptyRow(_ text: String) -> some View {
        Label(text, systemImage: "tray")
            .font(.callout)
            .foregroundStyle(MacTheme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
    }

    private func eventText(_ kind: MonitorPowerEvent.Kind) -> String {
        switch kind {
        case .connected: ContractCopy.copyMonitorPowerEventsConnected.text(for: language)
        case .disconnected: ContractCopy.copyMonitorPowerEventsDisconnected.text(for: language)
        case .fullyCharged: ContractCopy.copyMonitorPowerEventsFullyCharged.text(for: language)
        }
    }

    private func eventSymbol(_ kind: MonitorPowerEvent.Kind) -> String {
        switch kind {
        case .connected: "powerplug.fill"
        case .disconnected: "powerplug"
        case .fullyCharged: "battery.100percent.bolt"
        }
    }

    private func eventColor(_ kind: MonitorPowerEvent.Kind) -> Color {
        switch kind {
        case .connected, .fullyCharged: MacTheme.successText
        case .disconnected: MacTheme.textSecondary
        }
    }
}

// MARK: - 仪表卡片

struct MonitorDetail: Identifiable {
    let label: String
    let value: String
    var id: String { label }

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

struct MonitorDetailRows: View {
    let details: [MonitorDetail]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(details) { detail in
                HStack(spacing: MacTheme.space2) {
                    Text(detail.label).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(detail.value).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .help(detail.value)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout)
    }
}

private struct MonitorGaugeCard: View {
    let kind: MonitorCardKind
    let value: String
    let history: [Double]
    let accent: Color
    let language: AppLanguage
    let perCore: [Double]?
    let details: [MonitorDetail]

    var body: some View {
        MonitorCardShell(kind: kind, accent: accent, language: language, headline: value) {
            MonitorTrend(series: [.init(values: history, color: accent)], scale: .percent)
                .frame(height: 70)
            Spacer(minLength: 0)
            if let perCore, !perCore.isEmpty {
                HStack {
                    Text(ContractCopy.copyMonitorPerCore.text(for: language))
                        .font(.callout).foregroundStyle(.secondary)
                    MonitorCoreBars(values: perCore, accent: accent)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ContractCopy.copyMonitorPerCore.text(for: language))
                .accessibilityValue(perCore.map(MonitorFormat.percent).joined(separator: ", "))
            }
            MonitorDetailRows(details: details)
        }
    }
}

private struct MonitorDiskCard: View {
    let disk: MonitorSnapshot.Disk
    let history: MonitorHistory
    let language: AppLanguage

    var body: some View {
        MonitorTransferCard(
            kind: .disk, language: language,
            info: "\(ContractCopy.copyMonitorDiskUsed.text(for: language)) \(MonitorFormat.percent(disk.used / disk.total))"
                + "  ·  \(ContractCopy.copyMonitorDiskFree.text(for: language)) \(MonitorFormat.bytes(disk.free))",
            primary: .init(label: ContractCopy.copyMonitorDiskRead, symbol: "arrow.down",
                           current: disk.readRate, history: history.diskRead, color: .orange),
            secondary: .init(label: ContractCopy.copyMonitorDiskWrite, symbol: "arrow.up",
                             current: disk.writeRate, history: history.diskWrite, color: .indigo)
        )
    }
}

private struct MonitorTransferCard: View {
    struct Rate {
        let label: LocalizedCopy
        let symbol: String
        let current: Double
        let history: [Double]
        let color: Color
    }

    let kind: MonitorCardKind
    let language: AppLanguage
    let info: String
    let primary: Rate
    let secondary: Rate

    var body: some View {
        MonitorCardShell(kind: kind, accent: kind.accent, language: language, context: info) {
            HStack(spacing: MacTheme.space4) {
                rateBlock(primary)
                Divider().frame(height: 34)
                rateBlock(secondary)
            }
            .padding(.top, 4)
            MonitorTrend(series: [
                .init(values: primary.history, color: primary.color),
                .init(values: secondary.history, color: secondary.color)
            ])
        }
    }

    private func rateBlock(_ rate: Rate) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: rate.symbol)
                    .fontWeight(.bold).foregroundStyle(rate.color)
                Text(rate.label.text(for: language)).foregroundStyle(.secondary)
            }
            .font(.callout)
            Text(MonitorFormat.rate(rate.current))
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MonitorUnavailableCard: View {
    let kind: MonitorCardKind
    let language: AppLanguage

    var body: some View {
        MonitorCardShell(kind: kind, accent: .secondary, language: language) {
            VStack(spacing: MacTheme.space2) {
                Image(systemName: "waveform.slash").font(.title)
                Text(ContractCopy.copyMonitorUnavailable.text(for: language)).font(.callout)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct MonitorCardShell<Content: View>: View {
    let kind: MonitorCardKind
    let accent: Color
    let language: AppLanguage
    var combinesAccessibility = true
    var action: String?
    var expanded = false
    var headline: String?
    var context: String?
    @ViewBuilder var content: Content
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var highlighted: Bool { action != nil && (hovered || expanded) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MacTheme.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: MacTheme.space3) {
            HStack(spacing: 9) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text(kind.title.text(for: language)).font(.headline)
                Spacer(minLength: 0)
                if let headline {
                    Text(headline)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                if let context {
                    Text(context).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                if let action {
                    Image(systemName: "chevron.right")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(highlighted ? accent : Color.secondary)
                        .rotationEffect(expanded ? .degrees(90) : .zero)
                        .frame(width: 24, height: 24)
                        .background(highlighted ? accent.opacity(0.13) : Color.secondary.opacity(0.09), in: Circle())
                        .help(action)
                        .accessibilityHidden(true)
                }
            }
            content
        }
        .padding(MacTheme.space4)
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: kind.height, alignment: .topLeading)
        .background {
            shape.fill(MacTheme.surface.opacity(opaque ? 1 : 0.93))
            if action != nil {
                shape.fill(LinearGradient(
                    colors: [accent.opacity(scheme == .dark ? 0.15 : 0.08), .clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            }
        }
        .overlay(shape.strokeBorder(highlighted ? accent.opacity(0.75) : Color.primary.opacity(0.08)))
        .contentShape(shape)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: highlighted)
        .accessibilityElement(children: combinesAccessibility ? .combine : .contain)
    }
}

struct MonitorRing: View {
    let fraction: Double?
    let accent: Color
    let value: String

    var body: some View {
        MonitorDial(fraction: fraction, color: accent, thickness: 7) {
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(width: 76, height: 76)
        .accessibilityHidden(true)
    }
}

/// Restrict comparisons to series in the same units. The pointer follows actual samples.
struct MonitorTrend: View {
    struct Series {
        let values: [Double]
        let color: Color
    }

    enum Scale {
        case percent, rate, temperature

        func format(_ value: Double) -> String {
            switch self {
            case .percent: MonitorFormat.percent(value)
            case .rate: MonitorFormat.rate(value)
            case .temperature: MonitorFanFormat.temperature(value)
            }
        }
    }

    let series: [Series]
    var scale: Scale = .rate
    @State private var cursor: CGFloat?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        let count = series.map(\.values.count).min() ?? 0
        let peak = scale == .percent ? 1 : max(1, series.compactMap { $0.values.max() }.max() ?? 0)
        let base = scale == .temperature ? min(peak - 1, series.first?.values.min() ?? 0) : 0
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Canvas { context, size in
                    let bottom = size.height - 3
                    for fraction in [0.0, 0.5, 1.0] {
                        let y = 3 + (bottom - 3) * fraction
                        var guide = Path()
                        guide.move(to: CGPoint(x: 0, y: y))
                        guide.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(guide, with: .color(.secondary.opacity(0.18)),
                                       style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                    }
                    guard count > 0 else { return }
                    for (index, item) in series.enumerated() {
                        let points = item.values.suffix(count).enumerated().map { offset, value in
                            CGPoint(x: count == 1 ? size.width - 3 : 3 + (size.width - 6) * CGFloat(offset) / CGFloat(count - 1),
                                    y: bottom - (bottom - 3) * min(1, max(0, (value - base) / (peak - base))))
                        }
                        guard let last = points.last else { continue }
                        if count == 1 {
                            context.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)),
                                         with: .color(item.color))
                            continue
                        }
                        var line = Path()
                        line.addLines(points)
                        var area = line
                        area.addLine(to: CGPoint(x: last.x, y: bottom))
                        area.addLine(to: CGPoint(x: 3, y: bottom))
                        area.closeSubpath()
                        context.fill(area, with: .linearGradient(
                            Gradient(colors: [item.color.opacity(0.28), item.color.opacity(0.01)]),
                            startPoint: .zero, endPoint: CGPoint(x: 0, y: bottom)
                        ))
                        context.stroke(line, with: .color(item.color),
                                       style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round,
                                                          dash: differentiate && index == 1 ? [4, 3] : []))
                        let end = cursor.map { points[Self.index($0, count: count)] } ?? last
                        context.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
                                     with: .color(item.color))
                    }
                }
                if let cursor, count > 0 {
                    let index = Self.index(cursor, count: count)
                    let x = count == 1 ? size.width - 3 : 3 + (size.width - 6) * CGFloat(index) / CGFloat(count - 1)
                    Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1).position(x: x, y: size.height / 2)
                    HStack(spacing: 8) {
                        ForEach(series.indices, id: \.self) { i in
                            let item = series[i]
                            let value = item.values[item.values.count - count + index]
                            HStack(spacing: 3) {
                                if series.count > 1 {
                                    Image(systemName: i == 0 ? "arrow.down" : "arrow.up")
                                        .foregroundStyle(item.color)
                                }
                                Text(scale.format(value))
                            }
                        }
                    }
                    .font(.caption.weight(.medium)).monospacedDigit()
                    .padding(.vertical, 4).padding(.horizontal, 8)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cursor < 0.5 ? .topTrailing : .topLeading)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): cursor = (location.x - 3) / max(1, size.width - 6)
                case .ended: cursor = nil
                }
            }
        }
        .accessibilityHidden(true)
    }

    static func index(_ position: CGFloat, count: Int) -> Int {
        Int((min(1, max(0, position)) * CGFloat(max(0, count - 1))).rounded())
    }
}

private struct MonitorCoreBars: View {
    let values: [Double]
    let accent: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(values.prefix(16).enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(accent.opacity(0.35 + min(0.65, max(0, value) * 0.65)))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 18 * min(1, max(0, value))))
            }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityHidden(true)
    }
}
