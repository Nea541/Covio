import SwiftUI

/// The single control surface opened by the Power and Screen cards in Monitor.
///
/// The popover uses a compact grouped form: system controls and section footers
/// do the heavy lifting, so the panel stays dense without becoming a wall of cards.
struct ScreenPowerControlPanel: View {
    let model: any PowerManagementModel
    let onClose: () -> Void
    let initialTarget: ScreenPowerControlTarget
    var panelHeightOverride: CGFloat? = nil

    init(
        model: any PowerManagementModel,
        onClose: @escaping () -> Void,
        initialTarget: ScreenPowerControlTarget = .currentState,
        panelHeightOverride: CGFloat? = nil
    ) {
        self.model = model
        self.onClose = onClose
        self.initialTarget = initialTarget
        self.panelHeightOverride = panelHeightOverride
    }

    var body: some View {
        VStack(spacing: 0) {
            MonitorPopoverHeader(
                systemImage: "display.and.arrow.down",
                title: ContractCopy.copyScreenPowerTitle.text(for: model.language),
                tint: MacTheme.brand,
                closeLabel: ContractCopy.copyScreenPowerCloseControls.text(for: model.language),
                onClose: onClose
            )
            ScreenPowerControlsContent(model: model, initialTarget: initialTarget)
        }
        .frame(
            width: MonitorPopoverMetrics.width,
            height: MonitorPopoverMetrics.height(override: panelHeightOverride)
        )
    }
}

struct ScreenPowerControlsContent: View {
    let model: any PowerManagementModel
    private let initialTarget: ScreenPowerControlTarget

    @State private var sessionMode: PowerRuntime.SessionMode = .system
    @State private var sessionDuration: PowerRuntime.SessionDuration = .oneHour
    @State private var outcome: ScreenPowerOutcome?
    @State private var advancedRulesExpanded = false
    @State private var historyExpanded = false

    private var language: AppLanguage { model.language }

    init(
        model: any PowerManagementModel,
        initialTarget: ScreenPowerControlTarget = .currentState
    ) {
        self.model = model
        self.initialTarget = initialTarget
        _sessionMode = State(initialValue: model.sessionMode == .lid ? .system : model.sessionMode ?? .system)
        #if DEBUG
        let previewExpanded = ProcessInfo.processInfo.environment["COVIO_POWER_PREVIEW_ADVANCED"] == "1"
        #else
        let previewExpanded = false
        #endif
        _advancedRulesExpanded = State(initialValue: previewExpanded)
    }

