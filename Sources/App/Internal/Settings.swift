import Cocoa

// ─────────────────────────────────────────────
// MARK: - Enums
// ─────────────────────────────────────────────

enum GestureDirection: String, Codable, CaseIterable {
    case click           = "Click"
    case forceClick      = "Force Click"
    case tapHold         = "Tap & Hold"
    case swipeLeftRight  = "Left / Right"
    case swipeUpDown     = "Up / Down"
    case swipeLeft       = "Swipe Left"
    case swipeRight      = "Swipe Right"
    case swipeUp         = "Swipe Up"
    case swipeDown       = "Swipe Down"

    /// True for tap-style gestures (normal click, force click, tap & hold) that
    /// have no axis, speed, reciprocal or continuous behaviour.
    var isClickLike: Bool { self == .click || self == .forceClick || self == .tapHold }

    /// Directions with a movement axis — the only ones with speed tiers.
    var hasSpeed: Bool { !isClickLike }

    /// Localized display name; `rawValue` stays the persisted identity.
    var displayName: String { L(rawValue) }
}

enum GestureSpeed: String, Codable, CaseIterable {
    case any    = "Any Speed"
    case slow   = "Slow"
    case normal = "Normal"
    case fast   = "Fast"

    static var allCases: [GestureSpeed] { [.slow, .normal, .fast] }

    var displayName: String { L(rawValue) }
}

enum WindowTargetingMode: String, Codable, CaseIterable {
    case focusedThenCursor = "Focused Window First"
    case cursorThenFocused = "Window Under Cursor First"

    var displayName: String { L(rawValue) }
}

/// Restricts a gesture rule to the frontmost window's layout state.
/// Modifier keys held when the gesture begins (same finger count placed on the trackpad).
enum ModifierFilter: String, Codable, CaseIterable {
    case any           = "Any"
    case shiftHeld     = "⇧ Shift Held"
    case shiftNotHeld  = "⇧ Shift Not Held"
    case controlHeld   = "⌃ Control Held"
    case controlNotHeld = "⌃ Control Not Held"
    case optionHeld    = "⌥ Option Held"
    case optionNotHeld = "⌥ Option Not Held"
    case commandHeld   = "⌘ Command Held"
    case commandNotHeld = "⌘ Command Not Held"
    case noModifiers   = "No Modifier Keys"

    var displayName: String { L(rawValue) }

    init?(yamlValue: String?) {
        guard let yamlValue else { return nil }
        let key = yamlValue.lowercased().replacingOccurrences(of: " ", with: "_")
        switch key {
        case "any", "none":                    self = .any
        case "shift", "shift_held":            self = .shiftHeld
        case "shift_not_held", "no_shift":     self = .shiftNotHeld
        case "control", "control_held":        self = .controlHeld
        case "control_not_held", "no_control": self = .controlNotHeld
        case "option", "option_held", "alt":    self = .optionHeld
        case "option_not_held", "no_option":   self = .optionNotHeld
        case "command", "command_held":        self = .commandHeld
        case "command_not_held", "no_command": self = .commandNotHeld
        case "no_modifiers":                   self = .noModifiers
        default:                               return nil
        }
    }

    var yamlValue: String? {
        switch self {
        case .any:            return nil
        case .shiftHeld:      return "shift_held"
        case .shiftNotHeld:   return "shift_not_held"
        case .controlHeld:    return "control_held"
        case .controlNotHeld: return "control_not_held"
        case .optionHeld:     return "option_held"
        case .optionNotHeld:  return "option_not_held"
        case .commandHeld:    return "command_held"
        case .commandNotHeld: return "command_not_held"
        case .noModifiers:    return "no_modifiers"
        }
    }

    /// True when the rule only fires if a specific modifier is held (not .any / .noModifiers / *NotHeld).
    var requiresModifierHeld: Bool {
        switch self {
        case .shiftHeld, .controlHeld, .optionHeld, .commandHeld: return true
        default: return false
        }
    }
}

/// Snapshot of modifier keys at gesture start.
struct CapturedModifiers: Equatable {
    let shift: Bool
    let control: Bool
    let option: Bool
    let command: Bool

    init(_ flags: NSEvent.ModifierFlags) {
        let f = flags.intersection(.deviceIndependentFlagsMask)
        shift   = f.contains(.shift)
        control = f.contains(.control)
        option  = f.contains(.option)
        command = f.contains(.command)
    }

    func matches(_ filter: ModifierFilter) -> Bool {
        switch filter {
        case .any:            return true
        case .shiftHeld:      return shift
        case .shiftNotHeld:   return !shift
        case .controlHeld:    return control
        case .controlNotHeld: return !control
        case .optionHeld:     return option
        case .optionNotHeld:  return !option
        case .commandHeld:    return command
        case .commandNotHeld: return !command
        case .noModifiers:    return !shift && !control && !option && !command
        }
    }
}

enum WindowStateFilter: String, Codable, CaseIterable {
    case any            = "Any"
    case fullscreen     = "Fullscreen"
    case notFullscreen  = "Not Fullscreen"
    case maximized      = "Maximized"
    case notMaximized   = "Not Maximized"

    var displayName: String { L(rawValue) }

    /// Legacy `app_filter` values in config.yaml.
    init?(legacyAppFilter value: String) {
        switch value.uppercased() {
        case "FULLSCREEN":     self = .fullscreen
        case "NOT_FULLSCREEN": self = .notFullscreen
        case "MAXIMIZED":      self = .maximized
        case "NOT_MAXIMIZED":  self = .notMaximized
        default:                return nil
        }
    }

    init?(yamlValue: String?) {
        guard let yamlValue else { return nil }
        if let legacy = WindowStateFilter(legacyAppFilter: yamlValue) {
            self = legacy
            return
        }
        switch yamlValue.lowercased().replacingOccurrences(of: "_", with: "") {
        case "fullscreen":     self = .fullscreen
        case "notfullscreen":  self = .notFullscreen
        case "maximized":      self = .maximized
        case "notmaximized":   self = .notMaximized
        default:                return nil
        }
    }

    var yamlValue: String? {
        switch self {
        case .any:            return nil
        case .fullscreen:     return "fullscreen"
        case .notFullscreen:  return "not_fullscreen"
        case .maximized:      return "maximized"
        case .notMaximized:   return "not_maximized"
        }
    }
}

enum GestureAction: String, Codable, CaseIterable {
    case quitApp          = "Quit App Under Cursor"
    case forceQuitApp     = "Force Quit App Under Cursor"
    case quitFrontmost    = "Quit Frontmost App"
    case hideApp          = "Hide App Under Cursor"
    case hideOthers       = "Hide Other Apps"
    case openApp          = "Open App…"
    case appSwitcherNext  = "Next App (App Switcher)"
    case appSwitcherPrev  = "Previous App (App Switcher)"
    case switchAppNext    = "Activate Next App"
    case switchAppPrev    = "Activate Previous App"
    case minimizeWindow   = "Minimize Window"
    case minimizeAllApps  = "Minimize All Apps"
    case restoreMinimizedApps = "Restore Minimized Apps"
    case maximizeWindow   = "Maximize Window"
    case restoreWindow    = "Restore/Un-maximize Window"
    case closeWindow      = "Close Window"
    case enterFullscreen  = "Enter Fullscreen"
    case exitFullscreen   = "Exit Fullscreen"
    case toggleFullscreen = "Toggle Fullscreen"
    case cycleWindows     = "Cycle Windows (⌘`)"
    case snapLeft         = "Snap: Left Half"
    case snapRight        = "Snap: Right Half"
    case snapTopLeft      = "Snap: Top-Left"
    case snapTopRight     = "Snap: Top-Right"
    case snapBottomLeft   = "Snap: Bottom-Left"
    case snapBottomRight  = "Snap: Bottom-Right"
    case centerWindow     = "Center Window"
    case moveNextDisplay  = "Move to Next Display"
    case missionControl   = "Mission Control"
    case appExpose        = "App Exposé"
    case showDesktop      = "Show Desktop"
    case launchpad        = "Launchpad"
    case spotlight        = "Spotlight"
    case notifCenter      = "Notification Center"
    case lockScreen       = "Lock Screen"
    case sleep            = "Sleep"
    case screenshotArea            = "Screenshot (Area)"
    case screenshotFull            = "Screenshot (Full)"
    case screenshotAreaClipboard   = "Screenshot (Area → Clipboard)"
    case screenshotFullClipboard   = "Screenshot (Full → Clipboard)"
    case screenshotToolbar         = "Screenshot Toolbar"
    case customMenuItem            = "Menu Item…"
    case customShortcut            = "Keyboard Shortcut…"
    case advancedKeyboard          = "Advanced Keyboard…"
    case runShortcut               = "Run Shortcut…"
    case runShellCommand           = "Shell Command…"
    case runAppleScript            = "AppleScript…"
    case playPause                 = "Play / Pause"
    case nextTrack                 = "Next Track"
    case previousTrack             = "Previous Track"
    case volumeUp                  = "Volume Up"
    case volumeDown                = "Volume Down"
    case muteToggle                = "Mute / Unmute"
    case brightnessUp              = "Brightness Up"
    case brightnessDown            = "Brightness Down"
    case emptyTrash                = "Empty Trash"
    case openFinder                = "Open Finder"
    case openDownloads             = "Open Downloads"
    case doNothing        = "Do Nothing"

    /// Localized display name; `rawValue` stays the persisted identity.
    var displayName: String { L(rawValue) }

