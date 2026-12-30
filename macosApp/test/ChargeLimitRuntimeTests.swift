import XCTest
@testable import Covio

final class ChargeLimitRuntimeTests: XCTestCase {
    private var directory: URL!
    private var stateStore: ChargeLimitRuntimeStateStore!
    private var activeDischargePort: FakeChargeLimitActiveDischarge!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("covio-charge-runtime-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        stateStore = ChargeLimitRuntimeStateStore(
            url: directory.appendingPathComponent("charge-limit/runtime.json")
        )
        activeDischargePort = FakeChargeLimitActiveDischarge()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testConfigureStartsChargingAndPersistsTheUserLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 79))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        let configured = try runtime.evaluateNow().get()
        let settled = try runtime.evaluateNow().get()

        XCTAssertEqual(configured.userLimitPercent, 85)
        XCTAssertEqual(configured.effectiveTargetPercent, 85)
        XCTAssertTrue(configured.chargingLatch)
        XCTAssertEqual(settled.phase, "charging")
        XCTAssertEqual(backend.appliedTargets, [85])
        XCTAssertEqual(try stateStore.load()?.userLimitPercent, 85)
    }

    func testFivePercentSailingCycle() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 79))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }
        _ = runtime.configure(userLimitPercent: 85)
        _ = runtime.evaluateNow()

        reader.reading = reading(current: 85)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "holding")
        XCTAssertFalse(try runtime.status().get().chargingLatch)

        reader.reading = reading(current: 82)
        _ = runtime.evaluateNow()
        XCTAssertEqual(backend.appliedTargets, [85, 82])
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "sailing")

        reader.reading = reading(current: 80)
        _ = runtime.evaluateNow()
        XCTAssertEqual(backend.appliedTargets, [85, 82, 85])
        XCTAssertTrue(try runtime.status().get().chargingLatch)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "charging")
    }

    func testAboveTheLimitHoldsTheCurrentLevel() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 90))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "aboveLimit")
        XCTAssertEqual(status.effectiveTargetPercent, 90)
        XCTAssertEqual(backend.appliedTargets, [90])
    }

    func testSeventyPercentHoldsTheCurrentLevelWithoutDraining() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 75))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 70).get()
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "aboveLimit")
        XCTAssertEqual(status.effectiveTargetPercent, 75)
        XCTAssertEqual(backend.appliedTargets, [75])
    }

    /// 把低档位目标写到 powerd 尚未收敛的旧目标时，先等待目标收敛，再启动 CHIE。
    /// 否则 CHIE 会遮住 pmset 目标并阻止下一次充电步进，目标一直无法登记，形成 45↔47 循环。
    func testStaleLowTargetConvergesBeforeStartingActiveDischarge() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 50
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 46, isCharging: true)
        )
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 10,
            activeDischargeNudgeCooldownSeconds: 0
        )
        defer { _ = runtime.restore() }

        let configured = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()

        XCTAssertEqual(configured.phase, "applying")
        XCTAssertEqual(configured.effectiveTargetPercent, 50)
        XCTAssertFalse(activeDischargePort.engaged)
        XCTAssertEqual(backend.appliedTargets, [45])

        backend.observedTargetOverride = 45
        reader.reading = reading(current: 46, isCharging: true)
        let discharging = try runtime.evaluateNow().get()

        XCTAssertEqual(discharging.phase, "discharging")
        XCTAssertEqual(discharging.effectiveTargetPercent, 45)
        XCTAssertTrue(activeDischargePort.engaged)
        XCTAssertEqual(backend.appliedTargets, [45])

        reader.reading = reading(current: 45)
        let holding = try runtime.evaluateNow().get()
        XCTAssertEqual(holding.phase, "holding")
        XCTAssertFalse(activeDischargePort.engaged)
    }

    /// 已有目标但 pmset 暂时不返回时，也要先确认新目标，不能直接启动 CHIE。
    func testActiveDischargeWaitsWhenExistingTargetIsHidden() throws {
        let backend = FakeChargeLimitBackend()
        backend.state = ChargeLimitPersistentState(
            targetPercent: 50,
            original: ChargeLimitOriginals(
                optimizedChargingEnabled: true,
                featureState: 0,
                limitPercent: 80
            )
        )
        backend.hideObservedTarget = true
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 46, isCharging: true)
        )
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 10,
            activeDischargeNudgeCooldownSeconds: 0
        )
        defer { _ = runtime.restore() }

        let configured = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()
        XCTAssertEqual(configured.phase, "applying")
        XCTAssertFalse(activeDischargePort.engaged)

        backend.hideObservedTarget = false
        backend.observedTargetOverride = 45
        let discharging = try runtime.evaluateNow().get()
        XCTAssertEqual(discharging.phase, "discharging")
        XCTAssertTrue(activeDischargePort.engaged)
    }

    /// CHIE 开启时 pmset 可能隐藏目标；隐藏本身不是目标回退，不应触发中间目标写入。
    func testActiveDischargeDoesNotRepairWhileChieHidesTarget() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 47))
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 0.05,
            activeDischargeNudgeCooldownSeconds: 0
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()
        XCTAssertTrue(activeDischargePort.engaged)

        backend.hideObservedTarget = true
        reader.reading = reading(current: 46, activelyDischarging: true)
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "discharging")
        XCTAssertTrue(activeDischargePort.engaged)
        XCTAssertEqual(backend.appliedTargets, [45])
    }

    func testActiveDischargeTargetsTheUpperLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 75))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "discharging")
        XCTAssertEqual(status.effectiveTargetPercent, 70)
        XCTAssertTrue(status.activeDischargeEnabled)
        XCTAssertTrue(status.activeDischargeSupported)
        XCTAssertEqual(backend.appliedTargets, [70])
        XCTAssertTrue(activeDischargePort.engaged)

        reader.reading = reading(current: 70)
        let holding = try runtime.evaluateNow().get()
        XCTAssertEqual(holding.phase, "holding")
        XCTAssertEqual(holding.effectiveTargetPercent, 70)
        XCTAssertFalse(activeDischargePort.engaged)

        reader.reading = reading(current: 65)
        let charging = try runtime.evaluateNow().get()
        XCTAssertEqual(charging.phase, "charging")
        XCTAssertTrue(charging.chargingLatch)
        XCTAssertEqual(charging.effectiveTargetPercent, 70)

        reader.reading = reading(current: 80, activelyDischarging: true)
        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: false
        ).get()
        XCTAssertFalse(activeDischargePort.engaged)
        let stopping = try runtime.evaluateNow().get()
        XCTAssertEqual(stopping.phase, "stoppingDischarge")

        reader.reading = reading(current: 80)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "aboveLimit")
    }

    func testActiveDischargeWaitsUntilFortyThenChargesThroughFortyFour() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 48))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 45, activeDischargeEnabled: true).get()
        XCTAssertTrue(activeDischargePort.engaged)
        reader.reading = reading(current: 45)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "holding")
        XCTAssertFalse(activeDischargePort.engaged)

        for percent in [44, 43, 42, 41] {
            reader.reading = reading(current: percent)
            _ = try runtime.evaluateNow().get()
            let status = try runtime.evaluateNow().get()
            XCTAssertEqual(status.phase, "sailing")
            XCTAssertEqual(status.effectiveTargetPercent, percent)
            XCTAssertFalse(status.chargingLatch)
            XCTAssertFalse(activeDischargePort.engaged)
        }
        for percent in 40...44 {
            reader.reading = reading(current: percent)
            _ = try runtime.evaluateNow().get()
            let status = try runtime.evaluateNow().get()
            XCTAssertEqual(status.phase, "charging")
            XCTAssertEqual(status.effectiveTargetPercent, 45)
            XCTAssertTrue(status.chargingLatch)
            XCTAssertFalse(activeDischargePort.engaged)
        }
        reader.reading = reading(current: 45)
        let holding = try runtime.evaluateNow().get()
        XCTAssertEqual(holding.phase, "holding")
        XCTAssertFalse(holding.chargingLatch)
        XCTAssertEqual(backend.appliedTargets, [45, 44, 43, 42, 41, 45])
    }

    func testResumeSupersedesUnconfirmedSailingTarget() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 45
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 41))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 45, activeDischargeEnabled: true).get()
        XCTAssertEqual(try stateStore.load()?.pendingTargetPercent, 41)
        reader.reading = reading(current: 40)
        _ = try runtime.evaluateNow().get()
        XCTAssertEqual(backend.appliedTargets, [41, 45])
        XCTAssertNil(try stateStore.load()?.pendingTargetPercent)
        XCTAssertTrue(try runtime.evaluateNow().get().chargingLatch)
    }

    func testActiveDischargeDoesNotRestartOnePercentAboveTheLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 46))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()
        XCTAssertTrue(activeDischargePort.engaged)

        reader.reading = reading(current: 45)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "holding")
        XCTAssertFalse(activeDischargePort.engaged)

        for percent in [46, 45, 46] {
            reader.reading = reading(current: percent)
            XCTAssertEqual(try runtime.evaluateNow().get().phase, "holding")
            XCTAssertFalse(activeDischargePort.engaged)
        }

        reader.reading = reading(current: 47)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "discharging")
        XCTAssertTrue(activeDischargePort.engaged)
    }

    func testEngagedChieKeepsActiveDischargeDespiteAdapterVisibility() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 79))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        XCTAssertTrue(activeDischargePort.engaged)

        reader.reading = reading(
            current: 79,
            adapter: false,
            activelyDischarging: true
        )
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "discharging")
        XCTAssertTrue(activeDischargePort.engaged)
    }

    func testActiveDischargeNudgesWhenPowerdDropsTheTarget() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 70
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 79, activelyDischarging: true)
        )
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 0.05,
            activeDischargeNudgeCooldownSeconds: 1
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        backend.observedTargetOverride = 80

        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [70])

        let settled = expectation(description: "mismatch window elapsed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            settled.fulfill()
        }
        wait(for: [settled], timeout: 1)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [70, 71])

        reader.reading = reading(current: 70, isCharging: true)
        _ = try runtime.evaluateNow().get()
        XCTAssertFalse(activeDischargePort.engaged)

        let completed = expectation(description: "nudge completes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            XCTAssertEqual(backend.appliedTargets, [70, 71, 70])
            completed.fulfill()
        }
        wait(for: [completed], timeout: 1)
    }

    func testActiveDischargeRepairsTargetWhileCharging() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 70
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 79, isCharging: true)
        )
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 0.05,
            activeDischargeNudgeCooldownSeconds: 1
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        backend.observedTargetOverride = 80

        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [70])

        let settled = expectation(description: "mismatch window elapsed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            settled.fulfill()
        }
        wait(for: [settled], timeout: 1)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [70, 71])
    }

    func testAtLimitReleasesChieBeforeTargetRepair() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 70
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 80))
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 0.05,
            activeDischargeNudgeCooldownSeconds: 1
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        XCTAssertTrue(activeDischargePort.engaged)

        backend.observedTargetOverride = 80
        reader.reading = reading(current: 70, isCharging: true)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertFalse(activeDischargePort.engaged)

        let mismatchWindow = expectation(description: "mismatch window elapsed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            mismatchWindow.fulfill()
        }
        wait(for: [mismatchWindow], timeout: 1)
        _ = try runtime.evaluateNow().get()

        let completed = expectation(description: "at-limit nudge completes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            XCTAssertEqual(backend.appliedTargets, [70, 71, 70])
            completed.fulfill()
        }
        wait(for: [completed], timeout: 1)

        backend.observedTargetOverride = 70
        let holding = try runtime.evaluateNow().get()
        XCTAssertEqual(holding.phase, "holding")
        XCTAssertFalse(activeDischargePort.engaged)
    }

    func testStatusReportsTheObservedSystemTarget() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 80
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 75))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        let status = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()

        XCTAssertEqual(status.effectiveTargetPercent, 80)
    }

    func testAtLimitDoesNotReengageChieWhileTargetRemainsStale() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 70
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 80))
        let runtime = makeRuntime(
            backend: backend,
            reader: reader,
            activeDischargeNudgeDelaySeconds: 10,
            activeDischargeNudgeCooldownSeconds: 0
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 70,
            activeDischargeEnabled: true
        ).get()
        activeDischargePort.engaged = false
        backend.observedTargetOverride = 80
        reader.reading = reading(current: 70, isCharging: true)

        XCTAssertEqual(try runtime.evaluateNow().get().phase, "applying")
        XCTAssertFalse(activeDischargePort.engaged)

        backend.observedTargetOverride = 70
        reader.reading = reading(current: 70)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "holding")
        XCTAssertFalse(activeDischargePort.engaged)
    }

    func testActiveDischargeRequiresChieSupport() {
        activeDischargePort.supported = false
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 80))
        )

        XCTAssertEqual(
            runtime.configure(userLimitPercent: 70, activeDischargeEnabled: true),
            .failure(.readbackFailed("CHIE active discharge support"))
        )
        XCTAssertTrue(backend.appliedTargets.isEmpty)
    }

    func testActiveDischargeOverridesCalibrationWhenAboveLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 100, calibrationActive: true)
        )
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "discharging")
        XCTAssertEqual(status.effectiveTargetPercent, 45)
        XCTAssertTrue(activeDischargePort.engaged)
        XCTAssertEqual(backend.appliedTargets, [45])
    }

    func testUnpluggedTakesPrecedenceOverCalibration() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(
            reading: reading(
                current: 100,
                adapter: false,
                calibrationActive: true
            )
        )
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        let status = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()

        XCTAssertEqual(status.phase, "unplugged")
        XCTAssertFalse(activeDischargePort.engaged)
        XCTAssertTrue(backend.appliedTargets.isEmpty)
    }

    func testSystemProtectionReleasesActiveDischarge() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 100))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(
            userLimitPercent: 45,
            activeDischargeEnabled: true
        ).get()
        XCTAssertTrue(activeDischargePort.engaged)

        reader.reading = reading(current: 100, protectionActive: true)
        let status = try runtime.evaluateNow().get()

        XCTAssertEqual(status.phase, "systemProtection")
        XCTAssertFalse(activeDischargePort.engaged)
    }

    func testActiveDischargeWaitsOnApplyAndReconnectAboveResumeThreshold() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 44))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 45, activeDischargeEnabled: true).get()
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "sailing")
        reader.reading = reading(current: 44, adapter: false)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "unplugged")
        reader.reading = reading(current: 44)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "sailing")
        reader.reading = reading(current: 25)
        _ = try runtime.evaluateNow().get()
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "charging")
        reader.reading = reading(current: 43)
        let reapplied = try runtime.configure(userLimitPercent: 45, activeDischargeEnabled: true).get()
        XCTAssertTrue(reapplied.chargingLatch)
        XCTAssertEqual(backend.appliedTargets, [44, 45])
    }

    func testFirstConfigurePersistsAMatchingObservedTarget() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 75
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 75))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 70).get()

        XCTAssertEqual(backend.appliedTargets, [75])
        XCTAssertEqual(backend.state?.targetPercent, 75)
        XCTAssertEqual(try runtime.status().get().effectiveTargetPercent, 75)
    }

    func testPendingTargetWaitsForPowerdWithoutBecomingConflict() throws {
        let backend = FakeChargeLimitBackend()
        backend.observedTargetOverride = 80
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 66))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        let pending = try runtime.configure(userLimitPercent: 70).get()

        XCTAssertEqual(pending.phase, "applying")
        XCTAssertEqual(pending.effectiveTargetPercent, 80)
        XCTAssertEqual(backend.appliedTargets, [66])

        backend.observedTargetOverride = 66
        let settled = try runtime.evaluateNow().get()

        XCTAssertEqual(settled.phase, "sailing")
        XCTAssertEqual(settled.effectiveTargetPercent, 66)
    }

    func testOneHundredPercentReleasesMclOnlyOnce() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 90))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        _ = try runtime.configure(userLimitPercent: 100).get()
        _ = try runtime.evaluateNow().get()

        XCTAssertEqual(backend.appliedTargets, [90, 100])
        XCTAssertNil(try runtime.status().get().effectiveTargetPercent)
        XCTAssertEqual(try runtime.status().get().phase, "charging")
    }

    func testActiveDischargeDoesNotRepairReleasedTargetAtFullLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 99))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 95, activeDischargeEnabled: true).get()
        _ = try runtime.configure(userLimitPercent: 100, activeDischargeEnabled: true).get()
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "charging")
        XCTAssertFalse(activeDischargePort.engaged)
        XCTAssertEqual(backend.appliedTargets, [95, 100])
    }

    func testCalibrationAndProtectionDoNotWrite() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 85, calibrationActive: true)
        )
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        XCTAssertEqual(try runtime.status().get().phase, "calibration")
        XCTAssertTrue(backend.appliedTargets.isEmpty)

        reader.reading = reading(current: 85, protectionActive: true)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "systemProtection")
        XCTAssertTrue(backend.appliedTargets.isEmpty)
    }

    func testCalibrationEndReappliesTheUserLimit() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 80))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        XCTAssertEqual(backend.appliedTargets, [85])

        backend.observedTargetOverride = 100
        reader.reading = reading(current: 80, calibrationActive: true)
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "calibration")
        XCTAssertEqual(backend.appliedTargets, [85])

        reader.reading = reading(current: 80)
        let reapplied = try runtime.evaluateNow().get()

        XCTAssertEqual(reapplied.phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [85, 85])
    }

    func testExternalTargetChangeAfterCalibrationStaysConflict() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 80))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        backend.observedTargetOverride = 100
        reader.reading = reading(current: 80, calibrationActive: true)
        _ = try runtime.evaluateNow().get()

        backend.observedTargetOverride = 95
        reader.reading = reading(current: 80)
        let conflicted = try runtime.evaluateNow().get()

        XCTAssertEqual(conflicted.phase, "conflict")
        XCTAssertEqual(backend.appliedTargets, [85])
    }

    func testUnsupportedDeviceDoesNotWrite() throws {
        let backend = FakeChargeLimitBackend()
        backend.capabilityValue = .unsupported
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 85))
        )
        defer { _ = runtime.restore() }

        XCTAssertEqual(try runtime.configure(userLimitPercent: 85).get().phase, "unsupported")
        XCTAssertTrue(backend.appliedTargets.isEmpty)
    }

    func testFailedFirstConfigurationRollsBackTheRuntimeState() throws {
        let backend = FakeChargeLimitBackend()
        backend.applyFailure = .readbackFailed("target")
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 79))
        )

        XCTAssertEqual(
            runtime.configure(userLimitPercent: 85),
            .failure(.readbackFailed("target"))
        )
        XCTAssertNil(try stateStore.load())
        XCTAssertTrue(backend.restoreCalled)
        XCTAssertEqual(try runtime.status().get().phase, "off")
    }

    func testFailedLimitChangeRestoresTheSystemAndClearsTheIntent() throws {
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 79))
        )
        defer { _ = runtime.restore() }
        _ = try runtime.configure(userLimitPercent: 85).get()

        backend.applyFailure = .readbackFailed("target")
        XCTAssertEqual(
            runtime.configure(userLimitPercent: 90),
            .failure(.readbackFailed("target"))
        )
        XCTAssertNil(try stateStore.load())
        XCTAssertTrue(backend.restoreCalled)
        XCTAssertEqual(try runtime.status().get().phase, "off")
    }

    func testExternalTargetChangeStopsWritesAndReportsConflict() throws {
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 79))
        )
        defer { _ = runtime.restore() }
        _ = try runtime.configure(userLimitPercent: 85).get()

        backend.observedTargetOverride = 95
        let conflicted = try runtime.evaluateNow().get()

        XCTAssertEqual(conflicted.phase, "conflict")
        XCTAssertEqual(backend.appliedTargets, [85])
    }

    func testExplicitConfigureOverridesAnExternalTargetConflict() throws {
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 79))
        )
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        backend.observedTargetOverride = 95
        XCTAssertEqual(try runtime.evaluateNow().get().phase, "conflict")

        let reapplied = try runtime.configure(userLimitPercent: 85).get()

        XCTAssertEqual(reapplied.phase, "applying")
        XCTAssertEqual(backend.appliedTargets, [85, 85])
    }

    func testBypassEvidenceIsExposedWhileHolding() throws {
        let backend = FakeChargeLimitBackend()
        let reader = FakeChargeLimitPowerReader(
            reading: reading(current: 85, bypassEngaged: true)
        )
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        _ = try runtime.configure(userLimitPercent: 85).get()
        let configured = try runtime.evaluateNow().get()

        XCTAssertEqual(configured.phase, "holding")
        XCTAssertTrue(configured.bypassEngaged)
    }

    func testResumeOnStartupReappliesThePolicy() throws {
        try stateStore.save(
            ChargeLimitRuntimeState(
                userLimitPercent: 85,
                chargingLatch: false,
                lastPhase: "unplugged"
            )
        )
        let backend = FakeChargeLimitBackend()
        backend.state = ChargeLimitPersistentState(
            targetPercent: 85,
            original: ChargeLimitOriginals(
                optimizedChargingEnabled: nil,
                featureState: 1,
                limitPercent: 80
            )
        )
        backend.hideObservedTarget = true
        let reader = FakeChargeLimitPowerReader(reading: reading(current: 80))
        let runtime = makeRuntime(backend: backend, reader: reader)
        defer { _ = runtime.restore() }

        XCTAssertNoThrow(try runtime.resumeOnStartup().get())
        XCTAssertEqual(backend.appliedTargets, [85])
        XCTAssertTrue(try runtime.status().get().chargingLatch)
    }

    func testLegacyRuntimeStateWithoutCalibrationTargetStillLoads() throws {
        let url = directory.appendingPathComponent("charge-limit/runtime.json")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"schemaVersion":1,"userLimitPercent":85,"chargingLatch":false,"lastPhase":"charging"}"#.utf8)
            .write(to: url)

        let loaded = try XCTUnwrap(stateStore.load())

        XCTAssertEqual(loaded.userLimitPercent, 85)
        XCTAssertNil(loaded.calibrationTargetPercent)
    }

    func testInvalidLimitsAreRejectedBeforeAnyWrite() {
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 85))
        )

        XCTAssertEqual(runtime.configure(userLimitPercent: 39), .failure(.invalidTarget(39)))
        XCTAssertEqual(runtime.configure(userLimitPercent: 79), .failure(.invalidTarget(79)))
        XCTAssertTrue(backend.appliedTargets.isEmpty)
    }

    func testRestoreStopsThePolicyAndRestoresTheBackend() throws {
        let backend = FakeChargeLimitBackend()
        let runtime = makeRuntime(
            backend: backend,
            reader: FakeChargeLimitPowerReader(reading: reading(current: 79))
        )
        _ = runtime.configure(userLimitPercent: 85)

        XCTAssertNoThrow(try runtime.restore().get())

        XCTAssertTrue(backend.restoreCalled)
        XCTAssertNil(try stateStore.load())
    }

    private func makeRuntime(
        backend: FakeChargeLimitBackend,
        reader: FakeChargeLimitPowerReader,
        activeDischargeNudgeDelaySeconds: TimeInterval = 0.05,
        activeDischargeNudgeCooldownSeconds: TimeInterval = 0
    ) -> ChargeLimitRuntimeController {
        ChargeLimitRuntimeController(
            backend: backend,
            powerReader: reader,
            stateStore: stateStore,
            activeDischargePort: activeDischargePort,
            intervalSeconds: 3_600,
            activeDischargeNudgeDelaySeconds: activeDischargeNudgeDelaySeconds,
            activeDischargeNudgeCooldownSeconds: activeDischargeNudgeCooldownSeconds
        )
    }

    private func reading(
        current: Int?,
        adapter: Bool = true,
        charged: Bool = false,
        calibrationActive: Bool = false,
        protectionActive: Bool = false,
        bypassEngaged: Bool = false,
        activelyDischarging: Bool = false,
        isCharging: Bool = false
    ) -> ChargeLimitPowerReading {
        ChargeLimitPowerReading(
            adapterConnected: adapter,
            batteryPresent: current != nil,
            currentPercent: current,
            isCharged: charged,
            calibrationActive: calibrationActive,
            systemProtectionActive: protectionActive,
            bypassEngaged: bypassEngaged,
            activelyDischarging: activelyDischarging,
            isCharging: isCharging
        )
    }
}

