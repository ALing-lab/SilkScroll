import AppKit
import CoreGraphics
import Dispatch
import os
import SilkScrollCore

final class EventTapController: @unchecked Sendable {
    private struct LockedState: Sendable {
        var settings: SilkScrollSettings
        var scrollState = MosScrollEngineState()
        var gestureRecognizer = SideButtonGestureRecognizer()
        var frameIntervalNs = 16_666_667
        var lastTickTime: UInt64 = 0
        var timerRunning = false
    }

    private let state: OSAllocatedUnfairLock<LockedState>
    private let timerQueue = DispatchQueue(label: "com.silkscroll.frame-timer", qos: .userInteractive)
    private let syntheticSource = CGEventSource(stateID: .hidSystemState)
    private var frameTimer: DispatchSourceTimer?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var screenObserver: NSObjectProtocol?

    init(initialSettings: SilkScrollSettings) {
        self.state = OSAllocatedUnfairLock(initialState: LockedState(settings: initialSettings))
    }

    deinit { stop() }

    func updateSettings(_ settings: SilkScrollSettings) {
        let shouldDisarm = state.withLock { locked -> Bool in
            locked.settings = settings
            if !settings.sideButtonsEnabled { locked.gestureRecognizer.reset() }
            if !settings.smoothEnabled && (locked.timerRunning || locked.scrollState.isActive) {
                locked.scrollState.reset()
                locked.timerRunning = false
                locked.lastTickTime = 0
                return true
            }
            return false
        }
        if shouldDisarm { disarmTimer() }
    }