    /// Grouped for the preferences action picker.
    static let catalog: [(category: String, actions: [GestureAction])] = [
        ("Apps", [.quitApp, .forceQuitApp, .quitFrontmost, .hideApp, .hideOthers, .openApp,
                  .switchAppNext, .switchAppPrev]),
        ("Windows", [.minimizeWindow, .minimizeAllApps, .restoreMinimizedApps, .maximizeWindow,
                     .restoreWindow, .closeWindow, .enterFullscreen, .exitFullscreen, .toggleFullscreen,
                     .cycleWindows, .snapLeft, .snapRight, .snapTopLeft, .snapTopRight,
                     .snapBottomLeft, .snapBottomRight, .centerWindow, .moveNextDisplay]),
        ("Screenshots", [.screenshotArea, .screenshotFull, .screenshotAreaClipboard,
                         .screenshotFullClipboard, .screenshotToolbar]),
        ("Media", [.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown,
                   .muteToggle, .brightnessUp, .brightnessDown]),
        ("Custom", [.customMenuItem, .customShortcut, .advancedKeyboard,
                    .runShortcut, .runShellCommand, .runAppleScript]),
        ("System", [.missionControl, .appExpose, .showDesktop, .launchpad, .spotlight, .notifCenter,
                    .lockScreen, .sleep, .emptyTrash, .openFinder, .openDownloads]),
        ("Other", [.doNothing]),
    ]

    var inverseAction: GestureAction? {
        switch self {
        case .missionControl:    return .missionControl
        case .appExpose:         return .appExpose
        case .showDesktop:       return .showDesktop
        case .launchpad:         return .launchpad
        case .toggleFullscreen:  return .toggleFullscreen
        case .notifCenter:       return .notifCenter
        case .enterFullscreen:       return .exitFullscreen
        case .exitFullscreen:        return .enterFullscreen
        case .maximizeWindow:        return .restoreWindow
        case .restoreWindow:         return .maximizeWindow
        case .minimizeWindow:        return .restoreWindow
        case .minimizeAllApps:       return .restoreMinimizedApps
        case .restoreMinimizedApps:  return .minimizeAllApps
        case .snapLeft, .snapRight,
             .snapTopLeft, .snapTopRight,
             .snapBottomLeft, .snapBottomRight,
             .centerWindow:      return .restoreWindow
        case .switchAppNext:     return .switchAppPrev
        case .switchAppPrev:     return .switchAppNext
        case .volumeUp:          return .volumeDown
        case .volumeDown:        return .volumeUp
        case .brightnessUp:      return .brightnessDown
        case .brightnessDown:    return .brightnessUp
        case .nextTrack:         return .previousTrack
        case .previousTrack:     return .nextTrack
        default:                 return nil
        }
    }

    var supportsReciprocal: Bool { inverseAction != nil }
}

// ─────────────────────────────────────────────
// MARK: - GestureRule
// ─────────────────────────────────────────────

/// Identifies rules that compete for the same gesture slot (latest in the list wins).
struct GestureMatchSignature: Hashable {
    let fingers: Int
    let direction: GestureDirection
    let zone: TrackpadZone
    let speed: GestureSpeed
    let appFilter: String?
    let windowStateFilter: WindowStateFilter
    let modifierFilter: ModifierFilter
}

struct GestureRule: Codable, Identifiable, Equatable {
    var id        = UUID()
    /// Optional user-given label ("Zoom out in Photos"). Empty/nil → auto label.
    var name:      String?
    var fingers:   Int              = 3
    var direction: GestureDirection = .click
    /// Trackpad corner a force-click must land in. Only meaningful when
    /// `direction == .forceClick`; `.any` for every other gesture.
    var zone:      TrackpadZone     = .any
    var speed:     GestureSpeed     = .normal
    var action:    GestureAction    = .doNothing
    var appPath:   String?
    /// Bundle ID (e.g. `com.apple.Safari`) — not window-state keywords.
    var appFilter: String?
    var windowStateFilter: WindowStateFilter = .any
    var modifierFilter: ModifierFilter = .any
    var reciprocalEnabled: Bool     = true
    var reciprocalAction: GestureAction?
    /// Runs a begin/update/end lifecycle while fingers remain down and keep moving.
    var continuous: Bool            = false
    var continuousNegativeAction: GestureAction = .doNothing
    var continuousPositiveAction: GestureAction = .doNothing
    var continuousEndAction:      GestureAction = .doNothing
    var advancedKeyboard:          [KeyboardInputStep] = []
    var continuousNegativeShortcut: KeyboardShortcut?
    var continuousPositiveShortcut: KeyboardShortcut?
    var continuousEndShortcut:      KeyboardShortcut?
    var continuousBeginKeyboard:    [KeyboardInputStep] = []
    var continuousNegativeKeyboard: [KeyboardInputStep] = []
    var continuousPositiveKeyboard: [KeyboardInputStep] = []
    var continuousEndKeyboard:      [KeyboardInputStep] = []
    /// Menu path for `.customMenuItem`, e.g. `["File", "New Tab"]`.
    var menuItemPath: [String]?
    /// Key combo for `.customShortcut`.
    var customShortcut: KeyboardShortcut?
    /// Shortcuts.app shortcut name for `.runShortcut`.
    var shortcutName: String?
    /// Script text for `.runShellCommand` / `.runAppleScript`.
    var script: String?
    /// Per-gesture haptic override. nil → the Tuning cell for this gesture
    /// kind × finger count, else automatic (see `Haptic.patternForRule`).
    var hapticPattern: HapticPattern?
    /// Per-gesture intensity override, 0…1. nil → the Tuning cell's level.
    var hapticIntensity: Double?
    /// Allows turning individual gestures on/off without deleting or altering them.
    var isEnabled: Bool             = true
    /// New rules start as drafts until configured in the editor.
    var isDraft: Bool               = false
    /// Marks this rule as triggered by a global keyboard shortcut instead of a
    /// trackpad gesture. When true, the gesture fields (fingers/direction/speed)
    /// are ignored and `triggerShortcut` fires the action from anywhere.
    var isKeyboardBinding: Bool     = false
    /// Global hotkey that fires this rule's action (only when `isKeyboardBinding`).
    var triggerShortcut: KeyboardShortcut?

    var menuItemLabel: String? {
        guard action == .customMenuItem, let menuItemPath, !menuItemPath.isEmpty else { return nil }
        return menuItemPath.joined(separator: " › ")
    }

