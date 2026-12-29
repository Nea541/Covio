import AppKit
import SwiftUI

enum ClosedLidSettingsPresentation {
    static let timeCapOptions = [30, 60, 120, 240, 480, 1_440]

    static func showsTimeCap(for policy: ClosedLidPowerPolicy) -> Bool {
        policy.keepsAwake
    }

    static func guardMessage(
        for vetoes: [SafetyVeto],
        policy: ClosedLidPowerPolicy,
        language: AppLanguage
    ) -> String? {
        guard policy.keepsAwake else { return nil }
        var seen = Set<String>()
        let reasons = vetoes.compactMap { veto -> String? in
            guard let text = guardReason(veto, language: language) else { return nil }
            guard seen.insert(text).inserted else { return nil }
            return text
        }
        guard !reasons.isEmpty else { return nil }
        return String(
            format: ContractCopy.copyMonitorDisplayGuardPaused.text(for: language),
            reasons.joined(separator: " · ")
        )
    }

    static func guardReason(_ veto: SafetyVeto, language: AppLanguage) -> String? {
        switch veto {
        case .batteryFloor:
            ContractCopy.copyMonitorDisplayGuardBatteryFloor.text(for: language)
        case .thermalSerious, .thermalCritical:
            ContractCopy.copyMonitorDisplayGuardThermal.text(for: language)
        case .lowPowerMode:
            ContractCopy.copyMonitorDisplayGuardLowPowerMode.text(for: language)
        case .closedLidTimeCap:
            ContractCopy.copyMonitorDisplayGuardTimeCap.text(for: language)
        case .externalDisplayConnected:
            ContractCopy.copyMonitorDisplayGuardExternalDisplay.text(for: language)
        case .externalDisplayUnknown:
            ContractCopy.copyMonitorDisplayGuardExternalDisplayUnknown.text(for: language)
        case .batteryStateUnknown:
            ContractCopy.copyMonitorDisplayGuardBatteryStateUnknown.text(for: language)
        case .sleepDisabledStateUnknown:
            ContractCopy.copyMonitorDisplayGuardSleepStateUnknown.text(for: language)
        case .externalSleepDisabledConflict:
            ContractCopy.copyMonitorDisplayGuardSleepSettingConflict.text(for: language)
        case .closedLidDisabled:
            ContractCopy.copyMonitorDisplayGuardClosedLidDisabled.text(for: language)
        case .powerDisabled, .explicitlyPaused, .helperUnavailable:
            nil
        default:
            nil
        }
    }
}

/// `Monitor` 网格中的屏幕卡片。
///
/// 卡片显示状态、亮度和显示功耗。
/// 第三段打开详情与持久化设置。
struct MonitorDisplayCard: View {
    let display: MonitorSnapshot.Display
    let language: AppLanguage
    let powerModel: (any PowerManagementModel)?
    let popoverCoordinator: HubPopoverCoordinator?
    var popoverInitiallyPresented = false