    @discardableResult
    func start(initialMaxFPS: Int) -> Bool {
        if eventTap != nil { return true }
        updateRefreshRate(maxFPS: initialMaxFPS)

        let mask: CGEventMask =
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
                .handleEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        // Single reusable timer: resumed once, disarmed to .distantFuture when idle (0 wakeups, 0 allocations).
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: timerQueue)
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        frameTimer = timer

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                let maxFPS = NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60
                self?.updateRefreshRate(maxFPS: maxFPS)
            }
        }
        return true
    }

    func stop() {
        state.withLock { locked in
            locked.scrollState.reset()
            locked.gestureRecognizer.reset()
            locked.timerRunning = false
            locked.lastTickTime = 0
        }
        frameTimer?.cancel()
        frameTimer = nil

        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    func updateRefreshRate(maxFPS: Int) {
        let hz = Double(min(max(maxFPS, 60), 120))
        let ns = max(Int((1_000_000_000.0 / hz).rounded()), 1_000_000)
        state.withLock { $0.frameIntervalNs = ns }
    }

    private func armTimer(intervalNs: Int) {
        frameTimer?.schedule(
            deadline: .now() + .milliseconds(1),
            repeating: .nanoseconds(intervalNs),
            leeway: .microseconds(500)
        )
    }

    private func disarmTimer() {
        frameTimer?.schedule(deadline: .distantFuture)
    }

    private func resetAll() {
        state.withLock { locked in
            locked.scrollState.reset()
            locked.gestureRecognizer.reset()
            locked.timerRunning = false
            locked.lastTickTime = 0
        }
        disarmTimer()
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout {
            resetAll()
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .tapDisabledByUserInput {
            resetAll()
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == SyntheticEventTag.value {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .leftMouseDown:
            // Matching Mos: left-clicking immediately stops any active smooth scroll glide.
            let wasRunning = state.withLock { locked -> Bool in
                let running = locked.timerRunning || locked.scrollState.isActive
                locked.scrollState.reset()
                locked.timerRunning = false
                locked.lastTickTime = 0
                return running
            }
            if wasRunning { disarmTimer() }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown, .otherMouseDragged, .otherMouseUp:
            return handleOtherMouse(type: type, event: event)

        case .scrollWheel:
            return handleScrollWheel(event: event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleOtherMouse(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        let loc = event.location
        let result = state.withLock { locked -> SideButtonResult in
            switch type {
            case .otherMouseDown:
                return locked.gestureRecognizer.handleMouseDown(buttonNumber: button, x: loc.x, y: loc.y, settings: locked.settings)
            case .otherMouseDragged:
                return locked.gestureRecognizer.handleMouseDragged(buttonNumber: button, x: loc.x, y: loc.y, settings: locked.settings)
            case .otherMouseUp:
                return locked.gestureRecognizer.handleMouseUp(buttonNumber: button, settings: locked.settings)
            default:
                return .passthrough
            }
        }
        switch result {
        case .passthrough: return Unmanaged.passUnretained(event)
        case .consume: return nil
        case .trigger(let action):
            DispatchQueue.main.async { SystemActionExecutor.execute(action) }
            return nil
        }
    }

    private func handleScrollWheel(event: CGEvent) -> Unmanaged<CGEvent>? {
        if ScrollEventClassification.isTrackpadOrContinuous(
            isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous),
            scrollPhase: event.getDoubleValueField(.scrollWheelEventScrollPhase),
            momentumPhase: event.getDoubleValueField(.scrollWheelEventMomentumPhase),
            scrollCount: event.getDoubleValueField(.scrollWheelEventScrollCount)
        ) {
            return Unmanaged.passUnretained(event)
        }

        let rawY = ScrollEventClassification.extractAxisUsableValue(
            pointDelta: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
            fixedPtDelta: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            lineDelta: event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        )
        let rawX = ScrollEventClassification.extractAxisUsableValue(
            pointDelta: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2),
            fixedPtDelta: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            lineDelta: event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        )
        let flags = event.flags

        // Single lock acquisition per wheel event.
        enum Decision { case passthrough(reverse: Bool), smoothed(armIntervalNs: Int?) }
        let decision = state.withLock { locked -> Decision in
            let s = locked.settings
            if !s.smoothEnabled || (s.commandSkipEnabled && flags.contains(.maskCommand)) {
                return .passthrough(reverse: s.reverseDirection)
            }
            if rawY == 0.0 && rawX == 0.0 {
                return .passthrough(reverse: false)
            }
            let y = s.reverseDirection ? -rawY : rawY
            let x = s.reverseDirection ? -rawX : rawX
            let amp = (s.optionBoostEnabled && flags.contains(.maskAlternate)) ? 5.0 : 1.0
            let shift = s.shiftHorizontalEnabled && flags.contains(.maskShift)
            let outFlags = shift ? flags.subtracting(.maskShift) : flags

            locked.scrollState.enqueueInput(
                y: y, x: x, step: s.step, speed: s.speed, duration: s.duration,
                deadZone: s.deadZone, amplification: amp, shifting: shift, flags: outFlags.rawValue
            )
            if !locked.timerRunning {
                locked.timerRunning = true
                locked.lastTickTime = DispatchTime.now().uptimeNanoseconds
                return .smoothed(armIntervalNs: locked.frameIntervalNs)
            }
            return .smoothed(armIntervalNs: nil)
        }

        switch decision {
        case .passthrough(let reverse):
            if reverse { reverseInPlace(event) }
            return Unmanaged.passUnretained(event)
        case .smoothed(let intervalNs):
            if let ns = intervalNs { armTimer(intervalNs: ns) }
            return nil
        }
    }

    private func reverseInPlace(_ event: CGEvent) {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: -event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))
    }

    private func tick() {
        let now = DispatchTime.now().uptimeNanoseconds
        let output = state.withLock { locked -> MosScrollEngineState.FrameOutput in
            let dt = (locked.lastTickTime > 0 && now > locked.lastTickTime)
                ? Double(now - locked.lastTickTime) / 1_000_000_000.0
                : Double(locked.frameIntervalNs) / 1_000_000_000.0
            locked.lastTickTime = now
            let frame = locked.scrollState.stepFrame(interval: dt)
            if frame.shouldStop {
                locked.timerRunning = false
                locked.lastTickTime = 0
            }
            return frame
        }

        if output.emitY != 0 || output.emitX != 0,
           let cgEvent = CGEvent(
               scrollWheelEvent2Source: syntheticSource, units: .pixel, wheelCount: 2,
               wheel1: output.emitY, wheel2: output.emitX, wheel3: 0
           ) {
            cgEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cgEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: Double(output.emitY))
            cgEvent.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: Double(output.emitX))
            cgEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(output.emitY))
            cgEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(output.emitX))
            cgEvent.setIntegerValueField(.eventSourceUserData, value: SyntheticEventTag.value)
            cgEvent.flags = CGEventFlags(rawValue: output.flags).intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            cgEvent.post(tap: .cgSessionEventTap)
        }

        if output.shouldStop { disarmTimer() }
    }
}