    /// Custom name if set, otherwise a label derived from the action.
    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        if action == .customShortcut, let s = customShortcut, s.isValid {
            return String(format: String(localized: "Shortcut: %@"), s.displayString)
        }
        if action == .advancedKeyboard, !advancedKeyboard.isEmpty {
            return String(localized: "Advanced Keyboard")
        }
        return menuItemLabel ?? action.displayName
    }

    /// True when the trigger combo can be registered as a global hotkey.
    var triggerIsRegisterable: Bool {
        guard let sc = triggerShortcut else { return false }
        return HotkeyTrigger.isRegisterable(keyCode: Int(sc.keyCode), command: sc.command,
                                            shift: sc.shift, control: sc.control, option: sc.option)
    }

    var isActive: Bool {
        if !isEnabled || isDraft { return false }
        if isKeyboardBinding && !triggerIsRegisterable { return false }
        if continuous {
            return Self.actionIsConfigured(action, shortcut: customShortcut, keyboard: advancedKeyboard)
                || Self.actionIsConfigured(continuousNegativeAction, shortcut: continuousNegativeShortcut, keyboard: continuousNegativeKeyboard)
                || Self.actionIsConfigured(continuousPositiveAction, shortcut: continuousPositiveShortcut, keyboard: continuousPositiveKeyboard)
                || Self.actionIsConfigured(continuousEndAction, shortcut: continuousEndShortcut, keyboard: continuousEndKeyboard)
        }
        if action == .doNothing { return false }
        if action == .customMenuItem {
            return menuItemPath != nil && (menuItemPath?.count ?? 0) >= 2
        }
        if action == .customShortcut {
            return customShortcut?.isValid == true
        }
        if action == .advancedKeyboard {
            return !advancedKeyboard.isEmpty
        }
        if action == .openApp { return appPath != nil && !(appPath?.isEmpty ?? true) }
        if action == .runShortcut {
            return !(shortcutName ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
        if action == .runShellCommand || action == .runAppleScript {
            return !(script ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    var supportsContinuousGestures: Bool {
        direction == .swipeLeftRight || direction == .swipeUpDown
    }

    private static func actionIsConfigured(_ action: GestureAction, shortcut: KeyboardShortcut?, keyboard: [KeyboardInputStep]) -> Bool {
        switch action {
        case .doNothing:
            return false
        case .customShortcut:
            return shortcut?.isValid == true
        case .advancedKeyboard:
            return !keyboard.isEmpty
        default:
            return true
        }
    }

    var matchSignature: GestureMatchSignature {
        GestureMatchSignature(
            fingers: fingers,
            direction: direction,
            zone: direction == .forceClick ? zone : .any,
            speed: (speed == .any || !direction.hasSpeed) ? .normal : speed,
            appFilter: appFilter,
            windowStateFilter: windowStateFilter,
            modifierFilter: modifierFilter
        )
    }

    static func newDraft() -> GestureRule {
        var rule = GestureRule(fingers: 3, direction: .click, speed: .normal, action: .doNothing)
        rule.isDraft = true
        return rule
    }

    static func newKeyboardDraft() -> GestureRule {
        var rule = GestureRule(fingers: 3, direction: .click, speed: .normal, action: .doNothing)
        rule.isKeyboardBinding = true
        rule.isDraft = true
        return rule
    }

    init(name: String? = nil,
         fingers: Int, direction: GestureDirection, speed: GestureSpeed = .normal,
         action: GestureAction, appPath: String? = nil, appFilter: String? = nil,
         windowStateFilter: WindowStateFilter = .any,
         modifierFilter: ModifierFilter = .any,
         reciprocalEnabled: Bool = true, reciprocalAction: GestureAction? = nil,
         continuous: Bool = false,
         continuousNegativeAction: GestureAction = .doNothing,
         continuousPositiveAction: GestureAction = .doNothing,
         continuousEndAction: GestureAction = .doNothing,
         advancedKeyboard: [KeyboardInputStep] = [],
         continuousNegativeShortcut: KeyboardShortcut? = nil,
         continuousPositiveShortcut: KeyboardShortcut? = nil,
         continuousEndShortcut: KeyboardShortcut? = nil,
         continuousBeginKeyboard: [KeyboardInputStep] = [],
         continuousNegativeKeyboard: [KeyboardInputStep] = [],
         continuousPositiveKeyboard: [KeyboardInputStep] = [],
         continuousEndKeyboard: [KeyboardInputStep] = [],
         menuItemPath: [String]? = nil, customShortcut: KeyboardShortcut? = nil,
         shortcutName: String? = nil, script: String? = nil,
         isEnabled: Bool = true,
         isDraft: Bool = false,
         isKeyboardBinding: Bool = false, triggerShortcut: KeyboardShortcut? = nil) {
        self.name                = name
        self.fingers             = fingers
        self.direction           = direction
        self.speed               = speed
        self.action              = action
        self.appPath             = appPath
        self.appFilter           = appFilter
        self.windowStateFilter   = windowStateFilter
        self.modifierFilter      = modifierFilter
        self.reciprocalEnabled   = reciprocalEnabled
        self.reciprocalAction    = reciprocalAction
        self.continuous          = continuous
        self.continuousNegativeAction = continuousNegativeAction
        self.continuousPositiveAction = continuousPositiveAction
        self.continuousEndAction      = continuousEndAction
        self.advancedKeyboard = advancedKeyboard
        self.continuousNegativeShortcut = continuousNegativeShortcut
        self.continuousPositiveShortcut = continuousPositiveShortcut
        self.continuousEndShortcut = continuousEndShortcut
        self.continuousBeginKeyboard = continuousBeginKeyboard
        self.continuousNegativeKeyboard = continuousNegativeKeyboard
        self.continuousPositiveKeyboard = continuousPositiveKeyboard
        self.continuousEndKeyboard = continuousEndKeyboard
        self.menuItemPath        = menuItemPath
        self.customShortcut      = customShortcut
        self.shortcutName        = shortcutName
        self.script              = script
        self.isEnabled           = isEnabled
        self.isDraft             = isDraft
        self.isKeyboardBinding   = isKeyboardBinding
        self.triggerShortcut     = triggerShortcut
    }

    // Robust decoding — tolerates unknown future enum cases
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id        = (try? c.decodeIfPresent(UUID.self,          forKey: .id))        ?? UUID()
        name      = try? c.decodeIfPresent(String.self,         forKey: .name)
        fingers   = (try? c.decode(Int.self,                    forKey: .fingers))   ?? 3
        direction = (try? c.decode(GestureDirection.self,       forKey: .direction)) ?? .click
        speed     = (try? c.decodeIfPresent(GestureSpeed.self,  forKey: .speed))     ?? .normal
        action    = (try? c.decode(GestureAction.self,          forKey: .action))    ?? .doNothing
        appPath   = try? c.decodeIfPresent(String.self,         forKey: .appPath)
        appFilter = try? c.decodeIfPresent(String.self,         forKey: .appFilter)
        windowStateFilter = (try? c.decodeIfPresent(WindowStateFilter.self, forKey: .windowStateFilter)) ?? .any
        modifierFilter    = (try? c.decodeIfPresent(ModifierFilter.self,    forKey: .modifierFilter))    ?? .any
        reciprocalEnabled = (try? c.decodeIfPresent(Bool.self,  forKey: .reciprocalEnabled)) ?? true
        reciprocalAction  = try? c.decodeIfPresent(GestureAction.self, forKey: .reciprocalAction)
        continuous        = (try? c.decodeIfPresent(Bool.self, forKey: .continuous)) ?? false
        continuousNegativeAction = (try? c.decodeIfPresent(GestureAction.self, forKey: .continuousNegativeAction)) ?? .doNothing
        continuousPositiveAction = (try? c.decodeIfPresent(GestureAction.self, forKey: .continuousPositiveAction)) ?? .doNothing
        continuousEndAction      = (try? c.decodeIfPresent(GestureAction.self, forKey: .continuousEndAction)) ?? .doNothing
        advancedKeyboard         = (try? c.decodeIfPresent([KeyboardInputStep].self, forKey: .advancedKeyboard)) ?? []
        continuousNegativeShortcut = try? c.decodeIfPresent(KeyboardShortcut.self, forKey: .continuousNegativeShortcut)
        continuousPositiveShortcut = try? c.decodeIfPresent(KeyboardShortcut.self, forKey: .continuousPositiveShortcut)
        continuousEndShortcut      = try? c.decodeIfPresent(KeyboardShortcut.self, forKey: .continuousEndShortcut)
        continuousBeginKeyboard    = (try? c.decodeIfPresent([KeyboardInputStep].self, forKey: .continuousBeginKeyboard)) ?? []
        continuousNegativeKeyboard = (try? c.decodeIfPresent([KeyboardInputStep].self, forKey: .continuousNegativeKeyboard)) ?? []
        continuousPositiveKeyboard = (try? c.decodeIfPresent([KeyboardInputStep].self, forKey: .continuousPositiveKeyboard)) ?? []
        continuousEndKeyboard      = (try? c.decodeIfPresent([KeyboardInputStep].self, forKey: .continuousEndKeyboard)) ?? []
        menuItemPath      = try? c.decodeIfPresent([String].self, forKey: .menuItemPath)
        customShortcut    = try? c.decodeIfPresent(KeyboardShortcut.self, forKey: .customShortcut)
        shortcutName      = try? c.decodeIfPresent(String.self, forKey: .shortcutName)
        script            = try? c.decodeIfPresent(String.self, forKey: .script)
        isEnabled         = (try? c.decodeIfPresent(Bool.self,  forKey: .isEnabled)) ?? true
        isDraft           = (try? c.decodeIfPresent(Bool.self,  forKey: .isDraft)) ?? false
        isKeyboardBinding = (try? c.decodeIfPresent(Bool.self,  forKey: .isKeyboardBinding)) ?? false
        triggerShortcut   = try? c.decodeIfPresent(KeyboardShortcut.self, forKey: .triggerShortcut)
        self = Self.migratingLegacyAppFilter(self)
    }

    /// Moves window-state keywords out of `appFilter` (legacy config.yaml).
    static func migratingLegacyAppFilter(_ rule: GestureRule) -> GestureRule {
        var r = rule
        guard let filter = r.appFilter else { return r }
        if let state = WindowStateFilter(legacyAppFilter: filter) {
            if r.windowStateFilter == .any { r.windowStateFilter = state }
            r.appFilter = nil
        }
        return r
    }
}

// ─────────────────────────────────────────────
// MARK: - EdgeMargin / GestureTuning
// ─────────────────────────────────────────────

struct EdgeMargin: Codable, Equatable {
    var left:   Float = 0.05
    var right:  Float = 0.05
    var top:    Float = 0.05
    var bottom: Float = 0.05

    static let range: ClosedRange<Float> = 0.0...0.20
}

enum AppSwitcherStyle: String, Codable, CaseIterable, Identifiable {
    case newer = "newer"
    case legacy = "legacy"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .newer:
            return String(localized: "Newer (App Switcher UI)")
        case .legacy:
            return String(localized: "Legacy (Keyboard Shortcuts)")
        }
    }
}

/// Hold-to-browse app switcher with Glide overlay and native fallback. Separate from the gesture rule list.
struct AppSwitcherSettings: Codable, Equatable {
    var enabled: Bool = true
    var style: AppSwitcherStyle = .newer
    /// Always 3 — horizontal swipes with three fingers are reserved for the switcher.
    var fingers: Int = 3
    /// Skip Finder in the switcher when it has no open windows.
    var skipWindowlessFinder: Bool = true
    /// Unminimize windows of the selected app when you release the gesture.
    var restoreMinimizedOnCommit: Bool = true
    /// Animate the custom overlay's selection changes. Off by default: a SwiftUI
    /// spring re-renders the whole panel every display frame it runs, and because
    /// selection steps arrive faster than a spring settles they overlap into a
    /// continuous re-render for the length of a swipe — roughly doubling the CPU
    /// the switcher costs. Only the newer overlay style animates; legacy is native.
    var animationsEnabled: Bool = false

    init(
        enabled: Bool = true,
        style: AppSwitcherStyle = .newer,
        fingers: Int = 3,
        skipWindowlessFinder: Bool = true,
        restoreMinimizedOnCommit: Bool = true,
        animationsEnabled: Bool = false
    ) {
        self.enabled = enabled
        self.style = style
        self.fingers = fingers
        self.skipWindowlessFinder = skipWindowlessFinder
        self.restoreMinimizedOnCommit = restoreMinimizedOnCommit
        self.animationsEnabled = animationsEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        style = try c.decodeIfPresent(AppSwitcherStyle.self, forKey: .style) ?? .newer
        fingers = try c.decodeIfPresent(Int.self, forKey: .fingers) ?? 3
        skipWindowlessFinder = try c.decodeIfPresent(Bool.self, forKey: .skipWindowlessFinder) ?? true
        restoreMinimizedOnCommit = try c.decodeIfPresent(Bool.self, forKey: .restoreMinimizedOnCommit) ?? true
        animationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .animationsEnabled) ?? false
    }

    static func normalized(_ s: AppSwitcherSettings) -> AppSwitcherSettings {
        var n = s
        n.fingers = 3
        return n
    }
}

