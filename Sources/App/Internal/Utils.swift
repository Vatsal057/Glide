import Cocoa

// ─────────────────────────────────────────────
// MARK: - Haptic engine
// ─────────────────────────────────────────────

enum Haptic {

    /// Rule-aware pattern lookup: per-gesture override wins, else the pattern
    /// assigned to the action's category or scaled by configured click/force pressure.
    static func patternForRule(_ rule: GestureRule) -> HapticPattern {
        if let pattern = rule.hapticPattern {
            return pattern
        }
        if rule.direction == .forceClick {
            return patternForPressure(direction: .forceClick, fingers: rule.fingers)
        }
        switch rule.action {
        case .doNothing:
            return .none
        case .quitApp, .forceQuitApp, .quitFrontmost, .closeWindow, .emptyTrash:
            return Settings.shared.hapticPattern(for: .destructiveAction)
        case .minimizeWindow, .minimizeAllApps, .restoreMinimizedApps,
             .maximizeWindow, .restoreWindow,
             .enterFullscreen, .exitFullscreen, .toggleFullscreen,
             .centerWindow, .moveNextDisplay:
            return Settings.shared.hapticPattern(for: .windowAction)
        case .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight:
            return Settings.shared.hapticPattern(for: .windowSnap)
        default:
            return Settings.shared.hapticPattern(for: .otherAction)
        }
    }

    /// Dynamically scales intensity to match the configured pressure threshold for `fingers`:
    /// higher depth set by the user → stronger haptic pulse. Clicks keep their own
    /// pattern and scale it instead (see `clickIntensity`).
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

    /// A click's haptic intensity: linear in the firmness slider, 0 (stock) at Normal.
    static func clickIntensity(fingers: Int) -> Double {
        Double(Settings.shared.tuning.clickThreshold(fingers: fingers))
    }

    /// Rule-aware entry point: per-gesture override wins, else the pattern
    /// assigned to the action's category. Clicks hit harder with firmness.
    static func forRule(_ rule: GestureRule) {
        let pattern = patternForRule(rule)
        let intensity = rule.direction == .click ? clickIntensity(fingers: rule.fingers) : 0
        HapticEngine.shared.play(pattern, intensity: intensity)
    }

    static func forAction(_ action: GestureAction) {
        switch action {
        case .doNothing:
            return
        case .quitApp, .forceQuitApp, .quitFrontmost, .closeWindow, .emptyTrash:
            HapticEngine.shared.play(event: .destructiveAction)
        case .minimizeWindow, .minimizeAllApps, .restoreMinimizedApps,
             .maximizeWindow, .restoreWindow,
             .enterFullscreen, .exitFullscreen, .toggleFullscreen,
             .centerWindow, .moveNextDisplay:
            HapticEngine.shared.play(event: .windowAction)
        case .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight:
            // A magnetic snap is a different feel from a plain window move —
            // it lands against an edge. Give it its own event so users can
            // assign it a distinct signature (default: knock).
            HapticEngine.shared.play(event: .windowSnap)
        default:
            HapticEngine.shared.play(event: .otherAction)
        }
    }

    static func switcherStep()   { HapticEngine.shared.play(event: .switcherStep) }
    static func switcherOpen()   { HapticEngine.shared.play(event: .switcherOpen) }
    static func switcherCommit() { HapticEngine.shared.play(event: .switcherCommit) }
    static func reciprocal()     { HapticEngine.shared.play(event: .reciprocal) }
    static func forceClick()     { HapticEngine.shared.play(event: .forceClick) }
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
