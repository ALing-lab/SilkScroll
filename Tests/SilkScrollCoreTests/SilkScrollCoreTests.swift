import XCTest
@testable import SilkScrollCore

final class SilkScrollCoreTests: XCTestCase {
    func testMosDurationTransitionMatchesFormula() {
        // Mos default: duration = 4.35, upperLimit = 5.2
        // 1 - sqrt(4.35 / 5.2) = 1 - 0.914624... = 0.085375... -> rounded 3 decimals = 0.085
        XCTAssertEqual(SilkScrollSettings.durationTransition(for: 4.35), 0.085, accuracy: 1e-6)
        // Lower bound check
        let fast = SilkScrollSettings.durationTransition(for: 1.0)
        let slow = SilkScrollSettings.durationTransition(for: 5.0)
        XCTAssertGreaterThan(fast, slow)
        XCTAssertGreaterThan(slow, 0.0)
    }

    func testFrameTimingInvarianceAcross60HzAnd120Hz() {
        let baseline = 0.085
        let t60 = FrameTiming(interval: 1.0 / 60.0, enabled: true)
        let t120 = FrameTiming(interval: 1.0 / 120.0, enabled: true)

        XCTAssertEqual(t60.scale, 1.0, accuracy: 1e-9)
        XCTAssertEqual(t120.scale, 0.5, accuracy: 1e-9)

        let f60 = t60.fraction(baseline)
        let f120 = t120.fraction(baseline)

        // Two 120Hz steps leave the exact same remaining fraction as one 60Hz step.
        let remainingAfterOne60Hz = 1.0 - f60
        let remainingAfterTwo120Hz = (1.0 - f120) * (1.0 - f120)
        XCTAssertEqual(remainingAfterTwo120Hz, remainingAfterOne60Hz, accuracy: 1e-12)
    }

    func testScrollFilterRemovesInitialJumpAndRescales() {
        var filter = ScrollFilter()
        let first = filter.fill(with: (y: 10.0, x: 0.0), timing: .legacy)
        XCTAssertEqual(first.y, 0.0, accuracy: 1e-12)

        let second = filter.fill(with: (y: 10.0, x: 0.0), timing: .legacy)
        XCTAssertEqual(second.y, 2.3, accuracy: 1e-9)

        // Changing from 60Hz (scale 1.0) to 120Hz (scale 0.5) rescales displacement proportionally.
        let t120 = FrameTiming(interval: 1.0 / 120.0, enabled: true)
        let beforeRescale = second.y + 0.23 * (10.0 - second.y)
        let third = filter.fill(with: (y: 5.0, x: 0.0), timing: t120)
        XCTAssertEqual(third.y, beforeRescale * 0.5, accuracy: 1e-9)
    }

    func testScrollPointAccumulatorConservesFractions() {
        var acc = ScrollPointAccumulator()
        var totalY: Int32 = 0
        var totalX: Int32 = 0
        for _ in 0..<10 {
            let out = acc.quantize((y: 0.375, x: -0.25))
            totalY += out.y
            totalX += out.x
        }
        // 10 * 0.375 = 3.75 -> 3 whole points; 10 * -0.25 = -2.5 -> -2 whole points
        XCTAssertEqual(totalY, 3)
        XCTAssertEqual(totalX, -2)

        let finalOut = acc.quantize((y: 0.25, x: -0.5))
        XCTAssertEqual(finalOut.y, 1) // 0.75 remainder + 0.25 = 1.0
        XCTAssertEqual(finalOut.x, -1) // -0.5 remainder + -0.5 = -1.0
    }