/// Turns one corner of the trackpad into a pointing stick. Rest a finger in the
/// zone, hold briefly to engage, then push: the offset from where the finger
/// landed becomes cursor *velocity*, so the whole screen is reachable from a
/// patch of trackpad the size of a fingertip. Separate from the gesture rule
/// list — it reads a single contact, which no rule ever does.
/// What a TrackPoint corner drives.
enum TrackPointMode: String, Codable, CaseIterable {
    case pointer
    case scroll
}

enum TrackPointActivationMode: String, Codable, CaseIterable {
    case twoFingerHold = "two_finger_hold"
    case cornerZone    = "corner"
    case anywhere      = "anywhere"
    case doubleTapHold = "double_tap_hold"

    var displayName: String {
        switch self {
        case .twoFingerHold: return String(localized: "Two-Finger Hold")
        case .cornerZone:    return String(localized: "Corner Hold")
        case .anywhere:      return String(localized: "One-Finger Hold")
        case .doubleTapHold: return String(localized: "Double-Tap & Hold")
        }
    }
}

struct TrackPointSettings: Codable, Equatable {
    /// On by default. It is the one thing here a trackpad cannot already do, so
    /// leaving it switched off means most people never find out it exists —
    /// and `doubleTapHold` is deliberate enough that nobody triggers it by
    /// accident while they are still unaware of it.
    var enabled: Bool = true
    /// How TrackPoint is initiated: 2-finger hold anywhere, 1-finger corner hold,
    /// 1-finger hold anywhere, or 1-finger double-tap-then-hold anywhere.
    ///
    /// Double-tap-and-hold is the default because it is the only mode that can't
    /// be entered by resting a finger on the pad: every hold-only mode has to
    /// choose between engaging too eagerly and feeling sluggish.
    var activationMode: TrackPointActivationMode = .doubleTapHold
    /// Which corner anchors the pointer stick (when activationMode is .cornerZone).
    var zone: TrackpadZone = .bottomRight
    /// Resting a second finger anywhere on the pad turns the engaged stick into a
    /// scroller — the same role the middle button plays on a real TrackPoint.
    /// A held finger rather than a toggle, so the mode can't be left on by
    /// accident, and it costs no extra corner.
    var scrollEnabled: Bool = true
    /// Scroll speed in points/second at full push.
    var scrollSpeed: Float = 1200
    /// Reverses both scroll axes, matching what the system's natural-scrolling
    /// switch does.
    var invertScroll: Bool = false
    /// Zone depth along each axis (normalized). 0.20 → outer 20% of both axes.
    var zoneSize: Float = 0.198
    /// Motionless time before the stick engages or arms. Keeps normal cursor
    /// drags or scrolls from being hijacked.
    var activationDelay: TimeInterval = 0.59
    /// Push distance the finger travels before it must have committed — exceed
    /// it during `activationDelay` and the touch is left to macOS.
    var activationMovement: Float = 0.012
    /// Longest gap between the first tap lifting and the second tap landing for
    /// the pair to count as a double tap (`.doubleTapHold` only).
    var doubleTapWindow: TimeInterval = 0.35
    /// Push distance ignored around the anchor, so a resting finger doesn't drift.
    var deadZone: Float = 0.006
    /// Push distance that reaches `maxSpeed`. Smaller feels twitchier.
    var pushRange: Float = 0.042
    /// Cursor speed in points/second at full push.
    var maxSpeed: Float = 3350
    /// Response curve exponent. 1 is linear; higher trades top-end reach for
    /// fine control near the anchor, which is what a pointing stick wants.
    ///
    /// Paired with a short `pushRange` and a high `maxSpeed`: a small push stays
    /// slow enough to land on a pixel, and the whole screen is still one lean
    /// away. A gentler curve at this top speed overshoots everything.
    var acceleration: Float = 1.39
    /// Time constant, in seconds, for easing the push toward what the finger is
    /// actually doing.
    ///
    /// A stick works at deflections of a few millimetres, where finger tremor is a
    /// large fraction of the signal. It shows up as speed jitter and, more
    /// noticeably, as direction wander: a small absolute wobble swings the angle a
    /// long way when the push is short.
    ///
    /// Measured against simulated 0.3mm tremor on a 0.020 push, the default cuts
    /// direction wander from about 2.1° to 0.9° and speed jitter by a bit over half,
    /// for roughly 28 ms to reach 63% of speed from rest. Returns diminish sharply
    /// past ~25 ms while the lag keeps growing, which is why the default sits here
    /// rather than higher. The speed a held push *settles* at is unchanged, so this
    /// does not affect the other Feel settings. 0 restores the unfiltered behaviour
    /// exactly.
    var smoothing: Float = 0.022

    /// Tap the Taptic Engine when the stick engages and releases.
    var hapticFeedback: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled            = try c.decodeIfPresent(Bool.self,         forKey: .enabled)            ?? true
        activationMode     = (try? c.decodeIfPresent(TrackPointActivationMode.self, forKey: .activationMode))
                             .flatMap { $0 }                                                       ?? .doubleTapHold
        zone               = (try? c.decodeIfPresent(TrackpadZone.self, forKey: .zone))
                             .flatMap { $0 }                                                       ?? .bottomRight
        scrollEnabled      = try c.decodeIfPresent(Bool.self,         forKey: .scrollEnabled)      ?? true
        scrollSpeed        = try c.decodeIfPresent(Float.self,        forKey: .scrollSpeed)        ?? 1200
        invertScroll       = try c.decodeIfPresent(Bool.self,         forKey: .invertScroll)       ?? false
        zoneSize           = try c.decodeIfPresent(Float.self,        forKey: .zoneSize)           ?? 0.198
        activationDelay    = try c.decodeIfPresent(TimeInterval.self, forKey: .activationDelay)    ?? 0.59
        activationMovement = try c.decodeIfPresent(Float.self,        forKey: .activationMovement) ?? 0.012
        doubleTapWindow    = try c.decodeIfPresent(TimeInterval.self, forKey: .doubleTapWindow)    ?? 0.35
        deadZone           = try c.decodeIfPresent(Float.self,        forKey: .deadZone)           ?? 0.005
        pushRange          = try c.decodeIfPresent(Float.self,        forKey: .pushRange)          ?? 0.055
        maxSpeed           = try c.decodeIfPresent(Float.self,        forKey: .maxSpeed)           ?? 1500
        acceleration       = try c.decodeIfPresent(Float.self,        forKey: .acceleration)       ?? 2.2
        smoothing          = try c.decodeIfPresent(Float.self,        forKey: .smoothing)          ?? 0.022
        hapticFeedback     = try c.decodeIfPresent(Bool.self,         forKey: .hapticFeedback)     ?? true
    }

    static let zoneSizeRange:        ClosedRange<Float>        = 0.08...0.35
    static let activationDelayRange: ClosedRange<TimeInterval> = 0.0...1.0
    static let doubleTapWindowRange: ClosedRange<TimeInterval> = 0.15...0.80
    static let deadZoneRange:        ClosedRange<Float>        = 0.0...0.02
    static let pushRangeRange:       ClosedRange<Float>        = 0.02...0.15
    static let maxSpeedRange:        ClosedRange<Float>        = 200...4000
    static let scrollSpeedRange:     ClosedRange<Float>        = 200...4000
    static let accelerationRange:    ClosedRange<Float>        = 1.0...4.0
    static let smoothingRange:       ClosedRange<Float>        = 0.0...0.12

    static func normalized(_ s: TrackPointSettings) -> TrackPointSettings {
        var n = s
        if n.activationMode == .cornerZone && !TrackpadZone.cornerCases.contains(n.zone) {
            n.zone = .bottomRight
        }
        n.scrollSpeed        = n.scrollSpeed.clamped(to: scrollSpeedRange)
        n.zoneSize           = n.zoneSize.clamped(to: zoneSizeRange)
        n.activationDelay    = n.activationDelay.clamped(to: activationDelayRange)
        n.activationMovement = n.activationMovement.clamped(to: 0.004...0.05)
        n.doubleTapWindow    = n.doubleTapWindow.clamped(to: doubleTapWindowRange)
        n.deadZone           = n.deadZone.clamped(to: deadZoneRange)
        n.pushRange          = n.pushRange.clamped(to: pushRangeRange)
        n.maxSpeed           = n.maxSpeed.clamped(to: maxSpeedRange)
        n.acceleration       = n.acceleration.clamped(to: accelerationRange)
        n.smoothing          = n.smoothing.clamped(to: smoothingRange)
        // The dead zone has to stay meaningfully inside the push range or every
        // push is either ignored or instantly at full speed.
        n.deadZone           = min(n.deadZone, n.pushRange * 0.6)
        return n
    }
}

struct EdgeControlsSettings: Codable, Equatable {
    var enabled: Bool = true
    var topEdge: EdgeAction = .none
    var bottomEdge: EdgeAction = .none
    var leftEdge: EdgeAction = .brightness
    var rightEdge: EdgeAction = .volume

    var splitTop: Bool = false
    var splitBottom: Bool = false
    var splitLeft: Bool = false
    var splitRight: Bool = false

    var topEdgeSecondary: EdgeAction = .none
    var bottomEdgeSecondary: EdgeAction = .none
    var leftEdgeSecondary: EdgeAction = .none
    var rightEdgeSecondary: EdgeAction = .none

    var marginMm: Double = 18.0

