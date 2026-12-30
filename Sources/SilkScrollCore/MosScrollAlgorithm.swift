import Foundation

/// Tag stored in `.eventSourceUserData` on synthetic events emitted by SilkScroll.
public enum SyntheticEventTag {
    public static let value: Int64 = 0x534C4B53 // "SLKS"
}

public enum ScrollEventClassification {
    /// Returns true for trackpad, Magic Mouse, or other continuous/phase-based scroll events.
    @inline(__always)
    public static func isTrackpadOrContinuous(
        isContinuous: Int64,
        scrollPhase: Double,
        momentumPhase: Double,
        scrollCount: Double
    ) -> Bool {
        scrollPhase != 0.0 || momentumPhase != 0.0 || scrollCount != 0.0 || isContinuous != 0
    }

    /// Exact Mos axis extraction priority: pointDelta -> fixedPtDelta -> lineDelta.
    @inline(__always)
    public static func extractAxisUsableValue(
        pointDelta: Double,
        fixedPtDelta: Double,
        lineDelta: Int64
    ) -> Double {
        if pointDelta != 0.0 { return pointDelta }
        if fixedPtDelta != 0.0 { return fixedPtDelta }
        return Double(lineDelta)
    }
}

/// Exact port of Mos's FrameTiming for refresh-rate-independent decay.
public struct FrameTiming: Sendable {
    public static let referenceRate = 60.0
    public static let referenceInterval = 1.0 / referenceRate
    public static let legacy = FrameTiming(interval: referenceInterval, enabled: false)

    public let scale: Double

    public init(interval: Double, enabled: Bool = true) {
        scale = (enabled && interval.isFinite && interval > 0)
            ? min(max(interval, 1.0 / 480.0), 0.1) * Self.referenceRate
            : 1.0
    }

    @inline(__always)
    public func fraction(_ baseline: Double) -> Double {
        guard scale != 1.0, baseline > 0.0, baseline < 1.0 else { return baseline }
        return -expm1(log1p(-baseline) * scale)
    }
}

/// Exact port of Mos's 2-tap curve peak filter (ScrollFilter).
public struct ScrollFilter: Sendable {
    private var output = (y: 0.0, x: 0.0)
    private var next = (y: 0.0, x: 0.0)
    private var previousFrameScale = 1.0

    public init() {}

    public mutating func fill(
        with nextValue: (y: Double, x: Double),
        timing: FrameTiming = .legacy
    ) -> (y: Double, x: Double) {
        let rescale = timing.scale / previousFrameScale
        previousFrameScale = timing.scale
        let y = next.y * rescale
        let x = next.x * rescale
        let weight = timing.fraction(0.23)
        output = (y, x)
        next = (y + weight * (nextValue.y - y), x + weight * (nextValue.x - x))
        return output
    }

    public mutating func reset() {
        output = (0.0, 0.0)
        next = (0.0, 0.0)
        previousFrameScale = 1.0
    }
}

/// Exact port of Mos's ScrollPointAccumulator for fractional-pixel conservation.
public struct ScrollPointAccumulator: Sendable {
    private var remainder = (y: 0.0, x: 0.0)

    public init() {}

    public mutating func quantize(_ delta: (y: Double, x: Double)) -> (y: Int32, x: Int32) {
        (Self.wholePoints(delta.y, remainder: &remainder.y),
         Self.wholePoints(delta.x, remainder: &remainder.x))
    }

    public mutating func reset() { remainder = (0.0, 0.0) }

    @inline(__always)
    private static func wholePoints(_ delta: Double, remainder: inout Double) -> Int32 {
        let sum = delta + remainder
        guard sum.isFinite else { remainder = 0.0; return 0 }
        let points = sum.rounded(.towardZero)
        remainder = sum - points
        return Int32(min(max(points, Double(Int32.min)), Double(Int32.max)))
    }
}

/// Core state machine implementing Mos's exact smooth-scrolling interpolation pipeline.
public struct MosScrollEngineState: Sendable {
    public struct FrameOutput: Equatable, Sendable {
        public let emitY: Int32
        public let emitX: Int32
        public let flags: UInt64
        public let shouldStop: Bool
    }

    public private(set) var current = (y: 0.0, x: 0.0)
    public private(set) var delta = (y: 0.0, x: 0.0)
    public private(set) var buffer = (y: 0.0, x: 0.0)
    private var filter = ScrollFilter()
    private var accumulator = ScrollPointAccumulator()
    private var shifting = false
    private var durationTransition = SilkScrollSettings.durationTransition(for: 4.35)
    private var deadZone = 1.00
    public private(set) var isActive = false
    private var activeFlags: UInt64 = 0

    public init() {}

    public mutating func enqueueInput(
        y: Double, x: Double,
        step: Double, speed: Double, duration: Double, deadZone: Double,
        amplification: Double, shifting: Bool, flags: UInt64
    ) {
        if ((y != 0.0) != (x != 0.0)) && self.shifting != shifting && isActive {
            delta = (0.0, 0.0)
            current = (0.0, 0.0)
            buffer = (0.0, 0.0)
            filter.reset()
            accumulator.reset()
        }

        self.shifting = shifting
        self.durationTransition = SilkScrollSettings.durationTransition(for: duration)
        self.deadZone = deadZone
        self.activeFlags = flags

        let gain = speed * amplification
        if y != 0.0 {
            let normY = y > 0.0 ? max(abs(y), step) : -max(abs(y), step)
            if normY * delta.y > 0.0 { buffer.y += normY * gain }
            else { buffer.y = normY * gain; current.y = 0.0 }
            delta.y = normY
            isActive = true
        }
        if x != 0.0 {
            let normX = x > 0.0 ? max(abs(x), step) : -max(abs(x), step)
            if normX * delta.x > 0.0 { buffer.x += normX * gain }
            else { buffer.x = normX * gain; current.x = 0.0 }
            delta.x = normX
            isActive = true
        }
    }

    public mutating func stepFrame(interval: Double) -> FrameOutput {
        guard isActive else { return FrameOutput(emitY: 0, emitX: 0, flags: activeFlags, shouldStop: true) }

        let timing = FrameTiming(interval: interval, enabled: true)
        let transition = timing.fraction(durationTransition)
        let frame = (y: (buffer.y - current.y) * transition, x: (buffer.x - current.x) * transition)
        current = (current.y + frame.y, current.x + frame.x)

        let filled = filter.fill(with: frame, timing: timing)
        let shifted = (shifting && filled.x == 0.0) ? (y: 0.0, x: filled.y) : filled

        let residual = max(abs(buffer.y - current.y), abs(buffer.x - current.x))
        let frameDeadZone = deadZone * timing.scale
        let outputMag = max(abs(shifted.y), abs(shifted.x))
        let emitted = outputMag > frameDeadZone ? accumulator.quantize(shifted) : (y: Int32(0), x: Int32(0))

        let outFlags = activeFlags
        if residual <= deadZone && outputMag <= frameDeadZone {
            reset()
            return FrameOutput(emitY: emitted.y, emitX: emitted.x, flags: outFlags, shouldStop: true)
        }
        return FrameOutput(emitY: emitted.y, emitX: emitted.x, flags: outFlags, shouldStop: false)
    }

    public mutating func reset() {
        current = (0.0, 0.0)
        delta = (0.0, 0.0)
        buffer = (0.0, 0.0)
        filter.reset()
        accumulator.reset()
        shifting = false
        isActive = false
        activeFlags = 0
    }
}
