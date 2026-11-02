import Cocoa

// ─────────────────────────────────────────────
// MARK: - Haptic engine
// ─────────────────────────────────────────────

enum Haptic {

    /// Tuning-cell key for a gesture kind × finger count, e.g. "swipe_up_3".
    /// Persisted in config.yaml under `gesture_haptics:` / `haptic_levels:`.
    static func cellKey(_ direction: GestureDirection, fingers: Int) -> String {
        let kind: String
        switch direction {
        case .click:          kind = "click"
        case .forceClick:     kind = "force_click"
        case .tapHold:        kind = "tap_hold"
        case .swipeLeftRight: kind = "swipe_left_right"
        case .swipeUpDown:    kind = "swipe_up_down"
        case .swipeLeft:      kind = "swipe_left"
        case .swipeRight:     kind = "swipe_right"
        case .swipeUp:        kind = "swipe_up"
        case .swipeDown:      kind = "swipe_down"
        }
        return "\(kind)_\(fingers)"
    }

    /// Pattern resolution: the gesture's own choice, else its Tuning cell
    /// (kind × fingers), else automatic.
    static func patternForRule(_ rule: GestureRule) -> HapticPattern {
        if let pattern = rule.hapticPattern { return pattern }
        if let pattern = Settings.shared.gestureHapticPattern(cellKey(rule.direction, fingers: rule.fingers)) {
            return pattern
        }
        return automaticPattern(for: rule)
    }

    /// What "Automatic" plays: force clicks scale with depth, everything else
    /// follows what the action does.
    static func automaticPattern(for rule: GestureRule) -> HapticPattern {
        if rule.direction == .forceClick {
            return patternForPressure(direction: .forceClick, fingers: rule.fingers)
        }
        return automaticPattern(for: rule.action)
    }

    static func automaticPattern(for action: GestureAction) -> HapticPattern {
        switch action {
        case .doNothing:
            return .none
        case .quitApp, .forceQuitApp, .quitFrontmost, .closeWindow, .emptyTrash:
            return .falling          // finality falls
        case .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight:
            return .knock            // lands against an edge
        case .minimizeWindow, .minimizeAllApps, .restoreMinimizedApps,
             .maximizeWindow, .restoreWindow,
             .enterFullscreen, .exitFullscreen, .toggleFullscreen,
             .centerWindow, .moveNextDisplay:
            return .tap
        default:
            return .softTick
        }
    }

    /// Intensity resolution, same order as the pattern: gesture, Tuning cell, default.
    static func levelForRule(_ rule: GestureRule) -> Double {
        rule.hapticIntensity ?? Settings.shared.hapticLevel(for: cellKey(rule.direction, fingers: rule.fingers))
    }

    /// Dynamically scales intensity to match the configured pressure threshold for `fingers`:
    /// higher depth set by the user → stronger haptic pattern.
    static func patternForPressure(direction: GestureDirection, fingers: Int) -> HapticPattern {
        switch direction {
        case .forceClick:
            let raw = Settings.shared.tuning.forceThreshold(fingers: fingers)
            let span = ClickPressure.forceRange.upperBound - ClickPressure.forceRange.lowerBound
            let norm = (raw - ClickPressure.forceRange.lowerBound) / span
            if norm <= 0.33 { return .tap }
            if norm <= 0.67 { return .knock }
            return .heavyImpact

        default:
            return .tap
        }
    }

    /// Rule-aware entry point (see `patternForRule` / `levelForRule`). Clicks, force
    /// clicks and swipes fire at a threshold (pressure / travel), so they play only the
    /// pattern's hit — the build-up belongs to the approach (`GestureEngine.updatePressureHaptic`,
    /// `updateSwipeBuildUp`). Holds and continuous swipes play whole.
    static func forRule(_ rule: GestureRule) {
        let pattern = patternForRule(rule), level = levelForRule(rule)
        if rule.direction != .tapHold && !rule.continuous {
            HapticEngine.shared.playHit(pattern, level: level)
        } else {
            HapticEngine.shared.play(pattern, level: level)
        }
    }

    /// Continuous-gesture steps: no rule context, so the automatic pattern at default intensity.
    static func forAction(_ action: GestureAction) {
        HapticEngine.shared.play(automaticPattern(for: action))
    }

    static func switcherStep()   { HapticEngine.shared.play(event: .switcherStep) }
    static func switcherOpen()   { HapticEngine.shared.play(event: .switcherOpen) }
    static func switcherCommit() { HapticEngine.shared.play(event: .switcherCommit) }
    static func reciprocal()     { HapticEngine.shared.play(event: .reciprocal) }
}
import Foundation

// ─────────────────────────────────────────────
// MARK: - AppLogger
// ─────────────────────────────────────────────

enum AppLogger {
    static func debug(_ message: @autoclosure () -> String) {
        guard Settings.shared.debugLoggingEnabled else { return }
        print(message())
    }
}
