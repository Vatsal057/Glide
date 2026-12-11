import Foundation

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - EdgeAction
//
// Represents an action that can be assigned to any edge of the trackpad
// (Top, Bottom, Left, or Right).
// ─────────────────────────────────────────────────────────────────────────────

enum EdgeAction: String, Codable, CaseIterable, Identifiable {
    case none              = "none"
    case appSwitcher       = "app_switcher"
    case scroll            = "scroll"
    case volume            = "volume"
    case brightness        = "brightness"
    case keyboardBacklight = "keyboard_backlight"
    case microphone        = "microphone"
    case nightShift        = "night_shift"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none:              return String(localized: "None")
        case .appSwitcher:       return String(localized: "App Switcher Scrub")
        case .scroll:            return String(localized: "Scroll")
        case .volume:            return String(localized: "Volume")
        case .brightness:        return String(localized: "Display Brightness")
        case .keyboardBacklight: return String(localized: "Keyboard Backlight")
        case .microphone:        return String(localized: "Microphone Gain")
        case .nightShift:        return String(localized: "Night Shift Warmth")
        }
    }

    var iconName: String {
        switch self {
        case .none:              return "slash.circle"
        case .appSwitcher:       return "rectangle.2.swap"
        case .scroll:            return "arrow.up.arrow.down"
        case .volume:            return "speaker.wave.3.fill"
        case .brightness:        return "sun.max.fill"
        case .keyboardBacklight: return "keyboard.fill"
        case .microphone:        return "mic.fill"
        case .nightShift:        return "moon.stars.fill"
        }
    }

    var usesNativeOSD: Bool {
        switch self {
        case .volume, .brightness, .keyboardBacklight:
            return true
        default:
            return false
        }
    }

    /// Whether the action consumes raw finger travel rather than discrete notches.
    ///
    /// Continuous actions bypass `TickAccumulator`: its rate ceiling and
    /// two-ticks-per-frame cap exist to keep notched controls from buzzing, and
    /// applying them to scrolling would turn a smooth slide into visible steps.
    var isContinuous: Bool {
        self == .scroll
    }

    /// Whether a haptic tick should fire as the action advances. Notched controls
    /// feel better with one; a continuous action would vibrate every frame.
    var wantsHapticTicks: Bool {
        switch self {
        case .appSwitcher, .scroll, .none:
            return false
        default:
            return true
        }
    }
}

enum TrackpadPhysicalEdge: String, Codable, CaseIterable, Identifiable {
    case top    = "top"
    case bottom = "bottom"
    case left   = "left"
    case right  = "right"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .top:    return String(localized: "Top Edge")
        case .bottom: return String(localized: "Bottom Edge")
        case .left:   return String(localized: "Left Edge")
        case .right:  return String(localized: "Right Edge")
        }
    }

    var isHorizontal: Bool {
        self == .top || self == .bottom
    }
}