    /// How far a finger must travel along an edge before the gesture commits.
    ///
    /// The main defence against accidental triggers. Larger means edge controls
    /// demand a more deliberate slide and leave ordinary cursor movement near the
    /// rim alone; smaller makes them quicker to engage.
    var activationTravelMm: Double = 4.0

    /// Points of scroll produced per millimetre of finger travel along an edge.
    /// An edge is only ~98 mm long on the short axis, so the gain has to be well
    /// above 1:1 for a single slide to cover a useful amount of a document.
    var scrollSpeed: Double = 26.0

    /// Reverses the scroll axis. Off means natural scrolling — content follows the
    /// finger — matching the system default; on gives the scrollbar convention.
    var invertScroll: Bool = false

    /// Whether an edge scroll keeps gliding after the finger lifts.
    var scrollMomentum: Bool = true

    static let marginMmRange: ClosedRange<Double> = 4.0...35.0
    static let scrollSpeedRange: ClosedRange<Double> = 5.0...80.0
    static let activationTravelMmRange: ClosedRange<Double> = 2.0...15.0

    static func normalized(_ s: EdgeControlsSettings) -> EdgeControlsSettings {
        var n = s
        n.marginMm           = n.marginMm.clamped(to: marginMmRange)
        n.scrollSpeed        = n.scrollSpeed.clamped(to: scrollSpeedRange)
        n.activationTravelMm = n.activationTravelMm.clamped(to: activationTravelMmRange)
        return n
    }

    func isSplit(_ edge: TrackpadPhysicalEdge) -> Bool {
        switch edge {
        case .top: return splitTop
        case .bottom: return splitBottom
        case .left: return splitLeft
        case .right: return splitRight
        }
    }

    func primaryAction(for edge: TrackpadPhysicalEdge) -> EdgeAction {
        switch edge {
        case .top: return topEdge
        case .bottom: return bottomEdge
        case .left: return leftEdge
        case .right: return rightEdge
        }
    }

    func secondaryAction(for edge: TrackpadPhysicalEdge) -> EdgeAction {
        switch edge {
        case .top: return topEdgeSecondary
        case .bottom: return bottomEdgeSecondary
        case .left: return leftEdgeSecondary
        case .right: return rightEdgeSecondary
        }
    }

    /// Whether any edge or half is currently assigned to scrolling — drives whether the
    /// scroll-specific tuning is worth showing.
    var usesScroll: Bool {
        topEdge == .scroll || bottomEdge == .scroll || leftEdge == .scroll || rightEdge == .scroll ||
        (splitTop && topEdgeSecondary == .scroll) ||
        (splitBottom && bottomEdgeSecondary == .scroll) ||
        (splitLeft && leftEdgeSecondary == .scroll) ||
        (splitRight && rightEdgeSecondary == .scroll)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Which speed classifier decides slow/normal/fast.
enum SpeedLogic: String, Codable, CaseIterable {
    /// Average speed (distance ÷ time) at trigger distance. Deterministic, two thresholds.
    case simple
    /// Multi-signal: peak/median velocity, acceleration, hold windows. Original feel.
    case classic
}

struct GestureTuning: Codable, Equatable {
    var initialThreshold:           Float        = 0.014
    /// Small and short on purpose: the switcher is *browsed*, and a step that
    /// lags behind the finger makes a three-app hop feel like guesswork.
    var appSwitcherStepThreshold:   Float        = 0.002
    var appSwitcherDebounce:        TimeInterval = 0.05
    var continuousStepThreshold:    Float        = 0.025
    var continuousDebounce:         TimeInterval = 0.08
    var fastVelocityThreshold:      Float        = 0.009
    var slowVelocityThreshold:      Float        = 0.005
    var speedLogic:                 SpeedLogic   = .simple
    var candidateFrames:            Int          = 3
    var pinchSpreadThreshold:       Float        = 0.015
    var pinchFrameSpreadThreshold:  Float        = 0.008
    var swipeCoherenceThreshold:    Float        = 0.30
    var swipeAngleTolerance:        Float        = 45
    /// Motionless contact time (seconds) before a Tap & Hold gesture fires.
    var tapHoldDuration:            TimeInterval = 0.5
    /// Each corner's reach (normalized) for zoned force-clicks. 0.35 → outer 35%
    /// on each axis counts as that corner; the middle stays position-blind.
    var forceClickMargin:           EdgeMargin   = EdgeMargin(left: 0.35, right: 0.35, top: 0.35, bottom: 0.35)
    var edgeMarginEnabled:          Bool         = true
    /// Palm rejection shaped like a laptop rather than like a square. On a
    /// MacBook the only contact that isn't a finger is the base of the thumb
    /// resting along the near edge, so the budget goes almost entirely to the
    /// bottom; trimming the other three edges just shrinks the usable pad and
    /// makes swipes that start near the rim die for no reason.
    var edgeMargin:                 EdgeMargin   = EdgeMargin(left: 0, right: 0, top: 0, bottom: 0.19)
    /// Pressure needed for a 3/4/5-finger click (see `ClickPressure`). 0 = native.
    var clickPressure: [Float] = [ClickPressure.clickDefault, ClickPressure.clickDefault, ClickPressure.clickDefault]
    /// Pressure needed for a 3/4/5-finger force click. 1.0 = native.
    var forcePressure: [Float] = [ClickPressure.forceDefault, ClickPressure.forceDefault, ClickPressure.forceDefault]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        initialThreshold          = try c.decodeIfPresent(Float.self,        forKey: .initialThreshold)          ?? 0.014
        appSwitcherStepThreshold  = try c.decodeIfPresent(Float.self,        forKey: .appSwitcherStepThreshold)  ?? 0.002
        appSwitcherDebounce       = try c.decodeIfPresent(TimeInterval.self, forKey: .appSwitcherDebounce)       ?? 0.05
        continuousStepThreshold   = try c.decodeIfPresent(Float.self,        forKey: .continuousStepThreshold)   ?? 0.025
        continuousDebounce        = try c.decodeIfPresent(TimeInterval.self, forKey: .continuousDebounce)        ?? 0.08
        fastVelocityThreshold     = try c.decodeIfPresent(Float.self,        forKey: .fastVelocityThreshold)     ?? 0.009
        slowVelocityThreshold     = try c.decodeIfPresent(Float.self,        forKey: .slowVelocityThreshold)     ?? 0.005
        speedLogic                = (try? c.decodeIfPresent(SpeedLogic.self, forKey: .speedLogic))
                                    .flatMap { $0 }                                                              ?? .simple
        candidateFrames           = try c.decodeIfPresent(Int.self,          forKey: .candidateFrames)           ?? 3
        pinchSpreadThreshold      = try c.decodeIfPresent(Float.self,        forKey: .pinchSpreadThreshold)      ?? 0.015
        pinchFrameSpreadThreshold = try c.decodeIfPresent(Float.self,        forKey: .pinchFrameSpreadThreshold) ?? 0.008
        swipeCoherenceThreshold   = try c.decodeIfPresent(Float.self,        forKey: .swipeCoherenceThreshold)   ?? 0.30
        swipeAngleTolerance       = try c.decodeIfPresent(Float.self,        forKey: .swipeAngleTolerance)       ?? 45
        tapHoldDuration           = try c.decodeIfPresent(TimeInterval.self, forKey: .tapHoldDuration)           ?? 0.5
        struct AnyKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        if let fm = try? c.decodeIfPresent(EdgeMargin.self, forKey: .forceClickMargin) {
            forceClickMargin = fm
        } else if let fallbackContainer = try? decoder.container(keyedBy: AnyKey.self),
                  let legacyMargin = try? fallbackContainer.decodeIfPresent(Float.self, forKey: AnyKey(stringValue: "forceClickCornerMargin")!) {
            forceClickMargin = EdgeMargin(left: legacyMargin, right: legacyMargin, top: legacyMargin, bottom: legacyMargin)
        } else {
            forceClickMargin = EdgeMargin(left: 0.35, right: 0.35, top: 0.35, bottom: 0.35)
        }
        edgeMarginEnabled         = try c.decodeIfPresent(Bool.self,         forKey: .edgeMarginEnabled)         ?? true
        edgeMargin                = try c.decodeIfPresent(EdgeMargin.self,   forKey: .edgeMargin)
                                    ?? EdgeMargin(left: 0, right: 0, top: 0, bottom: 0.19)
        clickPressure             = (try? c.decodeIfPresent([Float].self, forKey: .clickPressure)).flatMap { $0 }
                                    ?? [ClickPressure.clickDefault, ClickPressure.clickDefault, ClickPressure.clickDefault]
        forcePressure             = (try? c.decodeIfPresent([Float].self, forKey: .forcePressure)).flatMap { $0 }
                                    ?? [ClickPressure.forceDefault, ClickPressure.forceDefault, ClickPressure.forceDefault]
    }

    /// Threshold for `fingers` (clamped to 3…5), tolerant of a short stored array.
    func clickThreshold(fingers: Int) -> Float {
        let i = ClickPressure.index(fingers: fingers)
        return clickPressure.indices.contains(i) ? clickPressure[i] : ClickPressure.clickDefault
    }

    func forceThreshold(fingers: Int) -> Float {
        let i = ClickPressure.index(fingers: fingers)
        return forcePressure.indices.contains(i) ? forcePressure[i] : ClickPressure.forceDefault
    }
}

// ─────────────────────────────────────────────
// MARK: - Settings
// ─────────────────────────────────────────────
//
// Pure in-memory store. All persistence is handled by GlideConfigStore (YAML).
// Public setters trigger an immediate YAML save. Use apply(_:) during config
// load to batch-set all values without triggering per-field saves.

final class Settings {
    static let shared = Settings()