    @AppStorage("monitor.display.detailsExpanded") private var detailsExpanded = false
    @State private var detailsPresented = false
    @State private var popoverID = UUID().uuidString
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggleDetails) {
            MonitorCardShell(
                kind: .display,
                accent: accent,
                language: language,
                combinesAccessibility: false
            ) {
                VStack(alignment: .leading, spacing: MacTheme.space2) {
                    HStack(spacing: MacTheme.space3) {
                        MonitorRing(
                            fraction: brightnessFraction,
                            accent: accent,
                            value: brightnessText
                        )
                        VStack(alignment: .leading, spacing: MacTheme.space1) {
                            Text(ContractCopy.copyMonitorDisplayBrightness.text(for: language))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(MacTheme.textSecondary)
                            Text(stateText)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(MacTheme.textPrimary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(ContractCopy.copyMonitorDisplayPower.text(for: language))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(MacTheme.textSecondary)
                                Text(powerText)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(MacTheme.textPrimary)
                                    .monospacedDigit()
                            }
                            if let powerUnavailableText {
                                Text(powerUnavailableText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(MacTheme.textSecondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    Spacer(minLength: 0)
                    MonitorDetailRows(details: detailRows)
                    actionRow
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            setDetailsPresented(popoverInitiallyPresented || shouldRestoreStoredPresentation)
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
                        onClose: { setDetailsPresented(false) }
                    )
                } else {
                    MonitorDisplayDetailPanel(
                        display: display,
                        language: language,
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
        .accessibilityHint(actionText)
        .onDisappear {
            popoverCoordinator?.setPresented(false, id: popoverID)
        }
    }

    private var accent: Color {
        MacTheme.color(ContractColors.tokenColorBrand)
    }

    private var detailRows: [MonitorDetail] {
        [
            MonitorDetail(
                ContractCopy.copyPowerStatusExternalDisplay.text(for: language),
                externalDisplayText
            ),
            MonitorDetail(
                ContractCopy.copyMonitorDisplayResolution.text(for: language),
                resolutionText
            ),
            MonitorDetail(
                ContractCopy.copyMonitorDisplayRefreshRate.text(for: language),
                refreshRateText
            ),
        ]
    }

    private var actionRow: some View {
        HStack(spacing: 4) {
            Text(actionText)
                .foregroundStyle(MacTheme.textSecondary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(accent)
                .rotationEffect(detailsPresented ? .degrees(90) : .zero)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.22),
                    value: detailsPresented
                )
        }
        .font(.system(size: 11, weight: .medium))
        .frame(minHeight: 16)
    }

    private var stateText: String {
        switch display.state {
        case .active: ContractCopy.copyMonitorDisplayStatusActive.text(for: language)
        case .asleep: ContractCopy.copyMonitorDisplayStatusAsleep.text(for: language)
        case .offline: ContractCopy.copyMonitorDisplayStatusOffline.text(for: language)
        case .unknown: ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var brightnessText: String {
        display.brightnessPercent.map { "\(Int(min(100, max(0, $0)).rounded()))%" }
            ?? "—"
    }

    private var brightnessFraction: Double? {
        guard let brightness = display.brightnessPercent, brightness.isFinite else {
            return nil
        }
        return min(1, max(0, brightness / 100))
    }

    private var powerText: String {
        MonitorPowerFormat.watts(display.powerWatts)
    }

    private var powerUnavailableText: String? {
        display.powerWatts == nil
            ? ContractCopy.copyMonitorDisplayPowerUnavailable.text(for: language)
            : nil
    }

    private var externalDisplayText: String {
        guard let count = display.externalDisplayCount else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return count == 0
            ? ContractCopy.copyPowerStatusNoExternalDisplay.text(for: language)
            : String(count)
    }

    private var resolutionText: String {
        guard let width = display.pixelWidth, let height = display.pixelHeight else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return "\(width) × \(height)"
    }

    private var refreshRateText: String {
        guard let refreshRate = display.refreshRate, refreshRate.isFinite else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return String(format: "%.0f Hz", refreshRate)
    }

    private var actionText: String {
        (detailsPresented
            ? ContractCopy.copyMonitorDisplayDetailsCollapse
            : ContractCopy.copyMonitorDisplayDetailsExpand)
            .text(for: language)
    }

    private var accessibilityLabel: String {
        [
            ContractCopy.copyMonitorTitleDisplay.text(for: language),
            stateText,
            "\(ContractCopy.copyMonitorDisplayBrightness.text(for: language)) \(brightnessText)",
            "\(ContractCopy.copyMonitorDisplayPower.text(for: language)) \(powerText)",
        ].joined(separator: ", ")
    }

    private func toggleDetails() {
        setDetailsPresented(!detailsPresented)
    }

    private var shouldRestoreStoredPresentation: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["COVIO_MONITOR_PREVIEW"] != "1" && detailsExpanded
        #else
        detailsExpanded
        #endif
    }

    private func setDetailsPresented(_ presented: Bool) {
        detailsPresented = presented
        popoverCoordinator?.setPresented(presented, id: popoverID)
    }
}

/// 读屏和动态预览在没有 Power 模型时使用的只读详情表单。
private struct MonitorDisplayDetailPanel: View {
    let display: MonitorSnapshot.Display
    let language: AppLanguage
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            MonitorPopoverHeader(
                systemImage: displaySymbol,
                title: ContractCopy.copyMonitorDisplayDetailsTitle.text(for: language),
                subtitle: stateText,
                tint: display.state == .asleep ? MacTheme.textSecondary : MacTheme.brand,
                closeLabel: ContractCopy.copyMonitorPowerDetailsClose.text(for: language),
                onClose: onClose
            )

            Form {
                Section {
                    LabeledContent(ContractCopy.copyMonitorDisplayBrightness.text(for: language)) {
                        Text(brightnessText)
                            .monospacedDigit()
                    }
                    LabeledContent(ContractCopy.copyMonitorDisplayPower.text(for: language)) {
                        Text(powerText)
                            .foregroundStyle(
                                display.powerWatts == nil
                                    ? MacTheme.textSecondary
                                    : MacTheme.textPrimary
                            )
                            .monospacedDigit()
                    }
                }

                Section {
                    LabeledContent(ContractCopy.copyPowerStatusExternalDisplay.text(for: language)) {
                        Text(externalDisplayText)
                            .monospacedDigit()
                    }
                    LabeledContent(ContractCopy.copyMonitorDisplayResolution.text(for: language)) {
                        Text(resolutionText)
                            .monospacedDigit()
                    }
                    LabeledContent(ContractCopy.copyMonitorDisplayRefreshRate.text(for: language)) {
                        Text(refreshRateText)
                            .monospacedDigit()
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.automatic)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(
            width: MonitorPopoverMetrics.width,
            height: MonitorPopoverMetrics.height(override: 420)
        )
    }

    private var displaySymbol: String {
        switch display.state {
        case .active, .asleep, .unknown:
            "display"
        case .offline:
            "display.trianglebadge.exclamationmark"
        }
    }

    private var stateText: String {
        switch display.state {
        case .active: ContractCopy.copyMonitorDisplayStatusActive.text(for: language)
        case .asleep: ContractCopy.copyMonitorDisplayStatusAsleep.text(for: language)
        case .offline: ContractCopy.copyMonitorDisplayStatusOffline.text(for: language)
        case .unknown: ContractCopy.copyMonitorStateUnknown.text(for: language)
        }
    }

    private var brightnessText: String {
        display.brightnessPercent.map { "\(Int(min(100, max(0, $0)).rounded()))%" }
            ?? ContractCopy.copyMonitorUnavailable.text(for: language)
    }

    private var powerText: String {
        display.powerWatts == nil
            ? ContractCopy.copyMonitorUnavailable.text(for: language)
            : MonitorPowerFormat.watts(display.powerWatts)
    }

    private var externalDisplayText: String {
        guard let count = display.externalDisplayCount else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return count == 0
            ? ContractCopy.copyPowerStatusNoExternalDisplay.text(for: language)
            : String(count)
    }

    private var resolutionText: String {
        guard let width = display.pixelWidth, let height = display.pixelHeight else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return "\(width) × \(height)"
    }

    private var refreshRateText: String {
        guard let refreshRate = display.refreshRate, refreshRate.isFinite else {
            return ContractCopy.copyMonitorUnavailable.text(for: language)
        }
        return String(format: "%.0f Hz", refreshRate)
    }
}
