import SwiftUI

struct MonitorFanCard: View {
    let reading: MonitorFanReading
    let temperatureHistory: [Double]
    let language: AppLanguage
    @ObservedObject var model: MonitorFanControlModel
    var popoverCoordinator: HubPopoverCoordinator? = nil

    @State private var popoverPresented = false
    @State private var popoverID = UUID().uuidString
    @Environment(\.monitorFanForceOpaqueSurface) private var forceOpaqueSurface

    private var controlTemperature: Double? {
        model.configuration.controlTemperature(in: reading)
    }

    private var usageFraction: Double? {
        reading.maximumUsageFraction
    }

    private var usageText: String {
        usageFraction.map(MonitorFormat.percent) ?? "—"
    }

    private var controlStatus: FanCardControlStatus {
        if model.busy || model.availability == .checking {
            return .applying
        }
        if model.helperStatus?.active == true || model.configuration.enabled {
            return .owned
        }
        return .systemControl
    }

    private var statusIndicator: MonitorCardStatusIndicator {
        MonitorCardStatusIndicator(
            accessibilityLabel: ContractCopy.copyMonitorFanA11yStatus.text(for: language),
            accessibilityValue: controlStatus.copy.text(for: language),
            color: controlStatus.color,
            symbolName: controlStatus.symbolName
        )
    }

    private var controlSummaryText: String {
        MonitorFanControlCopy.summary(
            configuration: model.configuration,
            reading: reading,
            language: language
        )
    }

    private var fanDetails: [MonitorDetail] {
        reading.units.prefix(3).map { fan in
            let percent = fan.usageFraction.map(MonitorFormat.percent) ?? "—"
            let value = "\(percent) · \(MonitorFanFormat.rpm(fan.rpm)) / "
                + MonitorFanFormat.targetRPM(fan.targetRPM)
            return MonitorDetail(
                String(
                    format: ContractCopy.copyMonitorFanUnit.text(for: language),
                    fan.index + 1
                ),
                value
            )
        }
    }