    private init() {
        _rules = Self.normalizeRules(Self.defaultRules, appSwitcher: _appSwitcher)
    }

    // MARK: Backing stores

    private var _rules:           [GestureRule]
    private var _appSwitcher:     AppSwitcherSettings = AppSwitcherSettings()
    private var _trackPoint:      TrackPointSettings  = TrackPointSettings()
    private var _edgeControls:    EdgeControlsSettings = EdgeControlsSettings()
    /// Guards `_tuning` — the only setting read off the main thread (the MT
    /// callback reads edge margins every frame).
    private let tuningLock = NSLock()
    private var _tuning:          GestureTuning       = GestureTuning()
    private var _windowTargeting: WindowTargetingMode = .focusedThenCursor
    private var _hapticFeedback:  Bool                = true
    private var _hapticAssignments: [HapticEvent: HapticPattern] = HapticEvent.defaultAssignments
    /// Haptic intensities, 0…1, keyed by HapticEvent rawValue or `Haptic.cellKey`.
    private var _hapticLevels: [String: Double] = [:]
    /// Tuning-cell patterns keyed by `Haptic.cellKey`; missing = Automatic.
    private var _gestureHaptics: [String: HapticPattern] = [:]
    /// Guards `_surfaceFeel` — the multitouch thread reads it through
    /// TouchTracker's snapshot cache (same pattern as `_tuning`).
    private let surfaceFeelLock = NSLock()
    private var _surfaceFeel: SurfaceFeelSettings = SurfaceFeelSettings()
    private var _debugLogging:    Bool                = false
    private var _launchAtLogin:   Bool                = false
    private var _autoDisableNativeGestures: Bool      = false

    // MARK: Public interface

    var rules: [GestureRule] {
        get { _rules }
        set {
            _rules = Self.normalizeRules(newValue, appSwitcher: _appSwitcher)
            updateHardwareClickSuppression()
            GlideConfigStore.shared.scheduleSave()
        }
    }

    func updateHardwareClickSuppression() {
        let mask = _rules.reduce(UInt64(0)) { mask, rule in
            guard rule.isActive, !rule.isKeyboardBinding,
                  (3...32).contains(rule.fingers),
                  rule.direction == .click || rule.direction == .forceClick else { return mask }
            return mask | (UInt64(1) << rule.fingers)
        }
        GLDTSetHardwareClickFingerMask(mask)
    }

    var appSwitcher: AppSwitcherSettings {
        get { _appSwitcher }
        set { _appSwitcher = AppSwitcherSettings.normalized(newValue); GlideConfigStore.shared.scheduleSave() }
    }

    var trackPoint: TrackPointSettings {
        get { _trackPoint }
        set { _trackPoint = TrackPointSettings.normalized(newValue); GlideConfigStore.shared.scheduleSave() }
    }

    var edgeControls: EdgeControlsSettings {
        get { _edgeControls }
        set { _edgeControls = EdgeControlsSettings.normalized(newValue); GlideConfigStore.shared.scheduleSave() }
    }

    var tuning: GestureTuning {
        get { tuningLock.lock(); defer { tuningLock.unlock() }; return _tuning }
        set {
            let normalized = Self.normalizedTuning(newValue)
            tuningLock.lock(); _tuning = normalized; tuningLock.unlock()
            GlideConfigStore.shared.scheduleSave()
        }
    }

