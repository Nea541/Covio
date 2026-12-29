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
        if let panelHeightOverride {
            return MonitorPopoverMetrics.height(override: panelHeightOverride)
        }
        let preferred: CGFloat
        if model.configuration.selectedPreset == .system {
            preferred = 440
        } else if advancedExpanded {
            preferred = 660
        } else if model.configuration.selectedPreset == .manual {
            preferred = 560
        } else {
            preferred = 660
        }
        return MonitorPopoverMetrics.height(override: preferred)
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
            Form {
                readingsSection
                strategySection
                if model.configuration.selectedPreset.isCurvePreset {
                    curveSection
                    advancedSection
                } else if model.configuration.selectedPreset == .manual {
                    manualSection
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.automatic)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        Section {
            VStack(alignment: .leading, spacing: MacTheme.space2) {
                ForEach(Array(reading.units.enumerated()), id: \.element.id) { offset, fan in
                    if offset > 0 {
                        Divider()
                    }
                    fanReadingRow(fan)
                }
                Divider()
                LabeledContent(ContractCopy.copyMonitorFanControlTemperature.text(for: language)) {
                    Text(MonitorFanFormat.temperature(controlTemperature))
                        .monospacedDigit()
                }
            }
            .padding(.vertical, 2)
        } footer: {
            if let helperNoticeMessage {
                MonitorFormNotice(message: helperNoticeMessage, kind: .warning)
            }
        }
    }

    private func fanReadingRow(_ fan: MonitorFanReading.Unit) -> some View {
        let fraction = fan.usageFraction
        let percent = fraction.map(MonitorFormat.percent) ?? "—"
        let target = displayedTargetRPM(for: fan)
        return VStack(alignment: .leading, spacing: 4) {
            LabeledContent(fanDisplayName(fan)) {
                Text("\(percent) · \(MonitorFanFormat.rpm(fan.rpm))")
                    .foregroundStyle(MacTheme.textSecondary)
                    .monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(MacTheme.textSecondary.opacity(0.16))
                    Capsule()
                        .fill(MonitorFanPresetStyle.accent)
                        .frame(
                            width: geometry.size.width * min(1, max(0, fraction ?? 0))
                        )
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            Text("\(ContractCopy.copyMonitorFanTarget.text(for: language)) \(MonitorFanFormat.targetRPM(target))")
                .font(.caption2)
                .foregroundStyle(MacTheme.textSecondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fanDisplayName(fan))
        .accessibilityValue(
            "\(percent), \(MonitorFanFormat.rpm(fan.rpm)), "
                + "\(ContractCopy.copyMonitorFanTarget.text(for: language)) "
                + MonitorFanFormat.targetRPM(target)
        )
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
        Section {
            Picker(ContractCopy.copyMonitorFanStrategy.text(for: language), selection: strategyBinding) {
                ForEach(visiblePresets, id: \.rawValue) { preset in
                    Text(presetTitle(preset)).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.busy)
            .accessibilityLabel(ContractCopy.copyMonitorFanStrategy.text(for: language))

            HStack(spacing: MacTheme.space2) {
                Label(controlStatus.copy.text(for: language), systemImage: controlStatus.symbolName)
                    .font(.callout)
                    .foregroundStyle(controlStatus.color)
                    .accessibilityElement(children: .combine)

                Spacer(minLength: MacTheme.space2)

                if isControllingFans {
                    Button {
                        model.restore()
                    } label: {
                        Label(
                            ContractCopy.copyMonitorFanReturnToMacos.text(for: language),
                            systemImage: "arrow.uturn.backward"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(model.busy)
                    .help(ContractCopy.copyMonitorFanTakeoverBody.text(for: language))
                }
            }
        } header: {
            Text(ContractCopy.copyMonitorFanStrategy.text(for: language))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            VStack(alignment: .leading, spacing: MacTheme.space1) {
                if model.configuration.selectedPreset == .system {
                    Text(ContractCopy.copyMonitorFanSystemControlBody.text(for: language))
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isControllingFans {
                    MonitorFormNotice(
                        message: ContractCopy.copyMonitorFanWarning.text(for: language),
                        kind: .warning
                    )
                }
                if let message = model.visibleErrorMessage,
                   !model.configuration.selectedPreset.isCurvePreset {
                    MonitorFormNotice(message: message, kind: .error)
                }
            }
        }
    }

    private var strategyBinding: Binding<MonitorFanPreset> {
        Binding(
            get: { visibleSelection },
            set: { preset in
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
        Section {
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
        } header: {
            Text(ContractCopy.copyMonitorFanCurve.text(for: language))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            VStack(alignment: .leading, spacing: MacTheme.space1) {
                Text(ContractCopy.copyMonitorFanCurveSummary.text(for: language))
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = model.visibleErrorMessage {
                    MonitorFormNotice(message: message, kind: .error)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var advancedSection: some View {
        Section {
            DisclosureGroup(isExpanded: $advancedExpanded) {
                VStack(alignment: .leading, spacing: MacTheme.space2) {
                    Text(ContractCopy.copyMonitorFanControlSensors.text(for: language))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(MacTheme.textPrimary)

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
                }
                .padding(.vertical, MacTheme.space1)
            } label: {
                Label(
                    ContractCopy.copyMonitorFanAdvanced.text(for: language),
                    systemImage: "slider.horizontal.3"
                )
                .font(.callout)
            }
        } footer: {
            if advancedExpanded {
                Text(ContractCopy.copyMonitorFanSensorLibraryHint.text(for: language))
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var filteredTemperatures: [MonitorFanReading.Temperature] {
        reading.temperatures.filter { sensor in
            SMCTemperatureName.matches(sensor.key, query: sensorQuery)
        }
    }

    // MARK: - Manual

    private var manualSection: some View {
        Section {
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
                }
                .toggleStyle(.switch)
                .controlSize(.small)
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

            ForEach(Array(reading.units.enumerated()), id: \.element.id) { offset, fan in
                if offset > 0 {
                    Divider()
                }
                manualFanRows(fan)
            }
        } header: {
            Text(ContractCopy.copyMonitorFanManualRpm.text(for: language))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            if let message = model.visibleErrorMessage {
                MonitorFormNotice(message: message, kind: .error)
                    .textSelection(.enabled)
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
            LabeledContent(fanName) {
                HStack(spacing: MacTheme.space2) {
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
            }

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

            if mode == .manual {
                HStack(spacing: MacTheme.space2) {
                    Slider(
                        value: Binding(
                            get: { model.configuration.manualRPM[String(fan.index)] ?? fan.minimumRPM },
                            set: { model.setManualRPM($0, fanIndex: fan.index, reading: reading) }
                        ),
                        in: range,
                        step: 50
                    )
                    .disabled(model.busy)
                    .accessibilityLabel(
                        "\(fanName) \(ContractCopy.copyMonitorFanManualRpm.text(for: language))"
                    )
                    .accessibilityValue(MonitorFanFormat.rpm(value))

                    Text(MonitorFanFormat.rpm(value))
                        .font(.callout).monospacedDigit()
                        .foregroundStyle(MacTheme.textPrimary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