    var body: some View {
        MonitorCardShell(
            kind: .fan,
            accent: MonitorCardKind.fan.accent,
            language: language,
            combinesAccessibility: false,
            statusIndicator: statusIndicator,
            glassInteractive: true
        ) {
            VStack(alignment: .leading, spacing: MacTheme.space2) {
                HStack(spacing: MacTheme.space3) {
                    VStack(spacing: MacTheme.space1) {
                        MonitorRing(
                            fraction: usageFraction,
                            accent: MonitorCardKind.fan.accent,
                            value: usageText
                        )
                        Text(ContractCopy.copyMonitorUsage.text(for: language))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(MacTheme.textSecondary)
                    }
                    temperatureTrend
                }
                Spacer(minLength: 0)
                MonitorDetailRows(details: fanDetails)
                actionRow
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .popover(isPresented: $popoverPresented, arrowEdge: .bottom) {
            MonitorFanPopover(
                reading: reading,
                language: language,
                model: model,
                onClose: { setPopoverPresented(false) }
            )
            .onAppear {
                popoverCoordinator?.setPresented(true, id: popoverID)
            }
            .onDisappear {
                popoverCoordinator?.setPresented(false, id: popoverID)
            }
        }
        .onChange(of: popoverPresented) { _, presented in
            if !presented {
                popoverCoordinator?.setPresented(false, id: popoverID)
            }
        }
        .onChange(of: popoverCoordinator?.dismissalRequest) { _, _ in
            setPopoverPresented(false)
        }
        .onAppear {
            model.adoptDefaultSensors(from: reading)
            model.refreshFanControlStatus()
        }
        .onChange(of: reading) { _, value in
            model.adoptDefaultSensors(from: value)
        }
        .onDisappear {
            popoverCoordinator?.setPresented(false, id: popoverID)
        }
    }

    /// 同时更新 Popover 与协调器。先登记再等窗口出现，避免指针事件抢先启动收起。
    private func setPopoverPresented(_ presented: Bool) {
        popoverPresented = presented
        popoverCoordinator?.setPresented(presented, id: popoverID)
    }

    private var temperatureTrend: some View {
        VStack(alignment: .leading, spacing: MacTheme.space1) {
            HStack(alignment: .firstTextBaseline, spacing: MacTheme.space1) {
                Text(ContractCopy.copyMonitorFanControlTemperature.text(for: language))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(MacTheme.textSecondary)
                Spacer(minLength: 0)
                Text(MonitorFanFormat.temperature(controlTemperature))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(MacTheme.textPrimary)
                    .monospacedDigit()
            }
            Text(controlSummaryText)
                .font(.system(size: 7, weight: .medium))
                .foregroundStyle(MacTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            ZStack {
                if temperatureHistory.filter(\.isFinite).count >= 2 {
                    MonitorSparkline(
                        values: temperatureHistory,
                        accent: MacTheme.errorText,
                        normalizesToRange: true
                    )
                } else {
                    Text(ContractCopy.copyMonitorPowerHistoryAccumulating.text(for: language))
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(MacTheme.textSecondary)
                }
            }
            .frame(height: 38)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var actionRow: some View {
        Button {
            setPopoverPresented(!popoverPresented)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(MonitorCardKind.fan.accent)
                Text(ContractCopy.copyMonitorFanDetails.text(for: language))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(MacTheme.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(MonitorCardKind.fan.accent)
                    .rotationEffect(popoverPresented ? .degrees(90) : .zero)
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
        }
        .modifier(MonitorFanGlassButtonStyleModifier(forceOpaque: forceOpaqueSurface))
        .accessibilityLabel(ContractCopy.copyMonitorFanA11yOpen.text(for: language))
    }

}

private enum FanCardControlStatus {
    case applying
    case owned
    case systemControl

    var copy: LocalizedCopy {
        switch self {
        case .applying: ContractCopy.copyMonitorFanApplying
        case .owned: ContractCopy.copyMonitorFanOwned
        case .systemControl: ContractCopy.copyMonitorFanSystemControl
        }
    }

    var color: Color {
        switch self {
        case .applying: MacTheme.warningText
        case .owned: MacTheme.successText
        case .systemControl: MacTheme.textSecondary
        }
    }

    var symbolName: String {
        switch self {
        case .applying: "circle.dashed"
        case .owned: "circle.fill"
        case .systemControl: "circle"
        }
    }
}

private enum MonitorFanControlCopy {
    static func summary(
        configuration: MonitorFanConfiguration,
        reading: MonitorFanReading,
        language: AppLanguage
    ) -> String {
        let sources = configuration.selectedPreset.isCurvePreset
            ? []
            : configuration.enabledTemperatureSources
        if sources.count == 1, let source = sources.first {
            return String(
                format: ContractCopy.copyMonitorFanControlSource.text(for: language),
                sourceTitle(source, language: language)
            )
        }
        if sources.count > 1 {
            return String(
                format: ContractCopy.copyMonitorFanSourceSummary.text(for: language),
                sources.count
            )
        }
        let knownKeys = Set(reading.temperatures.map(\.key))
        let selected = configuration.selectedSensorKeys.filter(knownKeys.contains)
        let count = selected.isEmpty ? reading.temperatures.count : selected.count
        return String(
            format: ContractCopy.copyMonitorFanControlSummary.text(for: language),
            count
        )
    }

    private static func sourceTitle(
        _ source: MonitorFanTemperatureSource,
        language: AppLanguage
    ) -> String {
        switch source {
        case .cpu:
            ContractCopy.copyMonitorFanSourceCpu.text(for: language)
        case .gpu:
            ContractCopy.copyMonitorFanSourceGpu.text(for: language)
        case .battery:
            ContractCopy.copyMonitorFanSourceBattery.text(for: language)
        }
    }
}

struct MonitorFanPopover: View {
    let reading: MonitorFanReading
    let language: AppLanguage
    @ObservedObject var model: MonitorFanControlModel
    var rendersForSnapshot = false
    var sensorsInitiallyExpanded = false
    var advancedInitiallyExpanded = false
    var panelHeightOverride: CGFloat? = nil
    var onClose: () -> Void = {}

    @State private var sensorQuery = ""
    @State private var advancedExpanded = false

    private var sourceTemperatures: [MonitorFanTemperatureSource: Double] {
        var values = model.configuration.temperatureSourceReadings(in: reading)
        for source in MonitorFanTemperatureSource.allCases where values[source] == nil {
            values[source] = model.helperStatus?.sourceTemperatures[source.rawValue]
        }
        return values
    }

    private var controlTemperature: Double? {
        model.configuration.controlTemperature(in: reading)
    }

    private var helperReady: Bool {
        model.availability == .ready
    }

    private var isControllingFans: Bool {
        model.helperStatus?.active == true || model.configuration.enabled
    }

    private var controlStatus: FanCardControlStatus {
        if model.busy || model.availability == .checking {
            return .applying
        }
        if model.helperStatus?.active == true || model.configuration.enabled {
            return .owned
        }
        return .systemControl
    }

    private var helperNoticeMessage: String? {
        guard !helperReady else { return nil }
        if model.availability == .missing || model.availability == .outdated {
            return ContractCopy.copyMonitorFanHelperRequired.text(for: language)
        }
        return ContractCopy.copyMonitorFanHelperUnavailable.text(for: language)
    }

    private var controlSummaryText: String {
        MonitorFanControlCopy.summary(
            configuration: model.configuration,
            reading: reading,
            language: language
        )
    }

    private var panelHeight: CGFloat {
        let preferred: CGFloat = switch visibleSelection {
        case .system: 420
        case .manual: 660
        default: 636
        }
        return MonitorPopoverMetrics.height(override: panelHeightOverride ?? preferred)
    }

    var body: some View {
        VStack(spacing: 0) {
            MonitorPopoverHeader(
                systemImage: "fanblades.fill",
                title: ContractCopy.copyMonitorFanDetails.text(for: language),
                subtitle: controlSummaryText,
                tint: MonitorFanPresetStyle.accent,
                closeLabel: ContractCopy.copyMonitorReportClose.text(for: language),
                onClose: onClose
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    readingsSection
                    if let helperNoticeMessage {
                        MonitorFormNotice(message: helperNoticeMessage, kind: .warning)
                    }
                    strategySection
                    if let message = model.visibleErrorMessage {
                        MonitorFormNotice(message: message, kind: .error)
                            .textSelection(.enabled)
                    }
                    if model.configuration.selectedPreset.isCurvePreset {
                        Divider()
                        HStack {
                            Text((advancedExpanded ? ContractCopy.copyMonitorFanControlSensors
                                : ContractCopy.copyMonitorFanCurve).text(for: language))
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button { advancedExpanded.toggle() } label: {
                                Label((advancedExpanded ? ContractCopy.copyMonitorFanCurve
                                    : ContractCopy.copyMonitorFanControlSensors).text(for: language),
                                      systemImage: advancedExpanded ? "chart.xyaxis.line" : "sensor")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        if advancedExpanded { sensorList } else { curveSection }
                    } else if visibleSelection == .manual {
                        Divider()
                        manualSection
                    }
                }
                .padding(.horizontal, MacTheme.space5)
                .padding(.top, MacTheme.space2)
                .padding(.bottom, MacTheme.space4)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack(spacing: MacTheme.space3) {
                Label(controlStatus.copy.text(for: language), systemImage: controlStatus.symbolName)
                    .foregroundStyle(controlStatus.color)
                    .font(.callout.weight(.medium))
                Spacer(minLength: 0)
                if isControllingFans {
                    Button { model.restore() } label: {
                        Label(ContractCopy.copyMonitorFanReturnToMacos.text(for: language),
                              systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
                    .help(ContractCopy.copyMonitorFanTakeoverBody.text(for: language))
                }
            }
            .padding(.horizontal, MacTheme.space5)
            .frame(minHeight: 50)
        }
        .frame(width: MonitorPopoverMetrics.width, height: panelHeight)
        .tint(MonitorFanPresetStyle.accent)
        .onAppear {
            if sensorsInitiallyExpanded || advancedInitiallyExpanded {
                advancedExpanded = true
            }
            model.migrateLegacyPresetIfNeeded(reading: reading)
            model.refreshFanControlStatus()
        }
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(MonitorFanPolicy.heartbeatSeconds))
                } catch {
                    break
                }
                model.refreshFanControlStatus()
            }
        }
    }

    // MARK: - Readings

    private var readingsSection: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: min(3, reading.units.count + 1)),
                  alignment: .center, spacing: 14) {
            VStack(spacing: 5) {
                Text(ContractCopy.copyMonitorFanControlTemperature.text(for: language))
                    .font(.callout.weight(.medium))
                Image(systemName: "thermometer.medium")
                    .font(.system(size: 26, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.orange)
                    .frame(width: 56, height: 56)
                    .background(.orange.opacity(0.1), in: Circle())
                    .accessibilityHidden(true)
                Text(MonitorFanFormat.temperature(controlTemperature))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .monospacedDigit()
                    .frame(minHeight: 33)
            }
            .accessibilityElement(children: .combine)
            ForEach(reading.units) { fan in
                fanReading(fan)
            }
        }
        .padding(.vertical, 6)
    }

    private func fanReading(_ fan: MonitorFanReading.Unit) -> some View {
        let percent = fan.usageFraction.map(MonitorFormat.percent) ?? "—"
        let target = MonitorFanFormat.targetRPM(displayedTargetRPM(for: fan))
        return VStack(spacing: 5) {
            Text(fanDisplayName(fan))
                .font(.callout.weight(.medium))
            MonitorDial(fraction: fan.usageFraction, color: .teal, thickness: 5) {
                Text(percent)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            .frame(width: 56, height: 56)
            Text(MonitorFanFormat.rpm(fan.rpm))
                .font(.callout.weight(.medium))
            Text("\(ContractCopy.copyMonitorFanTarget.text(for: language)) \(target)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func fanDisplayName(_ fan: MonitorFanReading.Unit) -> String {
        if reading.units.count == 2 {
            return fan.index == 0
                ? ContractCopy.copyMonitorFanLeft.text(for: language)
                : ContractCopy.copyMonitorFanRight.text(for: language)
        }
        return String(
            format: ContractCopy.copyMonitorFanUnit.text(for: language),
            fan.index + 1
        )
    }

    private func displayedTargetRPM(for fan: MonitorFanReading.Unit) -> Double {
        switch model.configuration.mode {
        case .automatic:
            return fan.targetRPM
        case .manual:
            guard model.manualMode(for: fan.index) == .manual else {
                return fan.targetRPM
            }
            return model.configuration.manualRPM[String(fan.index)] ?? fan.targetRPM
        case .curve:
            if let temperature = controlTemperature,
               let percent = model.configuration.presetTargetPercent(at: temperature) {
                return MonitorFanPercent.rpm(
                    percent: percent,
                    minimumRPM: fan.minimumRPM,
                    maximumRPM: fan.maximumRPM
                )
            }
            if !model.configuration.enabledTemperatureSources.isEmpty,
               let percent = model.configuration.mergedTargetPercent(
                   sourceTemperatures: sourceTemperatures
               ) {
                return MonitorFanPercent.rpm(
                    percent: percent,
                    minimumRPM: fan.minimumRPM,
                    maximumRPM: fan.maximumRPM
                )
            }
            guard let temperature = controlTemperature else { return fan.targetRPM }
            return model.configuration.target(
                fanIndex: fan.index,
                temperature: temperature,
                minimumRPM: fan.minimumRPM,
                maximumRPM: fan.maximumRPM
            )
        }
    }

    // MARK: - Strategy

    private var strategySection: some View {
        VStack(alignment: .leading, spacing: MacTheme.space2) {
            MonitorChoices(
                options: visiblePresets,
                selection: strategyBinding,
                title: presetTitle,
                symbol: presetSymbol,
                accent: MonitorFanPresetStyle.accent,
                vertical: true
            )
            .disabled(model.busy)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ContractCopy.copyMonitorFanStrategy.text(for: language))
            if visibleSelection == .system {
                MonitorFormNotice(message: ContractCopy.copyMonitorFanSystemControlBody.text(for: language))
            } else if isControllingFans {
                MonitorFormNotice(message: ContractCopy.copyMonitorFanWarning.text(for: language), kind: .warning)
            }
        }
    }

    private func presetSymbol(_ preset: MonitorFanPreset) -> String {
        switch preset {
        case .system: "desktopcomputer"
        case .quiet: "leaf"
        case .compile: "hammer"
        case .sustained: "speedometer"
        case .custom, .legacy: "slider.horizontal.3"
        case .manual: "dial.medium"
        }
    }

    private var strategyBinding: Binding<MonitorFanPreset> {
        Binding(
            get: { visibleSelection },
            set: { preset in
                advancedExpanded = false
                model.selectPreset(preset, reading: reading)
            }
        )
    }

    private var visibleSelection: MonitorFanPreset {
        model.configuration.selectedPreset == .legacy
            ? .custom
            : model.configuration.selectedPreset
    }

    private var visiblePresets: [MonitorFanPreset] {
        if model.configuration.selectedPreset == .manual {
            return MonitorFanPreset.selectable + [.manual]
        }
        return MonitorFanPreset.selectable
    }

    private func presetTitle(_ preset: MonitorFanPreset) -> String {
        switch preset {
        case .system:
            ContractCopy.copyMonitorFanPresetSystem.text(for: language)
        case .quiet:
            ContractCopy.copyMonitorFanPresetQuiet.text(for: language)
        case .compile:
            ContractCopy.copyMonitorFanPresetCompile.text(for: language)
        case .sustained:
            ContractCopy.copyMonitorFanPresetSustained.text(for: language)
        case .custom, .legacy:
            ContractCopy.copyMonitorFanPresetCustom.text(for: language)
        case .manual:
            ContractCopy.copyMonitorFanManualRpm.text(for: language)
        }
    }

    // MARK: - Curve

    private var curveSection: some View {
        MonitorFanCurveEditor(
            reading: reading,
            preset: model.configuration.selectedPreset,
            points: model.configuration.activePresetPoints,
            controlTemperature: controlTemperature,
            language: language,
            interactive: !rendersForSnapshot,
            busy: model.busy,
            isCustomized: model.configuration.isPresetCustomized(),
            onCommit: { points in
                model.setPresetPoints(
                    points,
                    reading: reading,
                    applyImmediately: true
                )
            },
            onReset: {
                model.resetPreset(reading: reading)
            }
        )
        .help(ContractCopy.copyMonitorFanCurveSummary.text(for: language))
    }

    private var sensorList: some View {
        VStack(alignment: .leading, spacing: MacTheme.space3) {
            TextField(
                ContractCopy.copyMonitorFanSensorFilter.text(for: language),
                text: $sensorQuery
            )
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .accessibilityLabel(ContractCopy.copyMonitorFanSensorFilter.text(for: language))

            if filteredTemperatures.isEmpty {
                Label(
                    ContractCopy.copyMonitorFanSensorFilterEmpty.text(for: language),
                    systemImage: "magnifyingglass"
                )
                .font(.caption)
                .foregroundStyle(MacTheme.textSecondary)
            } else {
                ForEach(filteredTemperatures) { sensor in
                    Toggle(isOn: Binding(
                        get: { model.configuration.selectedSensorKeys.contains(sensor.key) },
                        set: { model.setSensor(sensor.key, enabled: $0, reading: reading) }
                    )) {
                        HStack(spacing: MacTheme.space2) {
                            Text(SMCTemperatureName.displayName(
                                for: sensor.key,
                                language: language
                            ))
                            Text(sensor.key)
                                .foregroundStyle(MacTheme.textSecondary)
                            Spacer(minLength: MacTheme.space2)
                            Text(MonitorFanFormat.temperature(sensor.celsius))
                                .monospacedDigit()
                                .foregroundStyle(MacTheme.textSecondary)
                        }
                        .font(.callout)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(model.busy)
                }
            }
            Text(ContractCopy.copyMonitorFanSensorLibraryHint.text(for: language))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var filteredTemperatures: [MonitorFanReading.Temperature] {
        reading.temperatures.filter { sensor in
            SMCTemperatureName.matches(sensor.key, query: sensorQuery)
        }
    }

    // MARK: - Manual

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: MacTheme.space3) {
            Text(ContractCopy.copyMonitorFanManualRpm.text(for: language)).font(.headline)
            if reading.units.count > 1 {
                Toggle(isOn: Binding(
                    get: { model.configuration.syncFans },
                    set: { model.setSyncFans($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ContractCopy.copyMonitorFanSyncFans.text(for: language))
                        Text(ContractCopy.copyMonitorFanSyncHint.text(for: language))
                            .font(.caption)
                            .foregroundStyle(MacTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .disabled(model.busy)
            }

            HStack(spacing: MacTheme.space2) {
                Button {
                    model.boostAllFans(reading: reading)
                } label: {
                    Label(
                        ContractCopy.copyMonitorFanFullSpeedAll.text(for: language),
                        systemImage: "forward.fill"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.busy)

                Button {
                    model.restoreAutoCurve(reading: reading)
                } label: {
                    Label(
                        ContractCopy.copyMonitorFanRestoreAutoCurve.text(for: language),
                        systemImage: "arrow.uturn.backward"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.busy)

                Spacer(minLength: 0)
            }

            ForEach(reading.units) { fan in
                manualFanRows(fan)
            }
        }
    }

    private func manualFanRows(_ fan: MonitorFanReading.Unit) -> some View {
        let mode = model.manualMode(for: fan.index)
        let value = model.configuration.manualRPM[String(fan.index)] ?? fan.minimumRPM
        let range = fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM)
        let fanName = String(
            format: ContractCopy.copyMonitorFanUnit.text(for: language),
            fan.index + 1
        )
        return VStack(alignment: .leading, spacing: MacTheme.space2) {
            HStack(spacing: MacTheme.space2) {
                Text(fanName)
                Picker(fanName, selection: Binding(
                    get: { model.manualMode(for: fan.index) },
                    set: { model.setManualMode($0, fanIndex: fan.index, reading: reading) }
                )) {
                    Text(ContractCopy.copyMonitorFanAutomatic.text(for: language))
                        .tag(MonitorFanMode.automatic)
                    Text(ContractCopy.copyMonitorFanManual.text(for: language))
                        .tag(MonitorFanMode.manual)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.busy)
                .accessibilityLabel(fanName)
                .controlSize(.small)
                Spacer(minLength: 0)
                Text(MonitorFanFormat.rpm(mode == .manual ? value : fan.rpm))
                    .foregroundStyle(MacTheme.textSecondary)
                    .monospacedDigit()
                Button {
                    model.boostFan(fan.index, reading: reading)
                } label: {
                    Image(systemName: "forward.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.busy)
                .help(ContractCopy.copyMonitorFanFullSpeed.text(for: language))
                .accessibilityLabel(String(
                    format: ContractCopy.copyMonitorFanFullSpeedUnit.text(for: language),
                    fan.index + 1
                ))
            }

            if mode == .manual {
                Slider(
                    value: Binding(
                        get: { model.configuration.manualRPM[String(fan.index)] ?? fan.minimumRPM },
                        set: { model.setManualRPM($0, fanIndex: fan.index, reading: reading) }
                    ),
                    in: range,
                    step: 50
                )
                .labelsHidden()
                .disabled(model.busy)
                .accessibilityLabel(
                    "\(fanName) \(ContractCopy.copyMonitorFanManualRpm.text(for: language))"
                )
                .accessibilityValue(MonitorFanFormat.rpm(value))
            }
        }
        .padding(.vertical, 2)
    }
}