    var windowTargetingMode: WindowTargetingMode {
        get { _windowTargeting }
        set { _windowTargeting = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    var hapticFeedbackEnabled: Bool {
        get { _hapticFeedback }
        set {
            _hapticFeedback = newValue
            GlideConfigStore.shared.scheduleSave()
            SurfaceFeelEngine.settingsDidChange()
        }
    }

    var hapticAssignments: [HapticEvent: HapticPattern] {
        get { _hapticAssignments }
        set { _hapticAssignments = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    var hapticLevels: [String: Double] {
        get { _hapticLevels }
        set { _hapticLevels = newValue.mapValues { min(max($0, 0), 1) }; GlideConfigStore.shared.scheduleSave() }
    }

    var gestureHaptics: [String: HapticPattern] {
        get { _gestureHaptics }
        set { _gestureHaptics = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    func hapticLevel(for key: String) -> Double { _hapticLevels[key] ?? HapticLevel.default }
    func gestureHapticPattern(_ key: String) -> HapticPattern? { _gestureHaptics[key] }

    func hapticPattern(for event: HapticEvent) -> HapticPattern {
        _hapticAssignments[event] ?? event.defaultPattern
    }

    /// Surface-feel (trackpad texture) settings. The multitouch thread never
    /// reads this directly — it uses TouchTracker's snapshot, refreshed via
    /// `SurfaceFeelEngine.settingsDidChange()`.
    var surfaceFeel: SurfaceFeelSettings {
        get { surfaceFeelLock.lock(); defer { surfaceFeelLock.unlock() }; return _surfaceFeel }
        set {
            surfaceFeelLock.lock()
            _surfaceFeel = SurfaceFeelSettings.normalized(newValue)
            surfaceFeelLock.unlock()
            GlideConfigStore.shared.scheduleSave()
            SurfaceFeelEngine.settingsDidChange()
        }
    }

    /// Resolves which material plays — the single global material, or nil
    /// when Surface Feel is off. (Per-gesture materials were removed; the
    /// whole pad plays one material.)
    func surfaceMaterial(for gesture: String) -> Material? {
        _ = gesture
        let s = surfaceFeel
        guard s.enabled else { return nil }
        return s.resolvedGlobalMaterial()
    }

    var debugLoggingEnabled: Bool {
        get { _debugLogging }
        set { _debugLogging = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    var launchAtLoginEnabled: Bool {
        get { _launchAtLogin }
        set { _launchAtLogin = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    var autoDisableNativeGestures: Bool {
        get { _autoDisableNativeGestures }
        set { _autoDisableNativeGestures = newValue; GlideConfigStore.shared.scheduleSave() }
    }

    func resetTuning() { tuning = GestureTuning() }

    /// Keeps `enabled` — resetting the feel of the stick shouldn't switch it off.
    func resetTrackPoint() {
        var fresh = TrackPointSettings()
        fresh.enabled = _trackPoint.enabled
        trackPoint = fresh
    }

    func resetEdgeControls() {
        var fresh = EdgeControlsSettings()
        fresh.enabled = _edgeControls.enabled
        edgeControls = fresh
    }

    func resetSurfaceFeel() {
        var fresh = SurfaceFeelSettings()
        fresh.enabled = _surfaceFeel.enabled
        surfaceFeel = fresh
    }

    // MARK: Batch load — bypasses per-field saves (called by GlideConfigStore.load)

    func apply(_ config: GlideConfig) {
        var switcher = config.toAppSwitcher()
        var loadedRules = config.toRules()
        Self.migrateLegacyAppSwitcherRules(into: &switcher, rules: &loadedRules)
        _appSwitcher     = AppSwitcherSettings.normalized(switcher)
        _trackPoint      = TrackPointSettings.normalized(config.toTrackPoint())
        _edgeControls    = EdgeControlsSettings.normalized(config.toEdgeControls())
        _rules           = Self.normalizeRules(loadedRules, appSwitcher: _appSwitcher)
        updateHardwareClickSuppression()
        let normalizedTuning = Self.normalizedTuning(config.toTuning())
        tuningLock.lock(); _tuning = normalizedTuning; tuningLock.unlock()
        _windowTargeting = WindowTargetingMode(rawValue: config.preferences.windowTargeting) ?? .focusedThenCursor
        _hapticFeedback  = config.preferences.hapticFeedback
        _hapticLevels    = config.hapticLevels.mapValues { min(max($0, 0), 1) }
        _gestureHaptics  = config.gestureHaptics.compactMapValues(HapticPattern.init(rawValue:))
        _hapticAssignments = HapticEvent.defaultAssignments.merging(
            config.haptics.compactMap { key, value -> (HapticEvent, HapticPattern)? in
                guard let event = HapticEvent(rawValue: key), let pattern = HapticPattern(rawValue: value) else { return nil }
                return (event, pattern)
            },
            uniquingKeysWith: { _, loaded in loaded }
        )
        _debugLogging    = config.preferences.debugLogging
        _launchAtLogin   = config.preferences.launchAtLogin
        _autoDisableNativeGestures = config.preferences.autoDisableNativeGestures
        surfaceFeelLock.lock()
        _surfaceFeel = SurfaceFeelSettings.normalized(config.toSurfaceFeel())
        surfaceFeelLock.unlock()
        SurfaceFeelEngine.settingsDidChange()
    }

    // MARK: App Switcher ↔ gesture rules

    static func isAppSwitcherAction(_ action: GestureAction) -> Bool {
        action == .appSwitcherNext || action == .appSwitcherPrev
    }

    /// Pulls legacy app-switcher gesture rules into `AppSwitcherSettings` and removes them from the list.
    static func migrateLegacyAppSwitcherRules(into switcher: inout AppSwitcherSettings, rules: inout [GestureRule]) {
        guard rules.contains(where: { isAppSwitcherAction($0.action) }) else { return }
        if !switcher.enabled { switcher.enabled = true }
        rules.removeAll { isAppSwitcherAction($0.action) }
    }

    /// Removes horizontal swipe rules that would conflict with the reserved app-switcher slot.
    /// Removes horizontal swipe rules that would conflict with app switcher (plain swipes only).
    static func stripReservedHorizontalSwipes(from rules: inout [GestureRule], fingerCount: Int) {
        rules.removeAll {
            $0.fingers == fingerCount &&
            ($0.direction == .swipeLeft || $0.direction == .swipeRight || $0.direction == .swipeLeftRight) &&
            !$0.modifierFilter.requiresModifierHeld
        }
    }

    // MARK: Rule normalization (duplicates are allowed — latest match wins at runtime)

    private static func normalizeRules(_ rules: [GestureRule], appSwitcher: AppSwitcherSettings) -> [GestureRule] {
        var copy = rules
        copy.removeAll { isAppSwitcherAction($0.action) }
        if appSwitcher.enabled {
            stripReservedHorizontalSwipes(from: &copy, fingerCount: appSwitcher.fingers)
        }
        return copy.map { normalizedRule($0) }
    }

    static func normalizedRule(_ rule: GestureRule) -> GestureRule {
        var r = GestureRule.migratingLegacyAppFilter(rule)
        r.fingers = min(max(r.fingers, 2), 5)
        r.speed   = (r.speed == .any || !r.direction.hasSpeed) ? .normal : r.speed
        if r.direction.isClickLike {
            r.reciprocalEnabled = false
            r.continuous = false
            r.continuousNegativeAction = .doNothing
            r.continuousPositiveAction = .doNothing
            r.continuousEndAction = .doNothing
            r.continuousNegativeShortcut = nil
            r.continuousPositiveShortcut = nil
            r.continuousEndShortcut = nil
            r.continuousBeginKeyboard = []
            r.continuousNegativeKeyboard = []
            r.continuousPositiveKeyboard = []
            r.continuousEndKeyboard = []
        }
        if !r.supportsContinuousGestures {
            r.continuous = false
            r.continuousNegativeAction = .doNothing
            r.continuousPositiveAction = .doNothing
            r.continuousEndAction = .doNothing
            r.continuousNegativeShortcut = nil
            r.continuousPositiveShortcut = nil
            r.continuousEndShortcut = nil
            r.continuousBeginKeyboard = []
            r.continuousNegativeKeyboard = []
            r.continuousPositiveKeyboard = []
            r.continuousEndKeyboard = []
        }
        if r.continuous {
            r.reciprocalEnabled = false
            r.reciprocalAction = nil
            if r.action == .doNothing, !r.continuousBeginKeyboard.isEmpty {
                r.action = .advancedKeyboard
                r.advancedKeyboard = r.continuousBeginKeyboard
                r.continuousBeginKeyboard = []
            }
        }
        return r
    }

    // Single authoritative tuning normalizer — also called by PreferencesStore
    static func normalizedTuning(_ t: GestureTuning) -> GestureTuning {
        var n = t
        n.initialThreshold         = max(0.005, n.initialThreshold)
        n.appSwitcherStepThreshold = max(0.001, n.appSwitcherStepThreshold)
        n.appSwitcherDebounce      = max(0.0,   n.appSwitcherDebounce)
        n.continuousStepThreshold  = max(0.005, min(n.continuousStepThreshold, 0.12))
        n.continuousDebounce       = max(0.0, min(n.continuousDebounce, 0.5))
        n.slowVelocityThreshold    = max(0.001, min(n.slowVelocityThreshold, 0.020))
        n.fastVelocityThreshold    = max(n.slowVelocityThreshold + 0.001,
                                         max(0.003, min(n.fastVelocityThreshold, 0.030)))
        n.candidateFrames          = max(1, min(n.candidateFrames, 8))
        n.pinchSpreadThreshold     = max(0.002, n.pinchSpreadThreshold)
        n.pinchFrameSpreadThreshold = max(0.001, n.pinchFrameSpreadThreshold)
        n.swipeCoherenceThreshold  = max(0.0, min(n.swipeCoherenceThreshold, 0.95))
        n.swipeAngleTolerance      = max(20, min(n.swipeAngleTolerance, 45))
        n.tapHoldDuration          = max(0.3, min(n.tapHoldDuration, 3.0))
        let clampForce = { (v: Float) in max(0.15, min(v, 0.45)) }
        n.forceClickMargin.left   = clampForce(n.forceClickMargin.left)
        n.forceClickMargin.right  = clampForce(n.forceClickMargin.right)
        n.forceClickMargin.top    = clampForce(n.forceClickMargin.top)
        n.forceClickMargin.bottom = clampForce(n.forceClickMargin.bottom)
        let clamp = { (v: Float) in max(EdgeMargin.range.lowerBound,
                                        min(v, EdgeMargin.range.upperBound)) }
        n.edgeMargin.left   = clamp(n.edgeMargin.left)
        n.edgeMargin.right  = clamp(n.edgeMargin.right)
        n.edgeMargin.top    = clamp(n.edgeMargin.top)
        n.edgeMargin.bottom = clamp(n.edgeMargin.bottom)
        n.clickPressure = ClickPressure.fingerCounts.map {
            n.clickThreshold(fingers: $0).clamped(to: ClickPressure.clickRange)
        }
        n.forcePressure = ClickPressure.fingerCounts.map {
            n.forceThreshold(fingers: $0).clamped(to: ClickPressure.forceRange)
        }
        return n
    }

    // MARK: Defaults

    static let defaultAppSwitcher = AppSwitcherSettings(enabled: true, fingers: 3)

    /// The gesture set a new install starts with, and what "Reset to Defaults"
    /// restores.
    ///
    /// Organised by finger count rather than by action, because that is how a
    /// hand learns it: three fingers act on the *system*, four on the *window*,
    /// five jump straight to fullscreen. Nothing here needs a speed tier, an app
    /// to be installed, or a script to run — the set has to work on a machine
    /// it has never seen.
    ///
    /// **Ordering is load-bearing.** When two rules match the same gesture the
    /// later one wins, so a broad rule is listed first and its window-state
    /// override follows.
    static let defaultRules: [GestureRule] = {
        /// `zone` and `hapticPattern` aren't initializer parameters, so the
        /// helpers set them afterwards.
        func swipe(_ fingers: Int,
                   _ direction: GestureDirection,
                   _ action: GestureAction,
                   state: WindowStateFilter = .any,
                   reciprocal: Bool = true,
                   haptic: HapticPattern? = nil) -> GestureRule {
            var rule = GestureRule(fingers: fingers,
                                   direction: direction,
                                   action: action,
                                   windowStateFilter: state,
                                   reciprocalEnabled: reciprocal)
            rule.hapticPattern = haptic
            return rule
        }

        func forceClick(_ fingers: Int,
                        _ zone: TrackpadZone,
                        _ action: GestureAction,
                        haptic: HapticPattern? = nil) -> GestureRule {
            var rule = GestureRule(fingers: fingers, direction: .forceClick, action: action)
            rule.zone = zone
            rule.hapticPattern = haptic
            return rule
        }

        return [
            // ── 3 fingers — the system layer ──
            // Horizontal is absent on purpose: three-finger left/right is the
            // App Switcher's reserved slot and is stripped from any rule list.
            swipe(3, .swipeUp,   .missionControl,  haptic: .doubleTap),
            swipe(3, .swipeDown, .minimizeAllApps, haptic: .falling),

            GestureRule(fingers: 3, direction: .click, action: .quitFrontmost),
            // Quitting Finder, or Glide itself while its window is open, is never
            // what the gesture meant. Listed after the broad rule so they win.
            GestureRule(fingers: 3, direction: .click, action: .closeWindow,
                        appFilter: "com.apple.finder"),
            GestureRule(fingers: 3, direction: .click, action: .closeWindow,
                        appFilter: "com.glide.app"),

            // Screenshots are silent: the shutter is the feedback, and a haptic
            // on top of it reads as a second, phantom capture.
            forceClick(3, .topLeft,  .screenshotFullClipboard, haptic: HapticPattern.none),
            forceClick(3, .topRight, .screenshotAreaClipboard, haptic: HapticPattern.none),

            // ── 4 fingers — the window layer ──
            // A ladder, one rung per swipe: up grows the window (normal →
            // maximized → fullscreen), down walks the same steps back and then
            // minimizes. The window's current state picks the rung, so the same
            // gesture keeps doing "more" or "less" without anything to remember.
            swipe(4, .swipeUp,   .maximizeWindow,  reciprocal: false),
            swipe(4, .swipeUp,   .enterFullscreen, state: .maximized),
            swipe(4, .swipeDown, .minimizeWindow,  state: .notMaximized, reciprocal: false),
            swipe(4, .swipeDown, .restoreWindow,   state: .maximized),
            swipe(4, .swipeDown, .exitFullscreen,  state: .fullscreen),

            swipe(4, .swipeLeft,  .snapLeft),
            swipe(4, .swipeRight, .snapRight),

            forceClick(4, .any, .hideApp),

            // ── 5 fingers — straight to fullscreen ──
            swipe(5, .swipeUp,   .enterFullscreen, state: .notFullscreen),
            swipe(5, .swipeDown, .exitFullscreen,  state: .fullscreen),
        ]
    }()
}


import Cocoa
import CoreGraphics

/// User-defined key combination for `.customShortcut` gesture actions.
struct KeyboardShortcut: Codable, Equatable, Hashable {
    var keyCode: UInt16
    var command: Bool = false
    var shift: Bool = false
    var control: Bool = false
    var option: Bool = false

    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if command { flags.insert(.maskCommand) }
        if shift   { flags.insert(.maskShift) }
        if control { flags.insert(.maskControl) }
        if option  { flags.insert(.maskAlternate) }
        return flags
    }

    var displayString: String {
        var parts: [String] = []
        if control { parts.append("⌃") }
        if option  { parts.append("⌥") }
        if shift   { parts.append("⇧") }
        if command { parts.append("⌘") }
        parts.append(KeyCodeLabels.name(for: keyCode))
        return parts.joined()
    }

    // keyCode 0 is the A key — "not set" is modeled by a nil KeyboardShortcut,
    // so every constructed shortcut is valid.
    var isValid: Bool { true }

    init(keyCode: UInt16, command: Bool = false, shift: Bool = false,
         control: Bool = false, option: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.shift = shift
        self.control = control
        self.option = option
    }

    init?(yamlKeyCode: Int?, modifiers: [String]?) {
        guard let yamlKeyCode, yamlKeyCode >= 0 else { return nil }
        keyCode = UInt16(yamlKeyCode)
        command = false; shift = false; control = false; option = false
        for mod in modifiers ?? [] {
            switch mod.lowercased() {
            case "command", "cmd":  command = true
            case "shift":           shift = true
            case "control", "ctrl": control = true
            case "option", "alt":   option = true
            default: break
            }
        }
    }

    var yamlModifiers: [String] {
        var mods: [String] = []
        if command { mods.append("command") }
        if shift   { mods.append("shift") }
        if control { mods.append("control") }
        if option  { mods.append("option") }
        return mods
    }
}

enum KeyCodeLabels {
    static func name(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case 0x00: return "A"
        case 0x01: return "S"
        case 0x02: return "D"
        case 0x03: return "F"
        case 0x04: return "H"
        case 0x05: return "G"
        case 0x06: return "Z"
        case 0x07: return "X"
        case 0x08: return "C"
        case 0x09: return "V"
        case 0x0B: return "B"
        case 0x0C: return "Q"
        case 0x0D: return "W"
        case 0x0E: return "E"
        case 0x0F: return "R"
        case 0x10: return "Y"
        case 0x11: return "T"
        case 0x12: return "1"
        case 0x13: return "2"
        case 0x14: return "3"
        case 0x15: return "4"
        case 0x16: return "6"
        case 0x17: return "5"
        case 0x18: return "="
        case 0x19: return "9"
        case 0x1A: return "7"
        case 0x1B: return "-"
        case 0x1C: return "8"
        case 0x1D: return "0"
        case 0x1E: return "]"
        case 0x1F: return "O"
        case 0x20: return "U"
        case 0x21: return "["
        case 0x22: return "I"
        case 0x23: return "P"
        case 0x24: return "Return"
        case 0x25: return "L"
        case 0x26: return "J"
        case 0x27: return "'"
        case 0x28: return "K"
        case 0x29: return ";"
        case 0x2A: return "\\"
        case 0x2B: return ","
        case 0x2C: return "/"
        case 0x2D: return "N"
        case 0x2E: return "M"
        case 0x2F: return "."
        case 0x30: return "Tab"
        case 0x31: return "Space"
        case 0x32: return "`"
        case 0x33: return "Delete"
        case 0x35: return "Esc"
        case 0x36, 0x37: return "⌘"
        case 0x38: return "⇧"
        case 0x39: return "Caps Lock"
        case 0x3A: return "⌥"
        case 0x3B: return "⌃"
        // Codes below follow HIToolbox Events.h (kVK_*).
        case 0x3C: return "Right ⇧"
        case 0x3D: return "Right ⌥"
        case 0x3E: return "Right ⌃"
        case 0x3F: return "Fn"
        case 0x40: return "F17"
        case 0x41: return "Keypad ."
        case 0x43: return "Keypad *"
        case 0x45: return "Keypad +"
        case 0x47: return "Keypad Clear"
        case 0x48: return "Volume Up"
        case 0x49: return "Volume Down"
        case 0x4A: return "Mute"
        case 0x4B: return "Keypad /"
        case 0x4C: return "Keypad ⏎"
        case 0x4E: return "Keypad -"
        case 0x4F: return "F18"
        case 0x50: return "F19"
        case 0x51: return "Keypad ="
        case 0x52: return "Keypad 0"
        case 0x53: return "Keypad 1"
        case 0x54: return "Keypad 2"
        case 0x55: return "Keypad 3"
        case 0x56: return "Keypad 4"
        case 0x57: return "Keypad 5"
        case 0x58: return "Keypad 6"
        case 0x59: return "Keypad 7"
        case 0x5A: return "F20"
        case 0x5B: return "Keypad 8"
        case 0x5C: return "Keypad 9"
        case 0x60: return "F5"
        case 0x61: return "F6"
        case 0x62: return "F7"
        case 0x63: return "F3"
        case 0x64: return "F8"
        case 0x65: return "F9"
        case 0x67: return "F11"
        case 0x69: return "F13"
        case 0x6A: return "F16"
        case 0x6B: return "F14"
        case 0x6D: return "F10"
        case 0x6F: return "F12"
        case 0x71: return "F15"
        case 0x72: return "Help"
        case 0x73: return "Home"
        case 0x74: return "Page Up"
        case 0x75: return "Forward Delete"
        case 0x76: return "F4"
        case 0x77: return "End"
        case 0x78: return "F2"
        case 0x79: return "Page Down"
        case 0x7A: return "F1"
        case 0x7B: return "Left"
        case 0x7C: return "Right"
        case 0x7D: return "Down"
        case 0x7E: return "Up"
        default:   return "Key \(keyCode)"
        }
    }

    static func keyCode(forToken token: String) -> UInt16? {
        switch token.lowercased().replacingOccurrences(of: "_", with: "") {
        case "tab": return 0x30
        case "space": return 0x31
        case "return", "enter": return 0x24
        case "esc", "escape": return 0x35
        case "delete", "backspace": return 0x33
        case "left", "leftarrow": return 0x7B
        case "right", "rightarrow": return 0x7C
        case "down", "downarrow": return 0x7D
        case "up", "uparrow": return 0x7E
        case "leftalt", "rightalt", "alt", "option", "leftoption": return 0x3A
        case "leftshift", "rightshift", "shift": return 0x38
        case "leftcmd", "cmd", "command", "leftcommand": return 0x37
        case "rightcmd", "rightcommand": return 0x36
        case "leftctrl", "rightctrl", "ctrl", "control", "leftcontrol", "rightcontrol": return 0x3B
        default:
            if token.lowercased().hasPrefix("key"),
               let value = UInt16(token.dropFirst(3)) {
                return value
            }
            return nil
        }
    }

    static func tokenName(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case 0x30: return "tab"
        case 0x31: return "space"
        case 0x24: return "return"
        case 0x35: return "escape"
        case 0x33: return "delete"
        case 0x7B: return "left"
        case 0x7C: return "right"
        case 0x7D: return "down"
        case 0x7E: return "up"
        case 0x3A: return "leftalt"
        case 0x38: return "leftshift"
        case 0x37: return "leftcmd"
        case 0x36: return "rightcmd"
        case 0x3B: return "leftctrl"
        default: return "key\(keyCode)"
        }
    }
}

enum KeyboardInputEvent: String, Codable, CaseIterable {
    case tap = "tap"
    case hold = "hold"
    case release = "release"

    var label: String {
        switch self {
        case .tap: return "Tap"
        case .hold: return "Hold"
        case .release: return "Release"
        }
    }
}

struct KeyboardInputStep: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var event: KeyboardInputEvent = .tap
    var keyCode: UInt16 = 0x30
    var command: Bool = false
    var shift: Bool = false
    var control: Bool = false
    var option: Bool = false

    private enum CodingKeys: String, CodingKey {
        case event, keyCode, command, shift, control, option
    }

    var modifierFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if command { flags.insert(.maskCommand) }
        if shift { flags.insert(.maskShift) }
        if control { flags.insert(.maskControl) }
        if option { flags.insert(.maskAlternate) }
        return flags
    }

    var displayString: String {
        let prefix: String
        switch event {
        case .tap: prefix = "Tap "
        case .hold: prefix = "Hold "
        case .release: prefix = "Release "
        }
        var mods: [String] = []
        if control { mods.append("⌃") }
        if option { mods.append("⌥") }
        if shift { mods.append("⇧") }
        if command { mods.append("⌘") }
        return prefix + mods.joined() + KeyCodeLabels.name(for: keyCode)
    }

    init(event: KeyboardInputEvent = .tap, keyCode: UInt16 = 0x30,
         command: Bool = false, shift: Bool = false, control: Bool = false, option: Bool = false) {
        self.event = event
        self.keyCode = keyCode
        self.command = command
        self.shift = shift
        self.control = control
        self.option = option
    }

    init?(token: String) {
        var raw = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return nil }

        if raw.hasPrefix("+") {
            event = .hold
            raw.removeFirst()
        } else if raw.hasPrefix("-") {
            event = .release
            raw.removeFirst()
        } else {
            event = .tap
        }

        var command = false, shift = false, control = false, option = false
        let parts = raw.components(separatedBy: "+").filter { !$0.isEmpty }
        guard let keyToken = parts.last, let keyCode = KeyCodeLabels.keyCode(forToken: keyToken) else { return nil }
        for mod in parts.dropLast() {
            switch mod {
            case "cmd", "command", "leftcmd": command = true
            case "shift", "leftshift": shift = true
            case "ctrl", "control", "leftctrl": control = true
            case "alt", "option", "leftalt": option = true
            default: break
            }
        }
        self.keyCode = keyCode
        self.command = command
        self.shift = shift
        self.control = control
        self.option = option
    }

    var token: String {
        let key = KeyCodeLabels.tokenName(for: keyCode)
        switch event {
        case .hold:
            return "+\(key)"
        case .release:
            return "-\(key)"
        case .tap:
            var parts: [String] = []
            if command { parts.append("leftcmd") }
            if shift { parts.append("leftshift") }
            if control { parts.append("leftctrl") }
            if option { parts.append("leftalt") }
            parts.append(key)
            return parts.joined(separator: "+")
        }
    }
}