private final class FakeChargeLimitPowerReader: ChargeLimitPowerReadingSource, @unchecked Sendable {
    var reading: ChargeLimitPowerReading?

    init(reading: ChargeLimitPowerReading?) {
        self.reading = reading
    }

    func read() -> ChargeLimitPowerReading? { reading }
}

private final class FakeChargeLimitBackend: ChargeLimitBackend, @unchecked Sendable {
    var state: ChargeLimitPersistentState?
    var appliedTargets: [Int] = []
    var restoreCalled = false
    var capabilityValue: ChargeLimitSupport = .supported
    var applyFailure: ChargeLimitMCLFailure?
    var observedTargetOverride: Int?
    var hideObservedTarget = false

    func capability() -> ChargeLimitSupport { capabilityValue }
    func observedTargetPercent() -> Int? {
        if hideObservedTarget { return nil }
        if let observedTargetOverride { return observedTargetOverride }
        guard let target = state?.targetPercent, target < 100 else { return nil }
        return target
    }

    func loadState() -> Result<ChargeLimitPersistentState?, ChargeLimitMCLFailure> {
        .success(state)
    }

    func apply(targetPercent: Int) -> Result<ChargeLimitPersistentState, ChargeLimitMCLFailure> {
        appliedTargets.append(targetPercent)
        if let applyFailure { return .failure(applyFailure) }
        let updated = ChargeLimitPersistentState(
            targetPercent: targetPercent,
            original: state?.original ?? ChargeLimitOriginals(
                optimizedChargingEnabled: true,
                featureState: 0,
                limitPercent: 80
            )
        )
        state = updated
        return .success(updated)
    }

    func restore() -> Result<Void, ChargeLimitMCLFailure> {
        restoreCalled = true
        state = nil
        return .success(())
    }
}

private final class FakeChargeLimitActiveDischarge: ChargeLimitActiveDischargePort, @unchecked Sendable {
    var supported = true
    var engaged = false
    var engageResult = true
    var releaseResult = true

    func capability() -> Bool { supported }
    func isEngaged() -> Bool? { engaged }
    func engage() -> Bool {
        guard supported, engageResult else { return false }
        engaged = true
        return true
    }
    func release() -> Bool {
        guard releaseResult else { return false }
        engaged = false
        return true
    }
}
