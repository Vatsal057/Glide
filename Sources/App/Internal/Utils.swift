import Cocoa

// ─────────────────────────────────────────────
// MARK: - Haptic engine
// ─────────────────────────────────────────────

enum Haptic {

    /// Rule-aware pattern lookup: per-gesture override wins, else the pattern
    /// assigned to the action's category.
    static func patternForRule(_ rule: GestureRule) -> HapticPattern {
        if let pattern = rule.hapticPattern {
            return pattern
        }
        if rule.direction == .forceClick {
            return Settings.shared.hapticPattern(for: .forceClick)
        }
        switch rule.action {
        case .doNothing:
            return .none
        case .quitApp, .forceQuitApp, .quitFrontmost, .closeWindow, .emptyTrash:
            return Settings.shared.hapticPattern(for: .destructiveAction)
        case .minimizeWindow, .minimizeAllApps, .restoreMinimizedApps,
             .maximizeWindow, .restoreWindow,
             .enterFullscreen, .exitFullscreen, .toggleFullscreen,
             .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight, .centerWindow, .moveNextDisplay:
            return Settings.shared.hapticPattern(for: .windowAction)
        default:
            return Settings.shared.hapticPattern(for: .otherAction)
        }
    }

    /// Rule-aware entry point: per-gesture override wins, else the pattern
    /// assigned to the action's category.
    static func forRule(_ rule: GestureRule) {
        let pattern = patternForRule(rule)
        HapticEngine.shared.play(pattern)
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
             .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight, .centerWindow, .moveNextDisplay:
            HapticEngine.shared.play(event: .windowAction)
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
