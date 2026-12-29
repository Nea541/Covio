import SwiftUI

enum PowerSessionPresentation {
    static let availableModes: [PowerRuntime.SessionMode] = [.system, .display]
}

/// Compatibility wrapper for the shared Screen & Power control surface.
///
/// Both Monitor cards present `ScreenPowerControlPanel`; this wrapper keeps the
/// existing preview and test entry points on the same content implementation.
struct PowerManagementView: View {
    let model: any PowerManagementModel

    init(model: any PowerManagementModel) {
        self.model = model
    }

    var body: some View {
        ScreenPowerControlsContent(model: model)
    }
}

/// 电源管理面需要的最小运行时合同。
///
/// `AppRuntime` 提供真实系统状态与持久化动作。
/// 调试预览提供稳定的样本状态，便于检查布局与状态文案。
@MainActor
protocol PowerManagementModel: AnyObject {
    var language: AppLanguage { get }
    var sleepProtectionEnabled: Bool { get }
    var displayConfig: DisplayConfig { get }
    var closedLidPowerPolicy: ClosedLidPowerPolicy { get }
    var powerConfig: PowerConfig { get }
    var observation: PowerObservation { get }
    var snapshot: PowerSnapshot { get }
    var decision: PowerDecision { get }
    var helperStatus: HelperStatus { get }
    var helperServiceState: HelperServiceState { get }
    var executionError: String? { get }
    var hasManualSession: Bool { get }
    var sessionMode: PowerRuntime.SessionMode? { get }
    var remainingSeconds: Int64? { get }
    var recentHistory: [PowerHistoryEvent] { get }
    var closedLidZeroBrightnessPhase: ClosedLidZeroBrightnessPhase { get }
    var closedLidZeroBrightnessAvailability: ClosedLidBrightnessAvailability { get }
    var closedLidZeroBrightnessError: String? { get }
    var appState: AppState { get }
    var statusMessage: String? { get }
    var busy: Bool { get }

    func setPowerEnabled(_ enabled: Bool)
    func setPowerKeepAwakeOnAdapter(_ enabled: Bool)
    func setPowerKeepAwakeOnBattery(_ enabled: Bool)
    func setPowerYieldOnLowPowerMode(_ enabled: Bool)
    func setPowerHeatGuard(_ enabled: Bool)
    func setPowerBatteryFloor(_ percent: Int)
    func setPowerClosedLidTimeCapMinutes(_ minutes: Int)
    func setClosedLidPowerPolicy(_ policy: ClosedLidPowerPolicy)
    func setDisplayClosedLidMode(_ mode: ClosedLidDisplayMode)
    func setDisplayPauseWithExternalDisplay(_ enabled: Bool)
    func startSession(mode: PowerRuntime.SessionMode, duration: PowerRuntime.SessionDuration) -> Bool
    func endSession()
    func displaySleepNow()
    func openDisplaySettings()
}

/// 充电上限控制面需要的最小运行时合同。
///
/// `AppRuntime` 提供真实 helper 状态和写入动作；调试预览提供稳定样本。
@MainActor
protocol ChargeLimitControlModel: AnyObject {
    var chargeLimitEnabled: Bool { get }
    var chargeLimitPercent: Int32 { get }
    var chargeLimitActiveDischarge: Bool { get }
    var chargeLimitStatus: ChargeLimitHelperStatus? { get }
    var helperStatus: HelperStatus { get }
    func refreshChargeLimitStatusInBackground()
    @discardableResult
    func applyChargeLimit(_ percent: Int, activeDischarge: Bool) -> Bool
    @discardableResult
    func restoreChargeLimit() -> Bool
}

extension AppRuntime: PowerManagementModel {
    var sleepProtectionEnabled: Bool { config.enabled }
    var powerConfig: PowerConfig { config.power }
    var observation: PowerObservation { powerRuntime.observation }
    var snapshot: PowerSnapshot { powerRuntime.snapshot }
    var decision: PowerDecision { powerRuntime.decision }
    var executionError: String? { powerRuntime.executionError }
    var hasManualSession: Bool { powerRuntime.hasManualSession }
    var sessionMode: PowerRuntime.SessionMode? { powerRuntime.sessionMode }
    var remainingSeconds: Int64? { powerRuntime.remainingSeconds }
    var recentHistory: [PowerHistoryEvent] { powerRuntime.recentHistory }
    var closedLidZeroBrightnessPhase: ClosedLidZeroBrightnessPhase {
        powerRuntime.closedLidZeroBrightnessPhase
    }
    var closedLidZeroBrightnessAvailability: ClosedLidBrightnessAvailability {
        powerRuntime.closedLidZeroBrightnessAvailability
    }
    var closedLidZeroBrightnessError: String? { powerRuntime.closedLidZeroBrightnessError }

    func startSession(mode: PowerRuntime.SessionMode, duration: PowerRuntime.SessionDuration) -> Bool {
        powerRuntime.startSession(mode: mode, duration: duration)
    }

    func endSession() {
        powerRuntime.endSession()
    }
}

extension AppRuntime: ChargeLimitControlModel {
    var chargeLimitEnabled: Bool { config.chargeLimitEnabled }
    var chargeLimitPercent: Int32 { config.chargeLimitPercent }
    var chargeLimitActiveDischarge: Bool { config.chargeLimitActiveDischarge }
}