    func testMosEngineSingleNotchConvergesAndStops() {
        var engine = MosScrollEngineState()
        let defaults = SilkScrollSettings()

        engine.enqueueInput(
            y: 1.0,
            x: 0.0,
            step: defaults.step,
            speed: defaults.speed,
            duration: defaults.duration,
            deadZone: defaults.deadZone,
            amplification: 1.0,
            shifting: false,
            flags: 0
        )
        XCTAssertTrue(engine.isActive)

        var totalY = 0
        var stopped = false
        for _ in 0..<600 {
            let frame = engine.stepFrame(interval: 1.0 / 60.0)
            totalY += Int(frame.emitY)
            XCTAssertEqual(frame.emitX, 0)
            if frame.shouldStop {
                stopped = true
                break
            }
        }

        XCTAssertTrue(stopped, "Engine should converge and stop cleanly")
        XCTAssertFalse(engine.isActive)
        // Expected displacement is ~ step * speed = 33.6 * 2.70 = 90.72 (minus deadZone tail)
        XCTAssertGreaterThan(totalY, 65)
        XCTAssertLessThan(totalY, 95)
    }

    func testMosEngineDirectionReversalResetsMomentum() {
        var engine = MosScrollEngineState()
        let defaults = SilkScrollSettings()

        engine.enqueueInput(
            y: 1.0, x: 0.0,
            step: defaults.step, speed: defaults.speed, duration: defaults.duration,
            deadZone: defaults.deadZone, amplification: 1.0, shifting: false, flags: 0
        )
        _ = engine.stepFrame(interval: 1.0 / 60.0)
        _ = engine.stepFrame(interval: 1.0 / 60.0)
        XCTAssertGreaterThan(engine.current.y, 0.0)

        // Reverse direction
        engine.enqueueInput(
            y: -1.0, x: 0.0,
            step: defaults.step, speed: defaults.speed, duration: defaults.duration,
            deadZone: defaults.deadZone, amplification: 1.0, shifting: false, flags: 0
        )
        XCTAssertEqual(engine.current.y, 0.0)
        XCTAssertLessThan(engine.buffer.y, 0.0)
    }

    func testMosEngineShiftConvertsVerticalToHorizontal() {
        var engine = MosScrollEngineState()
        let defaults = SilkScrollSettings()

        engine.enqueueInput(
            y: 2.0, x: 0.0,
            step: defaults.step, speed: defaults.speed, duration: defaults.duration,
            deadZone: defaults.deadZone, amplification: 1.0, shifting: true, flags: 0
        )

        var totalX = 0
        for _ in 0..<60 {
            let frame = engine.stepFrame(interval: 1.0 / 60.0)
            XCTAssertEqual(frame.emitY, 0)
            totalX += Int(frame.emitX)
        }
        XCTAssertGreaterThan(totalX, 0)
    }

    func testMosEngineOptionBoostScales5x() {
        let defaults = SilkScrollSettings()

        var normal = MosScrollEngineState()
        normal.enqueueInput(
            y: 1.0, x: 0.0,
            step: defaults.step, speed: defaults.speed, duration: defaults.duration,
            deadZone: defaults.deadZone, amplification: 1.0, shifting: false, flags: 0
        )

        var boosted = MosScrollEngineState()
        boosted.enqueueInput(
            y: 1.0, x: 0.0,
            step: defaults.step, speed: defaults.speed, duration: defaults.duration,
            deadZone: defaults.deadZone, amplification: 5.0, shifting: false, flags: 0
        )

        XCTAssertEqual(boosted.buffer.y, normal.buffer.y * 5.0, accuracy: 1e-9)
    }

