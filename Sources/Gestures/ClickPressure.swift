import Foundation

/// Pure pressure-threshold logic for multi-finger clicks and force clicks.
///
/// macOS exposes no API to move the trackpad's physical click point, so Glide
/// works on the pressure event stream instead. A single scalar "level" is
/// derived from `NSEvent.stage` / `NSEvent.pressure`:
///
///     stage 1 → 0.0 … 1.0   (light touch up to the click)
///     stage 2 → 1.0 … 2.0   (deep press)
///
/// so the stock force-click point (the start of stage 2) is level 1.0.
enum ClickPressure {
    /// Finger counts that have their own thresholds, in storage order.
    static let fingerCounts = [3, 4, 5]

    /// Normal click: 0 = native (fires on the physical click). Raising it makes
    /// the click wait until you press at least this hard.
    static let clickRange: ClosedRange<Float> = 0.0...1.0
    static let clickDefault: Float = 0.0
    /// Force click: 1.0 = native (start of the deep press).
    static let forceRange: ClosedRange<Float> = 0.4...1.9
    static let forceDefault: Float = 1.0

    /// A pressure event older than this means the stream isn't flowing for this
    /// press, so a gated click must not wait for it.
    static let streamFreshness: TimeInterval = 0.25
    /// How far below the force threshold the level must fall before a second
    /// force click can arm.
    static let rearmHysteresis: Float = 0.1

    static func level(stage: Int, pressure: Float) -> Float {
        let p = min(max(pressure, 0), 1)
        // Stage 1 is capped just under 1.0 so the stock force threshold (1.0)
        // is reached only by an actual stage-2 deep press.
        return stage >= 2 ? 1 + p : (stage == 1 ? min(p, 0.999) : 0)
    }

    static func index(fingers: Int) -> Int {
        min(max(fingers, 3), 5) - 3
    }

    /// True when the click should wait for more pressure.
    static func shouldDeferClick(level: Float, threshold: Float, secondsSincePressureEvent: TimeInterval) -> Bool {
        guard threshold > 0 else { return false }
        guard secondsSincePressureEvent <= streamFreshness else { return false }
        return level < threshold
    }

    static func clickReached(level: Float, threshold: Float) -> Bool { level >= threshold }

    static func forceReached(level: Float, threshold: Float) -> Bool { level >= threshold }

    static func forceRearmed(level: Float, threshold: Float) -> Bool { level < threshold - rearmHysteresis }
}
