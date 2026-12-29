import XCTest
@testable import Covio

final class ScreenPowerPresentationTests: XCTestCase {
    func testClosedLidHoldUsesTheEffectiveDisplayMode() {
        var config = DisplayConfig()
        config.closedLidPowerPolicy = .adapter
        config.closedLidDisplayMode = .displayOff

        let state = ScreenPowerPresentation.currentState(
            observation: PowerObservation(lidState: .closed),
            decision: PowerDecision(preventLidSleep: true),
            displayConfig: config,
            powerConfig: PowerConfig(),
            helperStatus: .match,
            helperServiceState: .enabled,
            zeroBrightnessAvailable: true
        )

        XCTAssertEqual(state.outcome, .lidHeld(.displayOff))
        XCTAssertEqual(state.lidState, .closed)
        XCTAssertTrue(state.helperReady)
    }

    func testSleepPolicyFallsBackToSleepWhenNoHoldIsActive() {
        var config = DisplayConfig()
        config.keepAwakeWhenLidClosed = false
        config.closedLidPowerPolicy = .sleep

        let state = ScreenPowerPresentation.currentState(
            observation: PowerObservation(lidState: .closed),
            decision: PowerDecision(),
            displayConfig: config,
            powerConfig: PowerConfig(),
            helperStatus: .match,
            helperServiceState: .enabled,
            zeroBrightnessAvailable: true
        )

        XCTAssertEqual(state.outcome, .sleep)
    }

    func testMissingHelperIsReportedBeforeApplyingClosedLidPolicy() {
        var config = DisplayConfig()
        config.closedLidPowerPolicy = .adapter

        let state = ScreenPowerPresentation.currentState(
            observation: PowerObservation(lidState: .closed),
            decision: PowerDecision(),
            displayConfig: config,
            powerConfig: PowerConfig(),
            helperStatus: .missing,
            helperServiceState: .enabled,
            zeroBrightnessAvailable: true
        )

        XCTAssertEqual(state.outcome, .helperUnavailable)
        XCTAssertFalse(state.helperReady)
    }

    func testClosedLidSafetyVetoesAreExposedAsPausedReasons() {
        var config = DisplayConfig()
        config.closedLidPowerPolicy = .adapter

        let state = ScreenPowerPresentation.currentState(
            observation: PowerObservation(lidState: .closed),
            decision: PowerDecision(safetyVetoes: [.batteryFloor, .helperUnavailable]),
            displayConfig: config,
            powerConfig: PowerConfig(),
            helperStatus: .match,
            helperServiceState: .enabled,
            zeroBrightnessAvailable: true
        )

        XCTAssertEqual(state.outcome, .paused([.batteryFloor, .helperUnavailable]))
    }

    func testSystemDisplayModeFallsBackWhenBlackScreenIsUnavailable() {
        var config = DisplayConfig()
        config.closedLidDisplayMode = .system

        XCTAssertEqual(
            ScreenPowerPresentation.effectiveClosedLidDisplayMode(
                config,
                zeroBrightnessAvailable: true
            ),
            .blackScreenPipeline
        )
        XCTAssertEqual(
            ScreenPowerPresentation.effectiveClosedLidDisplayMode(
                config,
                zeroBrightnessAvailable: false
            ),
            .displayOff
        )
    }

    func testOpenLidPowerRulesRespectCurrentSupply() {
        XCTAssertTrue(
            ScreenPowerPresentation.openLidRuleApplies(
                powerState: .acPower,
                keepsAwakeOnAdapter: true,
                keepsAwakeOnBattery: false
            )
        )
        XCTAssertFalse(
            ScreenPowerPresentation.openLidRuleApplies(
                powerState: .discharging,
                keepsAwakeOnAdapter: true,
                keepsAwakeOnBattery: false
            )
        )
        XCTAssertTrue(
            ScreenPowerPresentation.openLidRuleApplies(
                powerState: .discharging,
                keepsAwakeOnAdapter: false,
                keepsAwakeOnBattery: true
            )
        )
    }

    func testPowerOffOverridesAllOtherCurrentState() {
        let state = ScreenPowerPresentation.currentState(
            observation: PowerObservation(lidState: .closed),
            decision: PowerDecision(preventLidSleep: true),
            displayConfig: DisplayConfig(),
            powerConfig: PowerConfig(enabled: false),
            helperStatus: .match,
            helperServiceState: .enabled,
            zeroBrightnessAvailable: true
        )

        XCTAssertEqual(state.outcome, .powerOff)
    }

    func testClosedLidPolicyUsesCurrentPowerSource() {
        XCTAssertTrue(
            ScreenPowerPresentation.closedLidPolicyApplies(.adapter, to: .charging)
        )
        XCTAssertFalse(
            ScreenPowerPresentation.closedLidPolicyApplies(.adapter, to: .discharging)
        )
        XCTAssertTrue(
            ScreenPowerPresentation.closedLidPolicyApplies(.any, to: .discharging)
        )
        XCTAssertFalse(
            ScreenPowerPresentation.closedLidPolicyApplies(.sleep, to: .acPower)
        )
    }
}

#if DEBUG
import AppKit
import SwiftUI

@MainActor
final class MonitorPopoverLayoutTests: XCTestCase {
    func testScreenPowerEntryOpensTheRelevantTask() {
        XCTAssertEqual(MonitorPowerPage.entry(.currentState, batteryAvailable: true), .battery)
        XCTAssertEqual(MonitorPowerPage.entry(.currentState, batteryAvailable: false), .lidOpen)
        for battery in [true, false] {
            XCTAssertEqual(MonitorPowerPage.entry(.lidOpen, batteryAvailable: battery), .lidOpen)
            XCTAssertEqual(MonitorPowerPage.entry(.lidClosed, batteryAvailable: battery), .lidClosed)
        }
    }

    func testScreenPowerTasksFitTheNarrowestSupportedPanel() throws {
        let model = PowerPreviewModel()
        let size = CGSize(width: MonitorPopoverMetrics.width, height: MonitorPopoverMetrics.minimumHeight)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(NSPoint(x: -5_000, y: -5_000))
        defer { window.orderOut(nil) }

        func offset(for target: ScreenPowerControlTarget) throws -> CGFloat {
            let host = NSHostingView(rootView: ScreenPowerControlPanel(
                model: model, onClose: {}, initialTarget: target, panelHeightOverride: size.height
            ))
            window.contentView = host
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            host.layoutSubtreeIfNeeded()
            let scroll = try XCTUnwrap(firstScrollView(in: host))
            XCTAssertLessThanOrEqual(scroll.documentView?.bounds.width ?? 0, scroll.contentSize.width + 1)
            return scroll.documentVisibleRect.minY
        }

        for target in ScreenPowerControlTarget.allCases {
            XCTAssertEqual(try offset(for: target), 0, accuracy: 1)
        }
    }

    private func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = firstScrollView(in: child) { return scroll }
        }
        return nil
    }
}
#endif