    func testScrollEventClassification() {
        XCTAssertTrue(ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: 0, scrollPhase: 1.0, momentumPhase: 0.0, scrollCount: 0.0
        ))
        XCTAssertTrue(ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: 0, scrollPhase: 0.0, momentumPhase: 2.0, scrollCount: 0.0
        ))
        XCTAssertTrue(ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: 0, scrollPhase: 0.0, momentumPhase: 0.0, scrollCount: 1.0
        ))
        XCTAssertTrue(ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: 1, scrollPhase: 0.0, momentumPhase: 0.0, scrollCount: 0.0
        ))
        XCTAssertFalse(ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: 0, scrollPhase: 0.0, momentumPhase: 0.0, scrollCount: 0.0
        ))

        // Axis priority: pointDelta > fixedPtDelta > lineDelta
        XCTAssertEqual(ScrollEventClassification.extractAxisUsableValue(pointDelta: 12.5, fixedPtDelta: 3.0, lineDelta: 1), 12.5)
        XCTAssertEqual(ScrollEventClassification.extractAxisUsableValue(pointDelta: 0.0, fixedPtDelta: 3.5, lineDelta: 1), 3.5)
        XCTAssertEqual(ScrollEventClassification.extractAxisUsableValue(pointDelta: 0.0, fixedPtDelta: 0.0, lineDelta: -2), -2.0)
        XCTAssertEqual(ScrollEventClassification.extractAxisUsableValue(pointDelta: 0.0, fixedPtDelta: 0.0, lineDelta: 0), 0.0)
    }

    func testSideButtonMiddleButtonPassesThrough() {
        var recognizer = SideButtonGestureRecognizer()
        let settings = SilkScrollSettings()

        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 2, x: 100, y: 100, settings: settings), .passthrough)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 2, x: 200, y: 100, settings: settings), .passthrough)
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 2, settings: settings), .passthrough)
    }

    func testSideButtonClickActions() {
        var recognizer = SideButtonGestureRecognizer()
        let settings = SilkScrollSettings()

        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 3, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 3, settings: settings), .trigger(.back))

        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 4, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 4, settings: settings), .trigger(.forward))
    }

    func testSideButtonFourDirectionDragGesturesAndInvert() {
        var recognizer = SideButtonGestureRecognizer()
        var settings = SilkScrollSettings()
        settings.dragThreshold = 30.0

        // Drag UP (Quartz: dy < 0)
        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 3, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 3, x: 100, y: 60, settings: settings), .trigger(.missionControl))
        // Subsequent drag and release must be consumed without re-triggering click action
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 3, x: 100, y: 20, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 3, settings: settings), .consume)

        // Drag DOWN (Quartz: dy > 0)
        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 3, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 3, x: 102, y: 140, settings: settings), .trigger(.appExpose))
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 3, settings: settings), .consume)

        // Drag LEFT (dx < 0) -> default spaceRight
        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 4, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 4, x: 60, y: 100, settings: settings), .trigger(.spaceRight))
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 4, settings: settings), .consume)

        // Drag RIGHT (dx > 0) -> default spaceLeft
        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 4, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 4, x: 140, y: 100, settings: settings), .trigger(.spaceLeft))
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 4, settings: settings), .consume)

        // Invert horizontal gesture
        settings.invertHorizontalGesture = true
        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 4, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 4, x: 60, y: 100, settings: settings), .trigger(.spaceLeft))
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 4, settings: settings), .consume)

        XCTAssertEqual(recognizer.handleMouseDown(buttonNumber: 4, x: 100, y: 100, settings: settings), .consume)
        XCTAssertEqual(recognizer.handleMouseDragged(buttonNumber: 4, x: 140, y: 100, settings: settings), .trigger(.spaceRight))
        XCTAssertEqual(recognizer.handleMouseUp(buttonNumber: 4, settings: settings), .consume)
    }

    func testSettingsUserDefaultsRoundTrip() {
        let suiteName = "com.silkscroll.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Missing keys fall back to exact Mos / side-button defaults.
        XCTAssertEqual(SilkScrollSettings.load(from: defaults), SilkScrollSettings())

        var custom = SilkScrollSettings()
        custom.smoothEnabled = false
        custom.reverseDirection = false
        custom.step = 48.5
        custom.speed = 3.25
        custom.duration = 2.80
        custom.deadZone = 0.50
        custom.optionBoostEnabled = false
        custom.shiftHorizontalEnabled = false
        custom.commandSkipEnabled = false
        custom.sideButtonsEnabled = false
        custom.dragGesturesEnabled = false
        custom.dragThreshold = 50.0
        custom.invertHorizontalGesture = true
        custom.button3ClickAction = .showDesktop
        custom.button4ClickAction = .missionControl
        custom.dragUpAction = .back
        custom.dragDownAction = .forward
        custom.dragLeftAction = .spaceLeft
        custom.dragRightAction = .spaceRight
        custom.hideMenuBarIcon = true

        custom.save(to: defaults)
        XCTAssertEqual(SilkScrollSettings.load(from: defaults), custom)
    }
}