    var body: some View {
        ScrollViewReader { proxy in
            MonitorPopoverForm {
                currentStateSection
                if let chargeLimitModel = model as? any ChargeLimitControlModel,
                   (model.observation.hasBattery ?? true) {
                    ChargeLimitSection(
                        model: chargeLimitModel,
                        currentChargePercent: model.observation.batteryPercent.map { Int($0) },
                        language: language
                    )
                }
                lidOpenSection
                lidClosedSection
                historySection
            }
            .onChange(of: initialTarget, initial: true) { previous, target in
                // The first row is below the section header. Keep the natural top inset on entry.
                guard target != .currentState || previous != target else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(target.rawValue, anchor: .top)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Current state

    private var currentStateSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { model.powerConfig.enabled },
                set: { model.setPowerEnabled($0) }
            )) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ContractCopy.copyOverviewRulesMaster.text(for: language))
                        if currentState.outcome != .idle {
                            Text(currentHeadline)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(currentTint)
                        }
                        Text(currentReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: currentSymbol)
                        .foregroundStyle(currentTint)
                        .accessibilityHidden(true)
                }
            }
            .toggleStyle(.switch)
            .help(ContractCopy.copyPowerDescriptionMaster.text(for: language))

            VStack(alignment: .leading, spacing: MacTheme.space2) {
                HStack(alignment: .top, spacing: MacTheme.space4) {
                    statusMetric(
                        title: ContractCopy.copyMonitorDisplayStatusTitle.text(for: language),
                        value: lidValue
                    )
                    statusMetric(
                        title: ContractCopy.copyMonitorBatterySource.text(for: language),
                        value: powerSourceValue
                    )
                }
                HStack(alignment: .top, spacing: MacTheme.space4) {
                    statusMetric(
                        title: ContractCopy.copyPowerSectionSafety.text(for: language),
                        value: guardValue
                    )
                    statusMetric(
                        title: ContractCopy.copyPowerStatusExternalDisplay.text(for: language),
                        value: externalDisplayValue
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: MacTheme.space2) {
                Button {
                    model.displaySleepNow()
                } label: {
                    Label(
                        ContractCopy.copyMonitorDisplayActionSleep.text(for: language),
                        systemImage: "display"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    model.openDisplaySettings()
                } label: {
                    Label(
                        ContractCopy.copyMonitorDisplayActionSettings.text(for: language),
                        systemImage: "gearshape"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ContractCopy.copyMonitorDisplayActionsTitle.text(for: language))
        } header: {
            Text(ContractCopy.copyScreenPowerCurrentStateTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
                .id(ScreenPowerControlTarget.currentState.rawValue)
        } footer: {
            VStack(alignment: .leading, spacing: MacTheme.space1) {
                if hasExternalSleepConflict {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerAlertExternalConflict.text(for: language),
                        kind: .error
                    )
                }
                if thermalNeedsAttention {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerAlertThermal.text(for: language),
                        kind: .warning
                    )
                }
            }
        }
    }

    private func statusMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(MacTheme.textSecondary)
            Text(value)
                .font(.callout)
                .foregroundStyle(MacTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Lid open

    private var lidOpenSection: some View {
        Section {
            LabeledContent(ContractCopy.copyPowerSectionSession.text(for: language)) {
                Label(
                    sessionIsActive
                        ? ContractCopy.copyPowerSessionActive.text(for: language)
                        : ContractCopy.copyPowerSessionInactive.text(for: language),
                    systemImage: sessionIsActive ? "checkmark.circle.fill" : "pause.circle"
                )
                .foregroundStyle(sessionIsActive ? MacTheme.successText : MacTheme.textSecondary)
            }

            if model.hasManualSession {
                activeSessionSummary
            } else {
                sessionSetup
            }

            if !supportingReasons.isEmpty {
                supportingReasonsView
            }

            Toggle(isOn: Binding(
                get: { model.powerConfig.keepAwakeOnAdapter },
                set: { model.setPowerKeepAwakeOnAdapter($0) }
            )) {
                Text(ContractCopy.copyPowerRulesAdapter.text(for: language))
            }
            .toggleStyle(.switch)

            Toggle(isOn: Binding(
                get: { model.powerConfig.keepAwakeOnBattery },
                set: { model.setPowerKeepAwakeOnBattery($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ContractCopy.copyPowerRulesBattery.text(for: language))
                    Text(ContractCopy.copyPowerRulesBatteryHint.text(for: language))
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            DisclosureGroup(isExpanded: $advancedRulesExpanded) {
                advancedRulesContent
            } label: {
                Label(
                    ContractCopy.copyPowerSectionAdvanced.text(for: language),
                    systemImage: "shield.lefthalf.filled"
                )
                .font(.callout)
            }
        } header: {
            Text(ContractCopy.copyScreenPowerLidOpenTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
                .id(ScreenPowerControlTarget.lidOpen.rawValue)
        } footer: {
            VStack(alignment: .leading, spacing: MacTheme.space1) {
                Text(ContractCopy.copyPowerDescriptionMaster.text(for: language))
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.sleepProtectionEnabled || !model.powerConfig.enabled {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerErrorMasterOff.text(for: language),
                        kind: .warning
                    )
                }
                if let message = safetyVetoMessage {
                    MonitorFormNotice(message: message, kind: .warning)
                }
                if let error = powerExecutionError {
                    MonitorFormNotice(message: executionErrorText(error), kind: .error)
                } else if let outcome {
                    MonitorFormNotice(message: outcome.message, kind: outcome.kind)
                } else if let message = model.statusMessage, !message.isEmpty {
                    MonitorFormNotice(message: message, kind: .info)
                }
            }
        }
    }

    private var activeSessionSummary: some View {
        HStack(alignment: .center, spacing: MacTheme.space2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.sessionMode.map(sessionModeTitle) ?? ContractCopy.copyPowerSessionActive.text(for: language))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(MacTheme.textPrimary)
                Text(sessionRemainingText)
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
            }
            Spacer(minLength: MacTheme.space2)
            Button {
                model.endSession()
                outcome = ScreenPowerOutcome(
                    message: ContractCopy.copyStateSuccess.text(for: language),
                    kind: .success
                )
            } label: {
                Label(ContractCopy.copyPowerSessionEnd.text(for: language), systemImage: "stop.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .accessibilityElement(children: .contain)
    }

    private var sessionSetup: some View {
        Group {
            Picker(
                ContractCopy.copyPowerSessionMode.text(for: language),
                selection: $sessionMode
            ) {
                ForEach(PowerSessionPresentation.availableModes) { mode in
                    Text(sessionModeTitle(mode)).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .accessibilityLabel(ContractCopy.copyPowerSessionMode.text(for: language))

            Picker(
                ContractCopy.copyPowerSessionDuration.text(for: language),
                selection: $sessionDuration
            ) {
                ForEach(PowerRuntime.SessionDuration.allCases) { duration in
                    Text(durationTitle(duration)).tag(duration)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .accessibilityLabel(ContractCopy.copyPowerSessionDuration.text(for: language))

            HStack(alignment: .center, spacing: MacTheme.space2) {
                Text(sessionSetupStatusText)
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                Spacer(minLength: MacTheme.space2)
                Button {
                    let started = model.startSession(mode: sessionMode, duration: sessionDuration)
                    outcome = ScreenPowerOutcome(
                        message: (started ? ContractCopy.copyStateSuccess : ContractCopy.copyStateError)
                            .text(for: language),
                        kind: started ? .success : .error
                    )
                } label: {
                    Label(ContractCopy.copyPowerSessionStart.text(for: language), systemImage: "play.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canStartSession)
                .help(ContractCopy.copyPowerSessionStartHint.text(for: language))
            }
        }
    }

    private var supportingReasonsView: some View {
        VStack(alignment: .leading, spacing: MacTheme.space1) {
            ForEach(supportingReasons) { reason in
                HStack(alignment: .firstTextBaseline, spacing: MacTheme.space2) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(MacTheme.successText)
                        .accessibilityHidden(true)
                    Text(reason.title)
                        .font(.caption)
                        .foregroundStyle(MacTheme.textPrimary)
                    Spacer(minLength: MacTheme.space2)
                    if let detail = reason.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(MacTheme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 2)
    }

    private var advancedRulesContent: some View {
        VStack(alignment: .leading, spacing: MacTheme.space2) {
            LabeledContent(ContractCopy.copyPowerRulesBatteryFloor.text(for: language)) {
                HStack(spacing: MacTheme.space2) {
                    Text("\(model.powerConfig.batteryFloorPercent)%")
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                        .frame(minWidth: 34, alignment: .trailing)
                    Stepper(
                        ContractCopy.copyPowerRulesBatteryFloor.text(for: language),
                        value: Binding(
                            get: { Int(model.powerConfig.batteryFloorPercent) },
                            set: { model.setPowerBatteryFloor($0) }
                        ),
                        in: 5...50,
                        step: 5
                    )
                    .labelsHidden()
                    .accessibilityLabel(ContractCopy.copyPowerRulesBatteryFloor.text(for: language))
                    .accessibilityValue("\(model.powerConfig.batteryFloorPercent)%")
                }
            }
            .help(ContractCopy.copyPowerRulesBatteryFloorHint.text(for: language))

            Toggle(isOn: Binding(
                get: { model.powerConfig.yieldOnLowPowerMode },
                set: { model.setPowerYieldOnLowPowerMode($0) }
            )) {
                Text(ContractCopy.copyPowerStatusLowPowerMode.text(for: language))
            }
            .toggleStyle(.switch)
            .help(ContractCopy.copyPowerRulesLowPowerHint.text(for: language))

            Toggle(isOn: Binding(
                get: { model.powerConfig.heatGuardEnabled },
                set: { model.setPowerHeatGuard($0) }
            )) {
                Text(ContractCopy.copyPowerRulesHeatGuard.text(for: language))
            }
            .toggleStyle(.switch)
            .help(ContractCopy.copyPowerRulesHeatGuardHint.text(for: language))
        }
    }

    // MARK: - Lid closed

    private var lidClosedSection: some View {
        Section {
            Picker(
                ContractCopy.copyLidHoldPolicy.text(for: language),
                selection: Binding(
                    get: { model.closedLidPowerPolicy },
                    set: { model.setClosedLidPowerPolicy($0) }
                )
            ) {
                ForEach(ClosedLidPowerPolicy.allCases, id: \.self) { policy in
                    Text(policyTitle(policy)).tag(policy)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .help(ContractCopy.copyPowerRulesLidHint.text(for: language))
            .accessibilityLabel(ContractCopy.copyLidHoldPolicy.text(for: language))

            if ClosedLidSettingsPresentation.showsTimeCap(for: model.closedLidPowerPolicy) {
                Picker(
                    ContractCopy.copyMonitorDisplayTimeCap.text(for: language),
                    selection: Binding(
                        get: { Int(model.powerConfig.closedLidTimeCapMinutes) },
                        set: { model.setPowerClosedLidTimeCapMinutes($0) }
                    )
                ) {
                    ForEach(ClosedLidSettingsPresentation.timeCapOptions, id: \.self) { minutes in
                        Text(SettingsFormat.duration(seconds: Int64(minutes) * 60, language: language))
                            .tag(minutes)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .help(ContractCopy.copyMonitorDisplayTimeCapHint.text(for: language))
                .accessibilityLabel(ContractCopy.copyMonitorDisplayTimeCap.text(for: language))

                Picker(
                    ContractCopy.copyMonitorDisplayMode.text(for: language),
                    selection: Binding(
                        get: { effectiveDisplayMode },
                        set: { model.setDisplayClosedLidMode($0) }
                    )
                ) {
                    Text(ContractCopy.copyMonitorDisplayModeOff.text(for: language))
                        .tag(ClosedLidDisplayMode.displayOff)
                    Text(ContractCopy.copyMonitorDisplayModeBlack.text(for: language))
                        .tag(ClosedLidDisplayMode.blackScreenPipeline)
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .disabled(model.helperStatus != .match)
                .accessibilityLabel(ContractCopy.copyMonitorDisplayMode.text(for: language))

                Toggle(isOn: Binding(
                    get: { model.displayConfig.pauseWhenExternalDisplayConnected },
                    set: { model.setDisplayPauseWithExternalDisplay($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ContractCopy.copyPowerRulesExternalDisplay.text(for: language))
                        Text(ContractCopy.copyPowerRulesExternalDisplayHint.text(for: language))
                            .font(.caption)
                            .foregroundStyle(MacTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(model.helperStatus != .match)
                .help(ContractCopy.copyPowerRulesExternalDisplayHint.text(for: language))
            }
        } header: {
            Text(ContractCopy.copyScreenPowerLidClosedTitle.text(for: language))
                .accessibilityAddTraits(.isHeader)
                .id(ScreenPowerControlTarget.lidClosed.rawValue)
        } footer: {
            VStack(alignment: .leading, spacing: MacTheme.space1) {
                if model.helperStatus != .match || model.helperServiceState != .enabled {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerAlertHelperMissing.text(for: language),
                        kind: .warning
                    )
                }
                if !model.sleepProtectionEnabled || !model.powerConfig.enabled {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerErrorMasterOff.text(for: language),
                        kind: .warning
                    )
                }
                if let error = closedLidRuntimeError {
                    MonitorFormNotice(message: error, kind: .error)
                }
                if let message = ClosedLidSettingsPresentation.guardMessage(
                    for: model.decision.safetyVetoes,
                    policy: model.closedLidPowerPolicy,
                    language: language
                ) {
                    MonitorFormNotice(message: message, kind: .warning)
                }
                if model.closedLidPowerPolicy == .battery || model.closedLidPowerPolicy == .any {
                    MonitorFormNotice(
                        message: ContractCopy.copyLidWarning.text(for: language),
                        kind: .warning
                    )
                }

                Text(ContractCopy.copyLidHoldPolicyHint.text(for: language))
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if ClosedLidSettingsPresentation.showsTimeCap(for: model.closedLidPowerPolicy),
                   !model.closedLidZeroBrightnessAvailability.isAvailable {
                    MonitorFormNotice(
                        message: ContractCopy.copyPowerRulesClosedLidZeroBrightnessUnavailable.text(for: language),
                        kind: .warning
                    )
                }

                if effectiveDisplayMode == .blackScreenPipeline {
                    Text(ContractCopy.copyPowerRulesClosedLidZeroBrightnessHint.text(for: language))
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = model.closedLidZeroBrightnessError, !error.isEmpty,
                   model.displayConfig.closedLidDisplayMode == .blackScreenPipeline {
                    MonitorFormNotice(
                        message: "\(ContractCopy.copyPowerRulesClosedLidZeroBrightnessFailed.text(for: language)) \(error)",
                        kind: .warning
                    )
                }
            }
        }
    }

    // MARK: - History

    private var historySection: some View {
        Section {
            DisclosureGroup(isExpanded: $historyExpanded) {
                if model.recentHistory.isEmpty {
                    Label(
                        ContractCopy.copyPowerHistoryNoEvents.text(for: language),
                        systemImage: "tray"
                    )
                    .font(.callout)
                    .foregroundStyle(MacTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.recentHistory.enumerated()), id: \.element.id) { index, event in
                            historyRow(event)
                            if index < model.recentHistory.count - 1 {
                                Divider().overlay(MacTheme.divider)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: MacTheme.space2) {
                    Label(
                        ContractCopy.copyPowerSectionHistory.text(for: language),
                        systemImage: "clock.arrow.circlepath"
                    )
                    Spacer(minLength: MacTheme.space2)
                    Text(ContractCopy.copyPowerHistoryWindow.text(for: language))
                        .font(.caption)
                        .foregroundStyle(MacTheme.textSecondary)
                }
            }
        } footer: {
            Text(ContractCopy.copyPowerHistoryHint.text(for: language))
                .font(.caption)
                .foregroundStyle(MacTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func historyRow(_ event: PowerHistoryEvent) -> some View {
        HStack(alignment: .center, spacing: MacTheme.space2) {
            Text(Self.historyTime.string(
                from: Date(timeIntervalSince1970: TimeInterval(event.atEpochSeconds))
            ))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(MacTheme.textSecondary)
            .frame(width: 38, alignment: .leading)
            Image(systemName: historySymbol(event.kind))
                .font(.caption)
                .foregroundStyle(historyColor(event.kind))
                .frame(width: 16)
            Text(historyTitle(event.kind))
                .font(.callout)
                .foregroundStyle(MacTheme.textPrimary)
            Spacer(minLength: MacTheme.space2)
            if let detail = historyDetail(event) {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(MacTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
    }

    private static let historyTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    // MARK: - Derived state

    private var currentState: ScreenPowerCurrentState {
        ScreenPowerPresentation.currentState(
            observation: model.observation,
            decision: model.decision,
            displayConfig: model.displayConfig,
            powerConfig: model.powerConfig,
            helperStatus: model.helperStatus,
            helperServiceState: model.helperServiceState,
            zeroBrightnessAvailable: model.closedLidZeroBrightnessAvailability.isAvailable
        )
    }

    private var effectiveDisplayMode: ClosedLidDisplayMode {
        ScreenPowerPresentation.effectiveClosedLidDisplayMode(
            model.displayConfig,
            zeroBrightnessAvailable: model.closedLidZeroBrightnessAvailability.isAvailable
        )
    }

    private var currentHeadline: String {
        return switch currentState.outcome {
        case .powerOff:
            ContractCopy.copyPowerRulesOff.text(for: language)
        case .helperUnavailable:
            ContractCopy.copyPowerStatusGuardMissing.text(for: language)
        case .paused:
            ContractCopy.copyPowerSessionInactive.text(for: language)
        case let .lidHeld(mode):
            switch mode {
            case .displayOff:
                ContractCopy.copyPowerSessionLidDisplayOff.text(for: language)
            case .blackScreenPipeline:
                ContractCopy.copyPowerSessionLidZeroBrightness.text(for: language)
            case .system:
                ContractCopy.copyPowerSessionLid.text(for: language)
            }
        case .sleep:
            ContractCopy.copyLidHoldPolicySleep.text(for: language)
        case .systemAwake:
            ContractCopy.copyPowerSessionSystem.text(for: language)
        case .displayAwake:
            ContractCopy.copyPowerSessionDisplay.text(for: language)
        case .idle:
            ContractCopy.copyPowerSessionInactive.text(for: language)
        case .unknown:
            ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var currentReason: String {
        return switch currentState.outcome {
        case .powerOff:
            ContractCopy.copyPowerErrorMasterOff.text(for: language)
        case .helperUnavailable:
            ContractCopy.copyPowerAlertHelperMissing.text(for: language)
        case let .paused(vetoes):
            pausedReason(vetoes)
        case .lidHeld:
            ContractCopy.copyPowerSessionReasonLid.text(for: language)
        case .sleep:
            ContractCopy.copyLidHoldPolicyHint.text(for: language)
        case .systemAwake, .displayAwake:
            ContractCopy.copyPowerSessionStartHint.text(for: language)
        case .idle:
            ContractCopy.copyPowerSessionNone.text(for: language)
        case .unknown:
            ContractCopy.copyScreenPowerSummary.text(for: language)
        }
    }

    private func pausedReason(_ vetoes: [SafetyVeto]) -> String {
        let reasons = vetoes.compactMap {
            ClosedLidSettingsPresentation.guardReason($0, language: language)
        }
        return String(
            format: ContractCopy.copyMonitorDisplayGuardPaused.text(for: language),
            reasons.joined(separator: " · ")
        )
    }

    private var currentSymbol: String {
        switch currentState.outcome {
        case .powerOff: "power"
        case .helperUnavailable: "exclamationmark.shield"
        case .paused: "pause.circle"
        case .lidHeld: "laptopcomputer"
        case .sleep: "moon.fill"
        case .systemAwake: "desktopcomputer"
        case .displayAwake: "display"
        case .idle: "sun.max"
        case .unknown: "questionmark.circle"
        }
    }

    private var currentTint: Color {
        switch currentState.outcome {
        case .powerOff, .helperUnavailable, .paused:
            MacTheme.warningText
        case .lidHeld, .systemAwake, .displayAwake:
            MacTheme.successText
        case .sleep, .idle, .unknown:
            MacTheme.textSecondary
        }
    }

    private var lidValue: String {
        switch currentState.lidState {
        case .open: ContractCopy.copyScreenPowerLidOpenTitle.text(for: language)
        case .closed: ContractCopy.copyScreenPowerLidClosedTitle.text(for: language)
        case .unknown: ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var powerSourceValue: String {
        switch model.observation.powerState {
        case .charging, .charged, .acPower:
            ContractCopy.copyPowerStatusAdapter.text(for: language)
        case .discharging:
            ContractCopy.copyMonitorPowerStateBattery.text(for: language)
        case .unknown:
            ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var guardValue: String {
        currentState.helperReady
            ? ContractCopy.copyPowerStatusGuardReady.text(for: language)
            : ContractCopy.copyPowerStatusGuardMissing.text(for: language)
    }

    private var externalDisplayValue: String {
        guard let count = model.observation.externalDisplayCount else {
            return ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
        return count == 0
            ? ContractCopy.copyPowerStatusNoExternalDisplay.text(for: language)
            : String(count)
    }

    private var sessionIsActive: Bool {
        model.hasManualSession ||
            model.decision.preventUserIdleSystemSleep ||
            model.decision.preventUserIdleDisplaySleep
    }

    private var canStartSession: Bool {
        model.sleepProtectionEnabled &&
            model.powerConfig.enabled &&
            (!model.hasManualSession || model.sessionMode != sessionMode)
    }

    private var sessionSetupStatusText: String {
        sessionIsActive
            ? ContractCopy.copyPowerSessionActive.text(for: language)
            : ContractCopy.copyPowerSessionNone.text(for: language)
    }

    private var sessionRemainingText: String {
        guard let remaining = model.remainingSeconds else {
            return ContractCopy.copyPowerSessionDurationOpen.text(for: language)
        }
        return "\(ContractCopy.copyPowerSessionExpires.text(for: language)) \(SettingsFormat.duration(seconds: remaining, language: language))"
    }

    private var supportingReasons: [ScreenPowerReason] {
        let reasons = powerReasons
        guard model.hasManualSession else { return reasons }
        return reasons.filter { $0.id != "session" }
    }

    private var powerReasons: [ScreenPowerReason] {
        var result: [ScreenPowerReason] = []
        if model.decision.automaticRuleApplied {
            result.append(
                ScreenPowerReason(
                    id: "automatic",
                    title: ContractCopy.copyPowerSessionReasonAdapter.text(for: language),
                    detail: ContractCopy.copyPowerSessionActive.text(for: language)
                )
            )
        }
        if model.hasManualSession, let mode = model.sessionMode {
            result.append(
                ScreenPowerReason(
                    id: "session",
                    title: sessionModeTitle(mode),
                    detail: model.remainingSeconds.map {
                        "\(ContractCopy.copyPowerSessionExpires.text(for: language)) \(SettingsFormat.duration(seconds: $0, language: language))"
                    } ?? ContractCopy.copyPowerSessionDurationOpen.text(for: language)
                )
            )
        }
        if let remaining = model.appState.idleCancelRemainingSeconds?.int64Value {
            result.append(
                ScreenPowerReason(
                    id: "legacy-idle-timer",
                    title: ContractCopy.copyPowerSessionSystem.text(for: language),
                    detail: SettingsFormat.duration(seconds: remaining, language: language)
                )
            )
        }
        if !model.appState.idleSleepAvailable,
           !model.decision.preventUserIdleSystemSleep,
           model.appState.idleCancelRemainingSeconds == nil {
            result.append(
                ScreenPowerReason(
                    id: "engine-idle",
                    title: ContractCopy.copyPowerSessionSystem.text(for: language),
                    detail: ContractCopy.copyPowerSessionActive.text(for: language)
                )
            )
        }
        return result
    }

    private var safetyVetoMessage: String? {
        var seen = Set<String>()
        let messages = powerSafetyVetoes.compactMap { veto -> String? in
            let text = vetoText(veto)
            guard seen.insert(text).inserted else { return nil }
            return text
        }
        return messages.isEmpty ? nil : messages.joined(separator: "\n")
    }

    private var powerSafetyVetoes: [SafetyVeto] {
        model.decision.safetyVetoes.filter { veto in
            switch veto {
            case .closedLidDisabled,
                 .helperUnavailable,
                 .externalDisplayConnected,
                 .externalDisplayUnknown:
                false
            default:
                true
            }
        }
    }

    private var powerExecutionError: String? {
        guard let error = model.executionError else { return nil }
        if error == "helper-unavailable" || error == "lid-hold-not-applied" {
            return nil
        }
        return error
    }

    private var closedLidRuntimeError: String? {
        guard let error = model.executionError,
              error != model.closedLidZeroBrightnessError
        else { return nil }
        return switch error {
        case "helper-unavailable":
            ContractCopy.copyPowerAlertHelperMissing.text(for: language)
        case "lid-hold-not-applied":
            ContractCopy.copyPowerErrorLidNotApplied.text(for: language)
        default:
            error
        }
    }

    private var thermalNeedsAttention: Bool {
        model.observation.thermalState == .serious || model.observation.thermalState == .critical
    }

    private var hasExternalSleepConflict: Bool {
        model.snapshot.sleepDisabled?.boolValue == true &&
            model.snapshot.covioOwnsSleepDisabled?.boolValue != true
    }

    private func sessionModeTitle(_ mode: PowerRuntime.SessionMode) -> String {
        switch mode {
        case .system:
            ContractCopy.copyPowerSessionSystem.text(for: language)
        case .display:
            ContractCopy.copyPowerSessionDisplay.text(for: language)
        case .lid:
            model.powerConfig.closedLidZeroBrightness &&
                model.closedLidZeroBrightnessAvailability.isAvailable
                ? ContractCopy.copyPowerSessionLidZeroBrightness.text(for: language)
                : ContractCopy.copyPowerSessionLidDisplayOff.text(for: language)
        }
    }

    private func durationTitle(_ duration: PowerRuntime.SessionDuration) -> String {
        switch duration {
        case .fifteenMinutes: ContractCopy.copyPowerSessionDuration15m.text(for: language)
        case .oneHour: ContractCopy.copyPowerSessionDuration1h.text(for: language)
        case .twoHours: ContractCopy.copyPowerSessionDuration2h.text(for: language)
        case .fourHours: ContractCopy.copyPowerSessionDuration4h.text(for: language)
        case .untilOff: ContractCopy.copyPowerSessionDurationOpen.text(for: language)
        }
    }

    private func policyTitle(_ policy: ClosedLidPowerPolicy) -> String {
        switch policy {
        case .sleep: ContractCopy.copyLidHoldPolicySleep.text(for: language)
        case .adapter: ContractCopy.copyLidHoldPolicyAdapter.text(for: language)
        case .battery: ContractCopy.copyLidHoldPolicyBattery.text(for: language)
        case .any: ContractCopy.copyLidHoldPolicyAny.text(for: language)
        }
    }

    private func executionErrorText(_ error: String) -> String {
        switch error {
        case "sleep-protection-disabled":
            ContractCopy.copyPowerErrorMasterOff.text(for: language)
        case "lid-hold-not-applied":
            ContractCopy.copyPowerErrorLidNotApplied.text(for: language)
        case "helper-unavailable":
            ContractCopy.copyPowerAlertHelperMissing.text(for: language)
        default:
            error
        }
    }

    private func vetoText(_ veto: SafetyVeto) -> String {
        switch veto {
        case .powerDisabled:
            ContractCopy.copyPowerRulesOff.text(for: language)
        case .batteryFloor:
            ContractCopy.copyPowerRulesBatteryFloor.text(for: language)
        case .thermalSerious, .thermalCritical:
            ContractCopy.copyPowerAlertThermal.text(for: language)
        case .lowPowerMode:
            ContractCopy.copyPowerStatusLowPowerMode.text(for: language)
        case .closedLidTimeCap:
            ContractCopy.copyMonitorDisplayTimeCap.text(for: language)
        case .closedLidDisabled:
            ContractCopy.copyPowerRulesLid.text(for: language)
        case .helperUnavailable:
            ContractCopy.copyPowerStatusGuardMissing.text(for: language)
        case .batteryStateUnknown:
            ContractCopy.copyMonitorStateUnknown.text(for: language)
        case .externalDisplayConnected, .externalDisplayUnknown:
            ContractCopy.copyPowerStatusExternalDisplay.text(for: language)
        case .sleepDisabledStateUnknown, .externalSleepDisabledConflict:
            ContractCopy.copyPowerAlertExternalConflict.text(for: language)
        case .explicitlyPaused:
            ContractCopy.copyPowerSessionInactive.text(for: language)
        }
    }

    private func historyTitle(_ kind: PowerHistoryKind) -> String {
        switch kind {
        case .adapterConnected:
            ContractCopy.copyPowerHistoryAdapterConnected.text(for: language)
        case .adapterDisconnected:
            ContractCopy.copyPowerHistoryAdapterDisconnected.text(for: language)
        case .slept:
            ContractCopy.copyPowerHistorySlept.text(for: language)
        case .darkWake, .fullWake:
            ContractCopy.copyPowerHistoryWoke.text(for: language)
        case .holdStarted:
            ContractCopy.copyPowerHistoryHoldStarted.text(for: language)
        case .guardReleased:
            ContractCopy.copyPowerHistoryGuardReleased.text(for: language)
        case .externalConflict:
            ContractCopy.copyPowerAlertExternalConflict.text(for: language)
        case .externalConflictCleared:
            ContractCopy.copyPowerHistoryExternalConflictCleared.text(for: language)
        default:
            ContractCopy.copyStateWarning.text(for: language)
        }
    }

    private func historyDetail(_ event: PowerHistoryEvent) -> String? {
        let detail = event.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return detail.isEmpty ? nil : detail
    }

    private func historySymbol(_ kind: PowerHistoryKind) -> String {
        switch kind {
        case .adapterConnected, .adapterDisconnected: "powerplug.fill"
        case .slept: "moon.fill"
        case .darkWake: "moon.haze.fill"
        case .fullWake: "sun.max.fill"
        case .holdStarted: "cup.and.saucer.fill"
        case .guardReleased: "shield.slash.fill"
        case .externalConflict: "exclamationmark.triangle.fill"
        case .externalConflictCleared: "checkmark.shield.fill"
        default: "circle.fill"
        }
    }

    private func historyColor(_ kind: PowerHistoryKind) -> Color {
        switch kind {
        case .guardReleased, .externalConflict: MacTheme.warningText
        case .fullWake, .externalConflictCleared: MacTheme.successText
        default: MacTheme.textSecondary
        }
    }
}

private struct ChargeLimitSection: View {
    let model: any ChargeLimitControlModel
    let currentChargePercent: Int?
    let language: AppLanguage

    @State private var pendingLimit: Double
    @State private var pendingActiveDischarge: Bool
    @State private var busy = false
    @State private var localError: String?

    init(
        model: any ChargeLimitControlModel,
        currentChargePercent: Int?,
        language: AppLanguage
    ) {
        self.model = model
        self.currentChargePercent = currentChargePercent
        self.language = language
        _pendingLimit = State(initialValue: Double(model.chargeLimitPercent))
        _pendingActiveDischarge = State(initialValue: model.chargeLimitActiveDischarge)
    }

    private var isEnabled: Bool { model.chargeLimitEnabled }

    private var status: ChargeLimitHelperStatus? { model.chargeLimitStatus }

    private var controlsDisabled: Bool {
        busy || model.helperStatus != .match || status?.phase == "unsupported"
    }

    private var statusSymbol: String {
        guard model.helperStatus == .match else { return "exclamationmark.triangle.fill" }
        if localError != nil { return "exclamationmark.triangle.fill" }
        guard model.chargeLimitEnabled else { return "gearshape.fill" }
        guard let status else { return "exclamationmark.triangle.fill" }
        if status.bypassEngaged { return "powerplug.fill" }
        return switch status.phase {
        case "charging", "full": "bolt.fill"
        case "discharging": "arrow.down.circle.fill"
        case "stoppingDischarge": "arrow.down.circle"
        case "holding", "sailing", "aboveLimit": "pause.circle.fill"
        case "applying", "calibration", "systemProtection": "arrow.triangle.2.circlepath"
        case "unplugged": "powerplug"
        case "unsupported", "conflict", "error": "exclamationmark.triangle.fill"
        default: "gearshape.fill"
        }
    }

    private var statusColor: Color {
        guard model.helperStatus == .match else { return MacTheme.warningText }
        if localError != nil { return MacTheme.errorText }
        guard model.chargeLimitEnabled else { return MacTheme.textSecondary }
        guard let status else { return MacTheme.warningText }
        if status.bypassEngaged { return MacTheme.successText }
        return switch status.phase {
        case "charging", "full", "holding", "sailing", "aboveLimit":
            MacTheme.successText
        case "discharging", "stoppingDischarge", "applying", "calibration",
             "systemProtection", "unplugged":
            MacTheme.warningText
        case "unsupported", "conflict", "error":
            MacTheme.errorText
        default:
            MacTheme.textSecondary
        }
    }

    private var statusText: String {
        guard model.helperStatus == .match else {
            return ContractCopy.copyMonitorPowerChargeLimitHelperRequired.text(for: language)
        }
        if let localError { return localError }
        guard model.chargeLimitEnabled else {
            return ContractCopy.copyMonitorPowerChargeLimitStateSystem.text(for: language)
        }
        guard let status, status.enabled else {
            return ContractCopy.copyMonitorPowerChargeLimitFailed.text(for: language)
        }
        if status.bypassEngaged {
            return ContractCopy.copyMonitorPowerChargeLimitStateBypass.text(for: language)
        }
        return switch status.phase {
        case "applying":
            ContractCopy.copyMonitorPowerChargeLimitApplying.text(for: language)
        case "discharging":
            ContractCopy.copyMonitorPowerChargeLimitStateDischarging.text(for: language)
        case "stoppingDischarge":
            ContractCopy.copyMonitorPowerChargeLimitStateStoppingDischarge.text(for: language)
        case "charging":
            ContractCopy.copyMonitorStateCharging.text(for: language)
        case "holding":
            ContractCopy.copyMonitorPowerChargeLimitStateHolding.text(for: language)
        case "sailing":
            ContractCopy.copyMonitorPowerChargeLimitStateSailing.text(for: language)
        case "aboveLimit":
            ContractCopy.copyMonitorPowerChargeLimitStateAboveLimit.text(for: language)
        case "full":
            ContractCopy.copyMonitorStateCharged.text(for: language)
        case "calibration":
            ContractCopy.copyMonitorPowerChargeLimitStateCalibration.text(for: language)
        case "systemProtection":
            ContractCopy.copyMonitorPowerChargeLimitStateProtection.text(for: language)
        case "conflict":
            ContractCopy.copyMonitorPowerChargeLimitStateConflict.text(for: language)
        case "unplugged":
            ContractCopy.copyMonitorPowerChargeLimitStateUnplugged.text(for: language)
        case "unsupported":
            ContractCopy.copyMonitorPowerChargeLimitUnsupported.text(for: language)
        case "helperMissing":
            ContractCopy.copyMonitorPowerChargeLimitHelperRequired.text(for: language)
        case "error":
            ContractCopy.copyMonitorPowerChargeLimitStateError.text(for: language)
        default:
            ContractCopy.copyMonitorPowerChargeLimitStateSystem.text(for: language)
        }
    }

    private var resumeText: String {
        let limit = status?.userLimitPercent ?? Int(model.chargeLimitPercent)
        let resume = ChargeLimitPolicy.shared.resumeThreshold(upperLimitPercent: Int32(limit))
        return "\(resume)%"
    }

    private func reading(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.title3.weight(.medium))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: MacTheme.space3) {
                reading(
                    ContractCopy.copyMonitorPowerChargeLimitCurrentCharge.text(for: language),
                    currentChargePercent.map { "\($0)%" } ?? "—"
                )
                reading(
                    ContractCopy.copyMonitorPowerChargeLimitCurrentTarget.text(for: language),
                    MonitorPowerFormat.percent(status?.targetPercent.map(Double.init))
                )
                reading(ContractCopy.copyMonitorPowerChargeLimitResumeAt.text(for: language), resumeText)
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: MacTheme.space1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ContractCopy.copyMonitorPowerChargeLimitTitle.text(for: language))
                    Spacer(minLength: MacTheme.space2)
                    Text("\(Int(pendingLimit))%")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(MacTheme.textPrimary)
                        .monospacedDigit()
                }
                Slider(
                    value: $pendingLimit,
                    in: Double(CHARGE_LIMIT_MIN_PERCENT)...Double(CHARGE_LIMIT_MAX_PERCENT),
                    step: Double(CHARGE_LIMIT_STEP_PERCENT)
                ) {
                    Text(ContractCopy.copyMonitorPowerChargeLimitTitle.text(for: language))
                } minimumValueLabel: {
                    Text("\(CHARGE_LIMIT_MIN_PERCENT)%")
                } maximumValueLabel: {
                    Text("\(CHARGE_LIMIT_MAX_PERCENT)%")
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(controlsDisabled)
                .accessibilityValue("\(Int(pendingLimit))%")
                .help("\(Int(pendingLimit))%")
            }

            Toggle(isOn: $pendingActiveDischarge) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ContractCopy.copyMonitorPowerChargeLimitActiveDischarge.text(for: language))
                    if pendingActiveDischarge {
                        Label(
                            ContractCopy.copyMonitorPowerChargeLimitActiveDischargeWarning.text(for: language),
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.caption)
                        .foregroundStyle(MacTheme.warningText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .toggleStyle(.switch)
            .disabled(
                controlsDisabled ||
                    pendingLimit >= 100 ||
                    status?.activeDischargeSupported == false
            )

            HStack(spacing: MacTheme.space2) {
                Spacer(minLength: 0)
                if isEnabled || status?.enabled == true {
                    Button(ContractCopy.copyMonitorPowerChargeLimitRestore.text(for: language)) {
                        restore()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || model.helperStatus != .match)
                }
                Button(isEnabled
                    ? ContractCopy.copyMonitorPowerChargeLimitApply.text(for: language)
                    : ContractCopy.copyMonitorPowerChargeLimitEnable.text(for: language)
                ) {
                    apply()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(controlsDisabled)
            }
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: MacTheme.space2) {
                Text(ContractCopy.copyMonitorPowerChargeLimitTitle.text(for: language))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize()
                Spacer(minLength: 0)
                Label(statusText, systemImage: statusSymbol)
                    .font(.callout.weight(.regular))
                    .foregroundStyle(statusColor)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
            }
        }
        .task {
            while !Task.isCancelled {
                model.refreshChargeLimitStatusInBackground()
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    break
                }
            }
        }
        .onChange(of: model.chargeLimitPercent) { _, value in
            pendingLimit = Double(value)
        }
        .onChange(of: model.chargeLimitActiveDischarge) { _, value in
            pendingActiveDischarge = value
        }
        .onChange(of: model.helperStatus) { _, _ in
            model.refreshChargeLimitStatusInBackground()
        }
    }

    private func apply() {
        busy = true
        let success = model.applyChargeLimit(
            Int(pendingLimit),
            activeDischarge: pendingActiveDischarge
        )
        busy = false
        localError = success ? nil : ContractCopy.copyMonitorPowerChargeLimitFailed.text(for: language)
    }

    private func restore() {
        busy = true
        let success = model.restoreChargeLimit()
        busy = false
        localError = success ? nil : ContractCopy.copyMonitorPowerChargeLimitFailed.text(for: language)
    }
}

private struct ScreenPowerReason: Identifiable {
    let id: String
    let title: String
    let detail: String?
}

private struct ScreenPowerOutcome {
    let message: String
    let kind: MacAlertKind
}
