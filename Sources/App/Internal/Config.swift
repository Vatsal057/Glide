import Foundation

// ─────────────────────────────────────────────
// MARK: - GlideConfig (top-level model)
// ─────────────────────────────────────────────

/// Full serializable representation of Glide settings.
/// Mirrors the config.yaml schema:
///
///   touchpad:
///     speed: { swipe_threshold, fast_velocity_threshold, ... }
///     preferences: { window_targeting, haptic_feedback, ... }
///     tuning: { ... }
///     gestures:
///       - { type, direction, fingers, speed, action, app_filter, app_path, reciprocal }
///
struct GlideConfig {

    struct Speed {
        var swipeThreshold: Float = 0.014
        var fastVelocityThreshold: Float = 0.009
        var slowVelocityThreshold: Float = 0.005
        var speedLogic: String = "simple"   // "simple" | "classic"
    }

    struct Preferences {
        var windowTargeting: String = "Focused Window First"
        var hapticFeedback: Bool = true
        var debugLogging: Bool = false
        var launchAtLogin: Bool = false
        var autoDisableNativeGestures: Bool = false
    }

    struct AppSwitcher {
        var enabled: Bool = true
        var style: String = "newer"
        var fingers: Int = 3
        var skipWindowlessFinder: Bool = true
        var restoreMinimizedOnCommit: Bool = true
        var animationsEnabled: Bool = false
    }

    struct TrackPoint {
        var enabled: Bool = true
        var activationMode: String = "double_tap_hold"
        var zone: String = "bottom_right"
        var zoneSize: Float = 0.198
        var activationDelay: Double = 0.59
        var activationMovement: Float = 0.012
        var doubleTapWindow: Double = 0.35
        var deadZone: Float = 0.006
        var pushRange: Float = 0.042
        var maxSpeed: Float = 3350
        var acceleration: Float = 1.39
        var hapticFeedback: Bool = true
        var scrollEnabled: Bool = true
        var scrollSpeed: Float = 1200
        var invertScroll: Bool = false
        var smoothing: Float = 0.022
    }

    struct EdgeControls {
        var enabled: Bool = true
        var topEdge: String = "none"
        var bottomEdge: String = "none"
        var leftEdge: String = "brightness"
        var rightEdge: String = "volume"
        var splitTop: Bool = false
        var splitBottom: Bool = false
        var splitLeft: Bool = false
        var splitRight: Bool = false
        var topEdgeSecondary: String = "none"
        var bottomEdgeSecondary: String = "none"
        var leftEdgeSecondary: String = "none"
        var rightEdgeSecondary: String = "none"
        var marginMm: Double = 18.0
        var activationTravelMm: Double = 4.0
        var scrollSpeed: Double = 26.0
        var invertScroll: Bool = false
        var scrollMomentum: Bool = true
    }

    struct Tuning {
        var appSwitcherStepThreshold: Float = 0.002
        var appSwitcherDebounce: Double = 0.05
        var continuousStepThreshold: Float = 0.025
        var continuousDebounce: Double = 0.08
        var candidateFrames: Int = 3
        var pinchSpreadThreshold: Float = 0.015
        var pinchFrameSpreadThreshold: Float = 0.008
        var swipeCoherenceThreshold: Float = 0.30
        var swipeAngleTolerance: Float = 45.0
        var tapHoldDuration: Double = 0.5
        var forceClickCornerMargin: Float = 0.35
        var forceClickMarginLeft: Float = 0.35
        var forceClickMarginRight: Float = 0.35
        var forceClickMarginTop: Float = 0.35
        var forceClickMarginBottom: Float = 0.35
        var edgeMarginEnabled: Bool = true
        var edgeMarginLeft: Float = 0.0
        var edgeMarginRight: Float = 0.0
        var edgeMarginTop: Float = 0.0
        var edgeMarginBottom: Float = 0.19
        var clickPressure: [Float] = [ClickPressure.clickDefault, ClickPressure.clickDefault, ClickPressure.clickDefault]
        var forcePressure: [Float] = [ClickPressure.forceDefault, ClickPressure.forceDefault, ClickPressure.forceDefault]
    }

    struct Gesture {
        var name: String? = nil     // user-given label
        var type: String            // "swipe" | "click"
        var direction: String?      // "up" | "down" | "left" | "right" — nil for click
        var fingers: Int
        var speed: String?          // "slow" | "normal" | "fast" — nil for click
        var action: String
        var appFilter: String?
        var windowState: String?
        var modifierFilter: String?
        var zone: String? = nil     // force-click corner: "top_left" … nil = anywhere
        var appPath: String?
        var menuPath: [String]?
        var shortcutKeyCode: Int?
        var shortcutModifiers: [String]?
        var shortcutName: String? = nil
        var script: String? = nil
        var haptic: String? = nil   // per-gesture HapticPattern rawValue; nil = automatic
        var hapticIntensity: Double? = nil   // per-gesture 0…1; nil = Tuning cell's level
        var advancedKeyboard: [String]?
        var reciprocal: Bool
        /// Custom inverse action for the reciprocal swipe; nil = automatic inverse.
        var reciprocalAction: String? = nil
        var continuous: Bool = false
        var continuousNegativeAction: String?
        var continuousPositiveAction: String?
        var continuousEndAction: String?
        var continuousNegativeShortcutKeyCode: Int?
        var continuousNegativeShortcutModifiers: [String]?
        var continuousPositiveShortcutKeyCode: Int?
        var continuousPositiveShortcutModifiers: [String]?
        var continuousEndShortcutKeyCode: Int?
        var continuousEndShortcutModifiers: [String]?
        var continuousBeginKeyboard: [String]?
        var continuousNegativeKeyboard: [String]?
        var continuousPositiveKeyboard: [String]?
        var continuousEndKeyboard: [String]?
        var enabled: Bool = true
        var draft: Bool = false
        /// True when this rule is triggered by a global keyboard shortcut, not a trackpad gesture.
        var keyboardBinding: Bool = false
        /// Carbon key code for the global hotkey (only when `keyboardBinding` is true).
        var triggerShortcutKeyCode: Int? = nil
        var triggerShortcutModifiers: [String]? = nil
    }

    /// Raw `surface_feel:` section. Per-material field overrides are
    /// field-name → value (e.g. ["tooth_mm": 2.5]).
    struct SurfaceFeel {
        var enabled: Bool = false
        var contactScope: String = "both"
        var material: String = "felt"
        var intensity: Double = 0.8
        var pressSizeScaling: Bool = true
        var soundEnabled: Bool = false
        var soundVolume: Double = 0.8
        var roughness: Double = 1.0
        var patternSpacing: Double = 1.0
        var minForce: Double = 0.10
        var maxForce: Double = 19.0
        var softResponse: Double = 0.35
        var audioProfile: String = "tactile"
        var tone: Double = 0.3
        /// preset name → field overrides
        var materials: [String: [String: Double]] = [:]
    }

    var speed: Speed = Speed()
    var preferences: Preferences = Preferences()
    var appSwitcher: AppSwitcher = AppSwitcher()
    var trackPoint: TrackPoint = TrackPoint()
    var edgeControls: EdgeControls = EdgeControls()
    var tuning: Tuning = Tuning()
    /// haptic event rawValue → pattern rawValue (see HapticEvent / HapticPattern)
    var haptics: [String: String] = [:]
    /// Haptic intensity 0…1, keyed by HapticEvent rawValue or `Haptic.cellKey` ("swipe_up_3").
    var hapticLevels: [String: Double] = [:]
    /// Tuning-cell pattern rawValue keyed by `Haptic.cellKey`; missing = Automatic.
    var gestureHaptics: [String: String] = [:]
    var surfaceFeel: SurfaceFeel = SurfaceFeel()
    var gestures: [Gesture] = []
}

// ─────────────────────────────────────────────
// MARK: - GlideConfig ↔ Settings bridge
// ─────────────────────────────────────────────

extension GlideConfig {

    // ── Build a GlideConfig from current in-memory Settings ──

    static func fromSettings() -> GlideConfig {
        let s = Settings.shared
        let t = s.tuning
        var cfg = GlideConfig()

        cfg.speed.swipeThreshold         = t.initialThreshold
        cfg.speed.fastVelocityThreshold  = t.fastVelocityThreshold
        cfg.speed.slowVelocityThreshold  = t.slowVelocityThreshold
        cfg.speed.speedLogic             = t.speedLogic.rawValue

        cfg.preferences.windowTargeting  = s.windowTargetingMode.rawValue
        cfg.preferences.hapticFeedback   = s.hapticFeedbackEnabled
        cfg.hapticLevels   = s.hapticLevels
        cfg.gestureHaptics = s.gestureHaptics.mapValues(\.rawValue)
        cfg.haptics = Dictionary(uniqueKeysWithValues: s.hapticAssignments.map { ($0.key.rawValue, $0.value.rawValue) })
        let sf = s.surfaceFeel
        cfg.surfaceFeel.enabled = sf.enabled
        cfg.surfaceFeel.contactScope = sf.contactScope.rawValue
        cfg.surfaceFeel.material = sf.material
        cfg.surfaceFeel.intensity = sf.intensity
        cfg.surfaceFeel.pressSizeScaling = sf.pressSizeScaling
        cfg.surfaceFeel.soundEnabled = sf.soundEnabled
        cfg.surfaceFeel.soundVolume = sf.soundVolume
        cfg.surfaceFeel.roughness = sf.roughness
        cfg.surfaceFeel.patternSpacing = sf.patternSpacing
        cfg.surfaceFeel.minForce = sf.minForce
        cfg.surfaceFeel.maxForce = sf.maxForce
        cfg.surfaceFeel.softResponse = sf.softResponse
        cfg.surfaceFeel.audioProfile = sf.audioProfile
        cfg.surfaceFeel.tone = sf.tone
        cfg.surfaceFeel.materials = Dictionary(uniqueKeysWithValues:
            sf.materialOverrides.map { name, m in
                (name, ["tooth_mm": m.toothMM,
                        "max_tick_rate": m.maxTickRate,
                        "jitter": m.jitter,
                        "burst": Double(m.burst),
                        "burst_gap_teeth": Double(m.burstGapTeeth)])
            })
        cfg.preferences.debugLogging     = s.debugLoggingEnabled
        cfg.preferences.launchAtLogin    = s.launchAtLoginEnabled
        cfg.preferences.autoDisableNativeGestures = s.autoDisableNativeGestures

        cfg.appSwitcher.enabled = s.appSwitcher.enabled
        cfg.appSwitcher.style   = s.appSwitcher.style.rawValue
        cfg.appSwitcher.fingers = s.appSwitcher.fingers
        cfg.appSwitcher.skipWindowlessFinder = s.appSwitcher.skipWindowlessFinder
        cfg.appSwitcher.restoreMinimizedOnCommit = s.appSwitcher.restoreMinimizedOnCommit
        cfg.appSwitcher.animationsEnabled = s.appSwitcher.animationsEnabled

        cfg.trackPoint.enabled            = s.trackPoint.enabled
        cfg.trackPoint.activationMode     = s.trackPoint.activationMode.rawValue
        cfg.trackPoint.zone               = s.trackPoint.zone.yamlValue ?? "bottom_right"
        cfg.trackPoint.zoneSize           = s.trackPoint.zoneSize
        cfg.trackPoint.activationDelay    = s.trackPoint.activationDelay
        cfg.trackPoint.activationMovement = s.trackPoint.activationMovement
        cfg.trackPoint.doubleTapWindow    = s.trackPoint.doubleTapWindow
        cfg.trackPoint.deadZone           = s.trackPoint.deadZone
        cfg.trackPoint.pushRange          = s.trackPoint.pushRange
        cfg.trackPoint.maxSpeed           = s.trackPoint.maxSpeed
        cfg.trackPoint.acceleration       = s.trackPoint.acceleration
        cfg.trackPoint.hapticFeedback     = s.trackPoint.hapticFeedback
        cfg.trackPoint.scrollEnabled      = s.trackPoint.scrollEnabled
        cfg.trackPoint.scrollSpeed        = s.trackPoint.scrollSpeed
        cfg.trackPoint.invertScroll       = s.trackPoint.invertScroll
        cfg.trackPoint.smoothing          = s.trackPoint.smoothing

        cfg.edgeControls.enabled    = s.edgeControls.enabled
        cfg.edgeControls.topEdge    = s.edgeControls.topEdge.rawValue
        cfg.edgeControls.bottomEdge = s.edgeControls.bottomEdge.rawValue
        cfg.edgeControls.leftEdge   = s.edgeControls.leftEdge.rawValue
        cfg.edgeControls.rightEdge   = s.edgeControls.rightEdge.rawValue
        cfg.edgeControls.splitTop    = s.edgeControls.splitTop
        cfg.edgeControls.splitBottom = s.edgeControls.splitBottom
        cfg.edgeControls.splitLeft   = s.edgeControls.splitLeft
        cfg.edgeControls.splitRight  = s.edgeControls.splitRight
        cfg.edgeControls.topEdgeSecondary = s.edgeControls.topEdgeSecondary.rawValue
        cfg.edgeControls.bottomEdgeSecondary = s.edgeControls.bottomEdgeSecondary.rawValue
        cfg.edgeControls.leftEdgeSecondary = s.edgeControls.leftEdgeSecondary.rawValue
        cfg.edgeControls.rightEdgeSecondary = s.edgeControls.rightEdgeSecondary.rawValue
        cfg.edgeControls.marginMm    = s.edgeControls.marginMm
        cfg.edgeControls.activationTravelMm = s.edgeControls.activationTravelMm
        cfg.edgeControls.scrollSpeed = s.edgeControls.scrollSpeed
        cfg.edgeControls.invertScroll = s.edgeControls.invertScroll
        cfg.edgeControls.scrollMomentum = s.edgeControls.scrollMomentum

        cfg.tuning.appSwitcherStepThreshold  = t.appSwitcherStepThreshold
        cfg.tuning.appSwitcherDebounce       = t.appSwitcherDebounce
        cfg.tuning.continuousStepThreshold   = t.continuousStepThreshold
        cfg.tuning.continuousDebounce        = t.continuousDebounce
        cfg.tuning.candidateFrames           = t.candidateFrames
        cfg.tuning.pinchSpreadThreshold      = t.pinchSpreadThreshold
        cfg.tuning.pinchFrameSpreadThreshold = t.pinchFrameSpreadThreshold
        cfg.tuning.swipeCoherenceThreshold   = t.swipeCoherenceThreshold
        cfg.tuning.swipeAngleTolerance       = t.swipeAngleTolerance
        cfg.tuning.tapHoldDuration           = t.tapHoldDuration
        cfg.tuning.forceClickMarginLeft      = t.forceClickMargin.left
        cfg.tuning.forceClickMarginRight     = t.forceClickMargin.right
        cfg.tuning.forceClickMarginTop       = t.forceClickMargin.top
        cfg.tuning.forceClickMarginBottom    = t.forceClickMargin.bottom
        cfg.tuning.edgeMarginEnabled         = t.edgeMarginEnabled
        cfg.tuning.edgeMarginLeft            = t.edgeMargin.left
        cfg.tuning.edgeMarginRight           = t.edgeMargin.right
        cfg.tuning.edgeMarginTop             = t.edgeMargin.top
        cfg.tuning.edgeMarginBottom          = t.edgeMargin.bottom
        cfg.tuning.clickPressure             = ClickPressure.fingerCounts.map { t.clickThreshold(fingers: $0) }
        cfg.tuning.forcePressure             = ClickPressure.fingerCounts.map { t.forceThreshold(fingers: $0) }
        cfg.gestures = s.rules.map { rule in
            let typeStr: String
            switch rule.direction {
            case .forceClick:           typeStr = "force_click"
            case .click:                typeStr = "click"
            case .tapHold:              typeStr = "hold"
            default:                    typeStr = "swipe"
            }
            let hasDirection = !rule.direction.isClickLike
            let normalized = GestureRule.migratingLegacyAppFilter(rule)
            var gesture = GlideConfig.Gesture(
                name:        rule.name,
                type:        typeStr,
                direction:   hasDirection ? yamlDirection(rule.direction) : nil,
                fingers:     rule.fingers,
                speed:       rule.direction.hasSpeed ? rule.speed.rawValue.lowercased() : nil,
                action:      rule.action.rawValue,
                appFilter:      normalized.appFilter,
                windowState:    normalized.windowStateFilter.yamlValue,
                modifierFilter: normalized.modifierFilter.yamlValue,
                zone:           rule.direction == .forceClick ? rule.zone.yamlValue : nil,
                appPath:        rule.appPath,
                menuPath:       rule.menuItemPath,
                shortcutKeyCode: rule.customShortcut.map { Int($0.keyCode) },
                shortcutModifiers: rule.customShortcut?.yamlModifiers,
                shortcutName: rule.shortcutName,
                script:       rule.script,
                haptic:       rule.hapticPattern?.rawValue,
                hapticIntensity: rule.hapticIntensity,
                advancedKeyboard: rule.advancedKeyboard.map(\.token).nilIfEmpty,
                reciprocal:  rule.reciprocalEnabled,
                reciprocalAction: rule.reciprocalAction?.rawValue,
                continuous:  rule.continuous,
                continuousNegativeAction: rule.continuousNegativeAction == .doNothing ? nil : rule.continuousNegativeAction.rawValue,
                continuousPositiveAction: rule.continuousPositiveAction == .doNothing ? nil : rule.continuousPositiveAction.rawValue,
                continuousEndAction:      rule.continuousEndAction == .doNothing ? nil : rule.continuousEndAction.rawValue,
                continuousNegativeShortcutKeyCode: rule.continuousNegativeAction == .customShortcut ? rule.continuousNegativeShortcut.map { Int($0.keyCode) } : nil,
                continuousNegativeShortcutModifiers: rule.continuousNegativeAction == .customShortcut ? rule.continuousNegativeShortcut?.yamlModifiers : nil,
                continuousPositiveShortcutKeyCode: rule.continuousPositiveAction == .customShortcut ? rule.continuousPositiveShortcut.map { Int($0.keyCode) } : nil,
                continuousPositiveShortcutModifiers: rule.continuousPositiveAction == .customShortcut ? rule.continuousPositiveShortcut?.yamlModifiers : nil,
                continuousEndShortcutKeyCode: rule.continuousEndAction == .customShortcut ? rule.continuousEndShortcut.map { Int($0.keyCode) } : nil,
                continuousEndShortcutModifiers: rule.continuousEndAction == .customShortcut ? rule.continuousEndShortcut?.yamlModifiers : nil,
                continuousBeginKeyboard: rule.continuousBeginKeyboard.map(\.token).nilIfEmpty,
                continuousNegativeKeyboard: rule.continuousNegativeAction == .advancedKeyboard ? rule.continuousNegativeKeyboard.map(\.token).nilIfEmpty : nil,
                continuousPositiveKeyboard: rule.continuousPositiveAction == .advancedKeyboard ? rule.continuousPositiveKeyboard.map(\.token).nilIfEmpty : nil,
                continuousEndKeyboard: rule.continuousEndAction == .advancedKeyboard ? rule.continuousEndKeyboard.map(\.token).nilIfEmpty : nil,
                enabled:     rule.isEnabled,
                draft:       rule.isDraft
            )
            if rule.isKeyboardBinding {
                gesture.keyboardBinding = true
                gesture.triggerShortcutKeyCode = rule.triggerShortcut.map { Int($0.keyCode) }
                gesture.triggerShortcutModifiers = rule.triggerShortcut?.yamlModifiers
            }
            return gesture
        }
        return cfg
    }

    // ── Convert to Settings-domain types (used by Settings.apply(_:)) ──

    func toAppSwitcher() -> AppSwitcherSettings {
        var s = AppSwitcherSettings()
        s.enabled = appSwitcher.enabled
        s.style = AppSwitcherStyle(rawValue: appSwitcher.style) ?? .newer
        s.fingers = appSwitcher.fingers
        s.skipWindowlessFinder = appSwitcher.skipWindowlessFinder
        s.restoreMinimizedOnCommit = appSwitcher.restoreMinimizedOnCommit
        s.animationsEnabled = appSwitcher.animationsEnabled
        return AppSwitcherSettings.normalized(s)
    }

    func toTrackPoint() -> TrackPointSettings {
        var p = TrackPointSettings()
        p.enabled            = trackPoint.enabled
        p.activationMode     = TrackPointActivationMode(rawValue: trackPoint.activationMode) ?? .twoFingerHold
        p.zone               = TrackpadZone(yamlValue: trackPoint.zone) ?? .bottomRight
        p.zoneSize           = trackPoint.zoneSize
        p.activationDelay    = trackPoint.activationDelay
        p.activationMovement = trackPoint.activationMovement
        p.doubleTapWindow    = trackPoint.doubleTapWindow
        p.deadZone           = trackPoint.deadZone
        p.pushRange          = trackPoint.pushRange
        p.maxSpeed           = trackPoint.maxSpeed
        p.acceleration       = trackPoint.acceleration
        p.hapticFeedback     = trackPoint.hapticFeedback
        p.scrollEnabled      = trackPoint.scrollEnabled
        p.scrollSpeed        = trackPoint.scrollSpeed
        p.invertScroll       = trackPoint.invertScroll
        p.smoothing          = trackPoint.smoothing
        return TrackPointSettings.normalized(p)
    }

    func toEdgeControls() -> EdgeControlsSettings {
        var e = EdgeControlsSettings()
        e.enabled    = edgeControls.enabled
        e.topEdge    = EdgeAction(rawValue: edgeControls.topEdge) ?? .none
        e.bottomEdge = EdgeAction(rawValue: edgeControls.bottomEdge) ?? .none
        e.leftEdge   = EdgeAction(rawValue: edgeControls.leftEdge) ?? .brightness
        e.rightEdge  = EdgeAction(rawValue: edgeControls.rightEdge) ?? .volume
        e.splitTop   = edgeControls.splitTop
        e.splitBottom = edgeControls.splitBottom
        e.splitLeft  = edgeControls.splitLeft
        e.splitRight = edgeControls.splitRight
        e.topEdgeSecondary = EdgeAction(rawValue: edgeControls.topEdgeSecondary) ?? .none
        e.bottomEdgeSecondary = EdgeAction(rawValue: edgeControls.bottomEdgeSecondary) ?? .none
        e.leftEdgeSecondary = EdgeAction(rawValue: edgeControls.leftEdgeSecondary) ?? .none
        e.rightEdgeSecondary = EdgeAction(rawValue: edgeControls.rightEdgeSecondary) ?? .none
        e.marginMm    = edgeControls.marginMm
        e.activationTravelMm = edgeControls.activationTravelMm
        e.scrollSpeed = edgeControls.scrollSpeed
        e.invertScroll = edgeControls.invertScroll
        e.scrollMomentum = edgeControls.scrollMomentum
        return EdgeControlsSettings.normalized(e)
    }

    func toSurfaceFeel() -> SurfaceFeelSettings {
        var s = SurfaceFeelSettings()
        s.enabled          = surfaceFeel.enabled
        switch surfaceFeel.contactScope.lowercased() {
        case "cursor", "one_finger", "1", "single":
            s.contactScope = .cursor
        case "scroll", "two_finger", "2":
            s.contactScope = .scroll
        default:
            s.contactScope = .both
        }
        s.material         = surfaceFeel.material
        s.intensity        = surfaceFeel.intensity
        s.pressSizeScaling = surfaceFeel.pressSizeScaling
        s.soundEnabled     = surfaceFeel.soundEnabled
        s.soundVolume      = surfaceFeel.soundVolume
        s.roughness        = surfaceFeel.roughness
        s.patternSpacing   = surfaceFeel.patternSpacing
        s.minForce         = surfaceFeel.minForce
        s.maxForce         = surfaceFeel.maxForce
        s.softResponse     = surfaceFeel.softResponse
        s.audioProfile     = surfaceFeel.audioProfile
        s.tone             = surfaceFeel.tone
        var overrides: [String: Material] = [:]
        for (name, fields) in surfaceFeel.materials {
            let key = name.lowercased()
            guard var m = Material.preset(named: key) else { continue }
            if let v = fields["tooth_mm"]        { m.toothMM = v }
            if let v = fields["max_tick_rate"]   { m.maxTickRate = v }
            if let v = fields["jitter"]          { m.jitter = v }
            if let v = fields["burst"]           { m.burst = Int(v) }
            if let v = fields["burst_gap_teeth"] { m.burstGapTeeth = Int(v) }
            overrides[key] = m
        }
        s.materialOverrides = overrides
        return SurfaceFeelSettings.normalized(s)
    }

    func toTuning() -> GestureTuning {
        var t = GestureTuning()
        t.initialThreshold          = speed.swipeThreshold
        t.fastVelocityThreshold     = speed.fastVelocityThreshold
        t.slowVelocityThreshold     = speed.slowVelocityThreshold
        t.speedLogic                = SpeedLogic(rawValue: speed.speedLogic.lowercased()) ?? .simple
        t.appSwitcherStepThreshold  = tuning.appSwitcherStepThreshold
        t.appSwitcherDebounce       = tuning.appSwitcherDebounce
        t.continuousStepThreshold   = tuning.continuousStepThreshold
        t.continuousDebounce        = tuning.continuousDebounce
        t.candidateFrames           = tuning.candidateFrames
        t.pinchSpreadThreshold      = tuning.pinchSpreadThreshold
        t.pinchFrameSpreadThreshold = tuning.pinchFrameSpreadThreshold
        t.swipeCoherenceThreshold   = tuning.swipeCoherenceThreshold
        t.swipeAngleTolerance       = tuning.swipeAngleTolerance
        t.tapHoldDuration           = tuning.tapHoldDuration
        // If a new field was read, use it. Otherwise fall back to the legacy forceClickCornerMargin, which defaults to 0.35.
        t.forceClickMargin.left     = tuning.forceClickMarginLeft != 0.35 ? tuning.forceClickMarginLeft : tuning.forceClickCornerMargin
        t.forceClickMargin.right    = tuning.forceClickMarginRight != 0.35 ? tuning.forceClickMarginRight : tuning.forceClickCornerMargin
        t.forceClickMargin.top      = tuning.forceClickMarginTop != 0.35 ? tuning.forceClickMarginTop : tuning.forceClickCornerMargin
        t.forceClickMargin.bottom   = tuning.forceClickMarginBottom != 0.35 ? tuning.forceClickMarginBottom : tuning.forceClickCornerMargin
        t.edgeMarginEnabled         = tuning.edgeMarginEnabled
        t.edgeMargin.left           = tuning.edgeMarginLeft
        t.edgeMargin.right          = tuning.edgeMarginRight
        t.edgeMargin.top            = tuning.edgeMarginTop
        t.edgeMargin.bottom         = tuning.edgeMarginBottom
        t.clickPressure             = tuning.clickPressure
        t.forcePressure             = tuning.forcePressure
        return t
    }

    func toRules() -> [GestureRule] {
        gestures.compactMap { g in
            guard !g.action.isEmpty, let action = GestureAction(rawValue: g.action) else { return nil }

            let direction: GestureDirection
            if g.type == "click" {
                direction = .click
            } else if g.type == "force_click" {
                direction = .forceClick
            } else if g.type == "hold" {
                direction = .tapHold
            } else {
                guard let d = swiftDirection(g.direction) else { return nil }
                direction = d
            }

            let speed: GestureSpeed = {
                switch g.speed?.lowercased() {
                case "slow": return .slow
                case "fast": return .fast
                default:     return .normal
                }
            }()

            var rule = GestureRule(
                name:      g.name,
                fingers:   g.fingers,
                direction: direction,
                speed:     speed,
                action:    action,
                appPath:   g.appPath,
                appFilter: g.appFilter,
                windowStateFilter: WindowStateFilter(yamlValue: g.windowState) ?? .any,
                modifierFilter:    ModifierFilter(yamlValue: g.modifierFilter) ?? .any,
                reciprocalEnabled: g.reciprocal,
                reciprocalAction:  g.reciprocalAction.flatMap(GestureAction.init(rawValue:)),
                continuous:        g.continuous,
                continuousNegativeAction: g.continuousNegativeAction.flatMap(GestureAction.init(rawValue:)) ?? .doNothing,
                continuousPositiveAction: g.continuousPositiveAction.flatMap(GestureAction.init(rawValue:)) ?? .doNothing,
                continuousEndAction:      g.continuousEndAction.flatMap(GestureAction.init(rawValue:)) ?? .doNothing,
                advancedKeyboard:          (g.advancedKeyboard ?? []).compactMap(KeyboardInputStep.init(token:)),
                continuousNegativeShortcut: KeyboardShortcut(yamlKeyCode: g.continuousNegativeShortcutKeyCode,
                                                             modifiers: g.continuousNegativeShortcutModifiers),
                continuousPositiveShortcut: KeyboardShortcut(yamlKeyCode: g.continuousPositiveShortcutKeyCode,
                                                             modifiers: g.continuousPositiveShortcutModifiers),
                continuousEndShortcut:      KeyboardShortcut(yamlKeyCode: g.continuousEndShortcutKeyCode,
                                                             modifiers: g.continuousEndShortcutModifiers),
                continuousBeginKeyboard:    (g.continuousBeginKeyboard ?? []).compactMap(KeyboardInputStep.init(token:)),
                continuousNegativeKeyboard: (g.continuousNegativeKeyboard ?? []).compactMap(KeyboardInputStep.init(token:)),
                continuousPositiveKeyboard: (g.continuousPositiveKeyboard ?? []).compactMap(KeyboardInputStep.init(token:)),
                continuousEndKeyboard:      (g.continuousEndKeyboard ?? []).compactMap(KeyboardInputStep.init(token:)),
                menuItemPath:      g.menuPath,
                customShortcut:    KeyboardShortcut(yamlKeyCode: g.shortcutKeyCode,
                                                     modifiers: g.shortcutModifiers),
                shortcutName:      g.shortcutName,
                script:            g.script,
                isEnabled:         g.enabled,
                isDraft:           g.draft,
                isKeyboardBinding: g.keyboardBinding,
                triggerShortcut:   KeyboardShortcut(yamlKeyCode: g.triggerShortcutKeyCode,
                                                    modifiers: g.triggerShortcutModifiers)
            )
            rule.hapticPattern = g.haptic.flatMap(HapticPattern.init(rawValue:))
            rule.hapticIntensity = g.hapticIntensity.map { min(max($0, 0), 1) }
            if direction == .forceClick { rule.zone = TrackpadZone(yamlValue: g.zone) ?? .any }
            return GestureRule.migratingLegacyAppFilter(rule)
        }
    }

    // ── Direction helpers ──

    private static func yamlDirection(_ d: GestureDirection) -> String {
        switch d {
        case .swipeLeftRight: return "left_right"
        case .swipeUpDown:    return "up_down"
        case .swipeLeft:  return "left"
        case .swipeRight: return "right"
        case .swipeUp:    return "up"
        case .swipeDown:  return "down"
        case .click:      return "none"
        case .forceClick: return "none"
        case .tapHold:    return "none"
        }
    }

    private func swiftDirection(_ s: String?) -> GestureDirection? {
        switch s?.lowercased().replacingOccurrences(of: "-", with: "_") {
        case "left_right", "leftright", "horizontal", "x": return .swipeLeftRight
        case "up_down", "updown", "vertical", "y":         return .swipeUpDown
        case "left":  return .swipeLeft
        case "right": return .swipeRight
        case "up":    return .swipeUp
        case "down":  return .swipeDown
        default:      return nil
        }
    }
}

// ─────────────────────────────────────────────
// MARK: - YAML Serializer
// ─────────────────────────────────────────────

enum GlideConfigSerializer {

    static func serialize(_ config: GlideConfig) -> String {
        var lines: [String] = [
            "# Glide Configuration",
            "# Generated by Glide — import via Preferences › General › Import Config",
            "#",
            "touchpad:",
            "",
            "  # ── Speed & Velocity ──────────────────────────────",
            "  speed:",
            "    swipe_threshold: \(fmt(config.speed.swipeThreshold))",
            "    fast_velocity_threshold: \(fmt(config.speed.fastVelocityThreshold))",
            "    slow_velocity_threshold: \(fmt(config.speed.slowVelocityThreshold))",
            "    speed_logic: \(config.speed.speedLogic)",
            "",
            "  # ── Preferences ────────────────────────────────────",
            "  preferences:",
            "    window_targeting: \"\(config.preferences.windowTargeting)\"",
            "    haptic_feedback: \(config.preferences.hapticFeedback ? "true" : "false")",
            "    debug_logging: \(config.preferences.debugLogging ? "true" : "false")",
            "    launch_at_login: \(config.preferences.launchAtLogin ? "true" : "false")",
            "    auto_disable_native_gestures: \(config.preferences.autoDisableNativeGestures ? "true" : "false")",
            "",
            "  # ── Haptic patterns (per event) ────────────────────",
            "  haptics:",
        ]
        lines += config.haptics.sorted { $0.key < $1.key }.map { "    \($0.key): \"\($0.value)\"" }
        lines += ["", "  # ── Gesture haptics (kind_fingers → pattern; missing = automatic) ──", "  gesture_haptics:"]
        lines += config.gestureHaptics.sorted { $0.key < $1.key }.map { "    \($0.key): \"\($0.value)\"" }
        lines += ["", "  # ── Haptic intensity 0…1 (events and gesture cells; missing = 0.40) ──", "  haptic_levels:"]
        lines += config.hapticLevels.sorted { $0.key < $1.key }.map { "    \($0.key): \(String(format: "%.2f", $0.value))" }
        lines += [
            "",
            "  # ── Surface feel (FeelMyMac-style trackpad textures) ──",
            "  surface_feel:",
            "    enabled: \(config.surfaceFeel.enabled ? "true" : "false")",
            "    contact_scope: \(config.surfaceFeel.contactScope)",
            "    material: \(config.surfaceFeel.material)",
            "    intensity: \(String(format: "%.2f", config.surfaceFeel.intensity))",
            "    press_size_scaling: \(config.surfaceFeel.pressSizeScaling ? "true" : "false")",
            "    sound_enabled: \(config.surfaceFeel.soundEnabled ? "true" : "false")",
            "    sound_volume: \(String(format: "%.2f", config.surfaceFeel.soundVolume))",
            "    # Roughness scales the relief amplitude; pattern_spacing divides the grain.",
            "    roughness: \(String(format: "%.2f", config.surfaceFeel.roughness))",
            "    pattern_spacing: \(String(format: "%.2f", config.surfaceFeel.patternSpacing))",
            "    # Force floor/ceiling in app units; relief below min_force stays silent.",
            "    min_force: \(String(format: "%.2f", config.surfaceFeel.minForce))",
            "    max_force: \(String(format: "%.2f", config.surfaceFeel.maxForce))",
            "    # 0 = crisp, 1 = soft: lengthens the material-specific transient.",
            "    soft_response: \(String(format: "%.2f", config.surfaceFeel.softResponse))",
            "    audio_profile: \(config.surfaceFeel.audioProfile)",
            "    tone: \(String(format: "%.2f", config.surfaceFeel.tone))",
            "    # Per-material tuning overrides.",
            "    materials:",
        ]
        lines += config.surfaceFeel.materials.sorted { $0.key < $1.key }.map { name, fields in
            let inner = fields.sorted { $0.key < $1.key }
                .map { "\($0.key): \(String(format: "%.3f", $0.value))" }
                .joined(separator: ", ")
            return "      \(name): { \(inner) }"
        }
        lines += [
            "",
            "  # ── App Switcher (hold + swipe to browse, release to confirm) ──",
            "  app_switcher:",
            "    enabled: \(config.appSwitcher.enabled ? "true" : "false")",
            "    style: \(config.appSwitcher.style)",
            "    fingers: \(config.appSwitcher.fingers)",
            "    skip_windowless_finder: \(config.appSwitcher.skipWindowlessFinder ? "true" : "false")",
            "    restore_minimized_on_commit: \(config.appSwitcher.restoreMinimizedOnCommit ? "true" : "false")",
            "    animations_enabled: \(config.appSwitcher.animationsEnabled ? "true" : "false")",
            "",
            "  # ── TrackPoint (pointing stick on trackpad) ──",
            "  trackpoint:",
            "    enabled: \(config.trackPoint.enabled ? "true" : "false")",
            "    activation_mode: \(config.trackPoint.activationMode)",
            "    zone: \(config.trackPoint.zone)",
            "    zone_size: \(fmt(config.trackPoint.zoneSize))",
            "    activation_delay: \(String(format: "%.2f", config.trackPoint.activationDelay))",
            "    activation_movement: \(fmt(config.trackPoint.activationMovement))",
            "    # Gap allowed between the two taps of double_tap_hold.",
            "    double_tap_window: \(String(format: "%.2f", config.trackPoint.doubleTapWindow))",
            "    dead_zone: \(fmt(config.trackPoint.deadZone))",
            "    push_range: \(fmt(config.trackPoint.pushRange))",
            "    max_speed: \(String(format: "%.0f", config.trackPoint.maxSpeed))",
            "    acceleration: \(String(format: "%.2f", config.trackPoint.acceleration))",
            "    haptic_feedback: \(config.trackPoint.hapticFeedback ? "true" : "false")",
            "    # Rest a second finger anywhere on the pad to scroll with the stick.",
            "    scroll_enabled: \(config.trackPoint.scrollEnabled ? "true" : "false")",
            "    scroll_speed: \(String(format: "%.0f", config.trackPoint.scrollSpeed))",
            "    invert_scroll: \(config.trackPoint.invertScroll ? "true" : "false")",
            "    # Eases finger tremor out of the push. Seconds; 0 disables.",
            "    smoothing: \(String(format: "%.3f", config.trackPoint.smoothing))",
            "",
            "  # ── Edge Controls ──────────────────────────────────",
            "  edge_controls:",
            "    enabled: \(config.edgeControls.enabled ? "true" : "false")",
            "    top_edge: \(config.edgeControls.topEdge)",
            "    bottom_edge: \(config.edgeControls.bottomEdge)",
            "    left_edge: \(config.edgeControls.leftEdge)",
            "    right_edge: \(config.edgeControls.rightEdge)",
            "    split_top: \(config.edgeControls.splitTop ? "true" : "false")",
            "    split_bottom: \(config.edgeControls.splitBottom ? "true" : "false")",
            "    split_left: \(config.edgeControls.splitLeft ? "true" : "false")",
            "    split_right: \(config.edgeControls.splitRight ? "true" : "false")",
            "    top_edge_secondary: \(config.edgeControls.topEdgeSecondary)",
            "    bottom_edge_secondary: \(config.edgeControls.bottomEdgeSecondary)",
            "    left_edge_secondary: \(config.edgeControls.leftEdgeSecondary)",
            "    right_edge_secondary: \(config.edgeControls.rightEdgeSecondary)",
            "    margin_mm: \(String(format: "%.1f", config.edgeControls.marginMm))",
            "    # Travel along an edge required before a gesture commits. Raise to",
            "    # make accidental triggers less likely.",
            "    activation_travel_mm: \(String(format: "%.1f", config.edgeControls.activationTravelMm))",
            "    # Points of scroll per millimetre of travel, for edges set to `scroll`.",
            "    scroll_speed: \(String(format: "%.1f", config.edgeControls.scrollSpeed))",
            "    invert_scroll: \(config.edgeControls.invertScroll ? "true" : "false")",
            "    scroll_momentum: \(config.edgeControls.scrollMomentum ? "true" : "false")",
            "",
            "  # ── Tuning ─────────────────────────────────────────",
            "  tuning:",
            "    app_switcher_step_threshold: \(fmt(config.tuning.appSwitcherStepThreshold))",
            "    app_switcher_debounce: \(String(format: "%.2f", config.tuning.appSwitcherDebounce))",
            "    continuous_step_threshold: \(fmt(config.tuning.continuousStepThreshold))",
            "    continuous_debounce: \(String(format: "%.2f", config.tuning.continuousDebounce))",
            "    candidate_frames: \(config.tuning.candidateFrames)",
            "    pinch_spread_threshold: \(fmt(config.tuning.pinchSpreadThreshold))",
            "    pinch_frame_spread_threshold: \(fmt(config.tuning.pinchFrameSpreadThreshold))",
            "    swipe_coherence_threshold: \(fmt(config.tuning.swipeCoherenceThreshold))",
            "    swipe_angle_tolerance: \(String(format: "%.1f", config.tuning.swipeAngleTolerance))",
            "    tap_hold_duration: \(String(format: "%.2f", config.tuning.tapHoldDuration))",
            "    force_click_margin:",
            "      left: \(fmt(config.tuning.forceClickMarginLeft))",
            "      right: \(fmt(config.tuning.forceClickMarginRight))",
            "      top: \(fmt(config.tuning.forceClickMarginTop))",
            "      bottom: \(fmt(config.tuning.forceClickMarginBottom))",
            "",
            "    edge_margin:",
            "      enabled: \(config.tuning.edgeMarginEnabled ? "true" : "false")",
            "      left: \(fmt(config.tuning.edgeMarginLeft))",
            "      right: \(fmt(config.tuning.edgeMarginRight))",
            "      top: \(fmt(config.tuning.edgeMarginTop))",
            "      bottom: \(fmt(config.tuning.edgeMarginBottom))",
            "",
            "    # Pressure: click 0 = native (fires on the physical click); force 1.0 = native (deep press).",
            "    click_pressure:",
            "      3: \(fmt(config.tuning.clickPressure[0]))",
            "      4: \(fmt(config.tuning.clickPressure[1]))",
            "      5: \(fmt(config.tuning.clickPressure[2]))",
            "    force_pressure:",
            "      3: \(fmt(config.tuning.forcePressure[0]))",
            "      4: \(fmt(config.tuning.forcePressure[1]))",
            "      5: \(fmt(config.tuning.forcePressure[2]))",
            "",
            "  # ── Gestures ────────────────────────────────────────",
            "  gestures:",
        ]

        let grouped = Dictionary(grouping: config.gestures) { $0.fingers }
        for fingers in grouped.keys.sorted() {
            let bar = String(repeating: "#", count: 49)
            lines += [
                "",
                "    \(bar)",
                "    # 🔹 \("\(fingers)-FINGER GESTURES")",
                "    \(bar)",
            ]
            for g in grouped[fingers]! {
                lines += serializeGesture(g)
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func serializeGesture(_ g: GlideConfig.Gesture) -> [String] {
        var lines: [String] = [""]
        let comment = "\(g.fingers)-finger \(g.type)\(g.direction.map { " \($0)" } ?? "")\(g.speed.map { " (\($0))" } ?? "") → \(g.action)"
        lines.append("    # \(comment)")
        lines.append("    - type: \(g.type)")
        if let n = g.name, !n.isEmpty { lines.append("      name: \"\(escape(n))\"") }
        if let d = g.direction { lines.append("      direction: \(d)") }
        lines.append("      fingers: \(g.fingers)")
        if let s = g.speed { lines.append("      speed: \(s)") }
        lines.append("      enabled: \(g.enabled ? "true" : "false")")
        if g.draft { lines.append("      draft: true") }
        if g.keyboardBinding {
            lines.append("      keyboard_binding: true")
            if let code = g.triggerShortcutKeyCode {
                lines.append("      trigger_shortcut_key_code: \(code)")
                if let mods = g.triggerShortcutModifiers, !mods.isEmpty {
                    lines.append("      trigger_shortcut_modifiers:")
                    for mod in mods { lines.append("        - \(mod)") }
                }
            }
        }
        lines.append("      action: \"\(escape(g.action))\"")
        if let h = g.haptic { lines.append("      haptic: \"\(h)\"") }
        if let hi = g.hapticIntensity { lines.append("      haptic_intensity: \(String(format: "%.2f", hi))") }
        if let ws = g.windowState { lines.append("      window_state: \(ws)") }
        if let mf = g.modifierFilter { lines.append("      modifier_filter: \(mf)") }
        if let z = g.zone { lines.append("      zone: \(z)") }
        lines.append("      app_filter: \(g.appFilter.map { "\"\($0)\"" } ?? "null")")
        if g.type == "swipe" || g.appPath != nil {
            lines.append("      app_path: \(g.appPath.map { "\"\(escape($0))\"" } ?? "null")")
            lines.append("      reciprocal: \(g.reciprocal ? "true" : "false")")
            if let ra = g.reciprocalAction {
                lines.append("      reciprocal_action: \"\(escape(ra))\"")
            }
            if g.type == "swipe" {
                lines.append("      continuous: \(g.continuous ? "true" : "false")")
                appendStringList(g.continuousBeginKeyboard, key: "continuous_begin_keyboard", to: &lines)
                if let action = g.continuousNegativeAction {
                    lines.append("      continuous_update_negative_action: \"\(escape(action))\"")
                }
                if let action = g.continuousPositiveAction {
                    lines.append("      continuous_update_positive_action: \"\(escape(action))\"")
                }
                if let action = g.continuousEndAction {
                    lines.append("      continuous_end_action: \"\(escape(action))\"")
                }
                if g.continuousNegativeAction == GestureAction.advancedKeyboard.rawValue {
                    appendStringList(g.continuousNegativeKeyboard, key: "continuous_update_negative_keyboard", to: &lines)
                }
                if g.continuousPositiveAction == GestureAction.advancedKeyboard.rawValue {
                    appendStringList(g.continuousPositiveKeyboard, key: "continuous_update_positive_keyboard", to: &lines)
                }
                if g.continuousEndAction == GestureAction.advancedKeyboard.rawValue {
                    appendStringList(g.continuousEndKeyboard, key: "continuous_end_keyboard", to: &lines)
                }
            }
        }
        if g.action == GestureAction.customMenuItem.rawValue, let path = g.menuPath, !path.isEmpty {
            lines.append("      menu_path:")
            for segment in path {
                lines.append("        - \"\(escape(segment))\"")
            }
        }
        if g.action == GestureAction.customShortcut.rawValue, let code = g.shortcutKeyCode {
            lines.append("      shortcut_key_code: \(code)")
            if let mods = g.shortcutModifiers, !mods.isEmpty {
                lines.append("      shortcut_modifiers:")
                for mod in mods {
                    lines.append("        - \(mod)")
                }
            }
        }
        if g.action == GestureAction.advancedKeyboard.rawValue {
            appendStringList(g.advancedKeyboard, key: "advanced_keyboard", to: &lines)
        }
        if g.action == GestureAction.runShortcut.rawValue, let name = g.shortcutName, !name.isEmpty {
            lines.append("      shortcut_name: \"\(escape(name))\"")
        }
        if (g.action == GestureAction.runShellCommand.rawValue || g.action == GestureAction.runAppleScript.rawValue),
           let script = g.script, !script.isEmpty {
            lines.append("      script: \"\(escape(script))\"")
        }
        if g.continuousNegativeAction == GestureAction.customShortcut.rawValue {
            appendShortcut(g.continuousNegativeShortcutKeyCode, modifiers: g.continuousNegativeShortcutModifiers,
                           keyPrefix: "continuous_update_negative", to: &lines)
        }
        if g.continuousPositiveAction == GestureAction.customShortcut.rawValue {
            appendShortcut(g.continuousPositiveShortcutKeyCode, modifiers: g.continuousPositiveShortcutModifiers,
                           keyPrefix: "continuous_update_positive", to: &lines)
        }
        if g.continuousEndAction == GestureAction.customShortcut.rawValue {
            appendShortcut(g.continuousEndShortcutKeyCode, modifiers: g.continuousEndShortcutModifiers,
                           keyPrefix: "continuous_end", to: &lines)
        }
        return lines
    }

    private static func fmt(_ v: Float) -> String { String(format: "%.3f", v) }

    private static func appendStringList(_ values: [String]?, key: String, to lines: inout [String]) {
        guard let values, !values.isEmpty else { return }
        lines.append("      \(key):")
        for value in values {
            lines.append("        - \"\(escape(value))\"")
        }
    }

    private static func appendShortcut(_ keyCode: Int?, modifiers: [String]?, keyPrefix: String, to lines: inout [String]) {
        guard let keyCode else { return }
        lines.append("      \(keyPrefix)_shortcut_key_code: \(keyCode)")
        if let modifiers, !modifiers.isEmpty {
            lines.append("      \(keyPrefix)_shortcut_modifiers:")
            for modifier in modifiers {
                lines.append("        - \(modifier)")
            }
        }
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
         .replacingOccurrences(of: "\n", with: "\\n")
    }
}

// ─────────────────────────────────────────────
// MARK: - YAML Parser
// ─────────────────────────────────────────────

enum GlideConfigParser {

    static func parse(yaml: String) -> GlideConfig? {
        let lines = yaml.components(separatedBy: "\n")
        var cfg = GlideConfig()
        var i = 0

        guard scanToKey("touchpad", in: lines, from: &i) else { return nil }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (indent, key, _) = tokenize(line)
            if indent == 0 && key != nil && key != "touchpad" { break }
            switch key {
            case "speed":       i += 1; parseSpeed(lines, from: &i, parentIndent: indent, into: &cfg.speed)
            case "preferences":  i += 1; parsePreferences(lines, from: &i, parentIndent: indent, into: &cfg.preferences)
            case "haptics":     i += 1; parseHaptics(lines, from: &i, parentIndent: indent, into: &cfg.haptics)
            case "gesture_haptics": i += 1; parseHaptics(lines, from: &i, parentIndent: indent, into: &cfg.gestureHaptics)
            case "haptic_levels":
                i += 1
                var raw: [String: String] = [:]
                parseHaptics(lines, from: &i, parentIndent: indent, into: &raw)
                cfg.hapticLevels = raw.compactMapValues(Double.init)
            case "surface_feel", "surfacefeel":
                i += 1; parseSurfaceFeel(lines, from: &i, parentIndent: indent, into: &cfg.surfaceFeel)
            case "app_switcher": i += 1; parseAppSwitcher(lines, from: &i, parentIndent: indent, into: &cfg.appSwitcher)
            case "trackpoint":   i += 1; parseTrackPoint(lines, from: &i, parentIndent: indent, into: &cfg.trackPoint)
            case "edge_controls", "edgecontrols": i += 1; parseEdgeControls(lines, from: &i, parentIndent: indent, into: &cfg.edgeControls)
            case "tuning":       i += 1; parseTuning(lines, from: &i, parentIndent: indent, into: &cfg.tuning)
            case "gestures":    i += 1; parseGestures(lines, from: &i, parentIndent: indent, into: &cfg.gestures)
            default:            i += 1
            }
        }
        return cfg
    }

    private static func parseSpeed(_ lines: [String], from i: inout Int, parentIndent: Int, into speed: inout GlideConfig.Speed) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "swipe_threshold":          speed.swipeThreshold         = floatVal(val) ?? speed.swipeThreshold
            case "fast_velocity_threshold":  speed.fastVelocityThreshold  = floatVal(val) ?? speed.fastVelocityThreshold
            case "slow_velocity_threshold":  speed.slowVelocityThreshold  = floatVal(val) ?? speed.slowVelocityThreshold
            case "speed_logic":              speed.speedLogic             = stringVal(val) ?? speed.speedLogic
            default: break  // includes retired speed_sample_count from old exports
            }
            i += 1
        }
    }

    private static func parsePreferences(_ lines: [String], from i: inout Int, parentIndent: Int, into prefs: inout GlideConfig.Preferences) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "window_targeting": prefs.windowTargeting = stringVal(val) ?? prefs.windowTargeting
            case "haptic_feedback":  prefs.hapticFeedback  = boolVal(val)   ?? prefs.hapticFeedback
            case "debug_logging":    prefs.debugLogging    = boolVal(val)   ?? prefs.debugLogging
            case "launch_at_login":  prefs.launchAtLogin   = boolVal(val)   ?? prefs.launchAtLogin
            case "auto_disable_native_gestures": prefs.autoDisableNativeGestures = boolVal(val) ?? prefs.autoDisableNativeGestures
            default: break
            }
            i += 1
        }
    }

    private static func parseHaptics(_ lines: [String], from i: inout Int, parentIndent: Int, into haptics: inout [String: String]) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            if let k = key, let v = stringVal(val) { haptics[k] = v }
            i += 1
        }
    }

    private static func parseSurfaceFeel(_ lines: [String], from i: inout Int, parentIndent: Int, into sf: inout GlideConfig.SurfaceFeel) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            // Note: the materials sub-parser leaves `i` on the first
            // unconsumed line, so that case must not advance it again.
            switch key {
            case "enabled":            sf.enabled          = boolVal(val)   ?? sf.enabled;          i += 1
            case "contact_scope", "scope": sf.contactScope = stringVal(val) ?? sf.contactScope;    i += 1
            case "material":           sf.material         = stringVal(val) ?? sf.material;         i += 1
            case "intensity":          sf.intensity        = doubleVal(val) ?? sf.intensity;       i += 1
            case "press_size_scaling": sf.pressSizeScaling = boolVal(val)   ?? sf.pressSizeScaling; i += 1
            case "sound_enabled":      sf.soundEnabled     = boolVal(val)   ?? sf.soundEnabled;     i += 1
            case "sound_volume":       sf.soundVolume      = doubleVal(val) ?? sf.soundVolume;      i += 1
            case "roughness":          sf.roughness        = doubleVal(val) ?? sf.roughness;        i += 1
            case "pattern_spacing":    sf.patternSpacing   = doubleVal(val) ?? sf.patternSpacing;   i += 1
            case "min_force":          sf.minForce         = doubleVal(val) ?? sf.minForce;         i += 1
            case "max_force":          sf.maxForce         = doubleVal(val) ?? sf.maxForce;         i += 1
            case "soft_response":      sf.softResponse     = doubleVal(val) ?? sf.softResponse;     i += 1
            case "audio_profile":      sf.audioProfile     = stringVal(val) ?? sf.audioProfile;     i += 1
            case "tone":               sf.tone             = doubleVal(val) ?? sf.tone;             i += 1
            case "materials":
                i += 1
                parseSurfaceFeelMaterials(lines, from: &i, parentIndent: ind, into: &sf.materials)
            default: i += 1
            }
        }
    }

    private static func parseSurfaceFeelMaterials(_ lines: [String], from i: inout Int, parentIndent: Int, into materials: inout [String: [String: Double]]) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            guard let name = key else { i += 1; continue }
            if let v = val, v.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
                // Inline form:  felt: { tooth_mm: 2.5, max_tick_rate: 24 }
                materials[name] = parseInlineDoubleMap(v)
            } else {
                // Block form:
                //   felt:
                //     tooth_mm: 2.5
                var fields: [String: Double] = [:]
                i += 1
                while i < lines.count {
                    let sub = lines[i]
                    let subTrimmed = sub.trimmingCharacters(in: .whitespaces)
                    if subTrimmed.isEmpty || subTrimmed.hasPrefix("#") { i += 1; continue }
                    let (subInd, subKey, subVal) = tokenize(sub)
                    if subInd <= ind { break }
                    if let sk = subKey, let dv = doubleVal(subVal) {
                        fields[sk] = dv
                    }
                    i += 1
                }
                if !fields.isEmpty { materials[name] = fields }
                continue
            }
            i += 1
        }
    }

    /// Parses `{ k: v, k: v }` into string → double. Defensive: anything that
    /// doesn't look like a number is skipped.
    private static func parseInlineDoubleMap(_ text: String) -> [String: Double] {
        var out: [String: Double] = [:]
        var t = text.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("{"), t.hasSuffix("}") else { return out }
        t.removeFirst()
        t.removeLast()
        for pair in t.split(separator: ",") {
            let kv = pair.split(separator: ":", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let k = kv[0].trimmingCharacters(in: .whitespaces).lowercased()
            let v = kv[1].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if let d = Double(v) { out[k] = d }
        }
        return out
    }

    private static func parseAppSwitcher(_ lines: [String], from i: inout Int, parentIndent: Int, into switcher: inout GlideConfig.AppSwitcher) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "enabled": switcher.enabled = boolVal(val) ?? switcher.enabled
            case "style": switcher.style = stringVal(val) ?? switcher.style
            case "fingers": switcher.fingers = intVal(val) ?? switcher.fingers
            case "skip_windowless_finder": switcher.skipWindowlessFinder = boolVal(val) ?? switcher.skipWindowlessFinder
            case "restore_minimized_on_commit": switcher.restoreMinimizedOnCommit = boolVal(val) ?? switcher.restoreMinimizedOnCommit
            case "animations_enabled": switcher.animationsEnabled = boolVal(val) ?? switcher.animationsEnabled
            default: break
            }
            i += 1
        }
    }

    private static func parseTrackPoint(_ lines: [String], from i: inout Int, parentIndent: Int, into point: inout GlideConfig.TrackPoint) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "enabled":             point.enabled            = boolVal(val)   ?? point.enabled
            case "activation_mode":     point.activationMode     = stringVal(val) ?? point.activationMode
            case "zone":                point.zone               = stringVal(val) ?? point.zone
            case "zone_size":           point.zoneSize           = floatVal(val)  ?? point.zoneSize
            case "activation_delay":    point.activationDelay    = doubleVal(val) ?? point.activationDelay
            case "activation_movement": point.activationMovement = floatVal(val)  ?? point.activationMovement
            case "double_tap_window":   point.doubleTapWindow    = doubleVal(val) ?? point.doubleTapWindow
            case "dead_zone":           point.deadZone           = floatVal(val)  ?? point.deadZone
            case "push_range":          point.pushRange          = floatVal(val)  ?? point.pushRange
            case "max_speed":           point.maxSpeed           = floatVal(val)  ?? point.maxSpeed
            case "acceleration":        point.acceleration       = floatVal(val)  ?? point.acceleration
            case "haptic_feedback":     point.hapticFeedback     = boolVal(val)   ?? point.hapticFeedback
            case "scroll_enabled":      point.scrollEnabled      = boolVal(val)   ?? point.scrollEnabled
            case "scroll_speed":        point.scrollSpeed        = floatVal(val)  ?? point.scrollSpeed
            case "invert_scroll":       point.invertScroll       = boolVal(val)   ?? point.invertScroll
            case "smoothing":           point.smoothing          = floatVal(val)  ?? point.smoothing
            default: break
            }
            i += 1
        }
    }

    private static func parseEdgeControls(_ lines: [String], from i: inout Int, parentIndent: Int, into edge: inout GlideConfig.EdgeControls) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "enabled":     edge.enabled    = boolVal(val)   ?? edge.enabled
            case "top_edge":    edge.topEdge    = stringVal(val) ?? edge.topEdge
            case "bottom_edge": edge.bottomEdge = stringVal(val) ?? edge.bottomEdge
            case "left_edge":   edge.leftEdge   = stringVal(val) ?? edge.leftEdge
            case "right_edge":   edge.rightEdge    = stringVal(val) ?? edge.rightEdge
            case "split_top":    edge.splitTop     = boolVal(val)   ?? edge.splitTop
            case "split_bottom": edge.splitBottom  = boolVal(val)   ?? edge.splitBottom
            case "split_left":   edge.splitLeft    = boolVal(val)   ?? edge.splitLeft
            case "split_right":  edge.splitRight   = boolVal(val)   ?? edge.splitRight
            case "top_edge_secondary": edge.topEdgeSecondary = stringVal(val) ?? edge.topEdgeSecondary
            case "bottom_edge_secondary": edge.bottomEdgeSecondary = stringVal(val) ?? edge.bottomEdgeSecondary
            case "left_edge_secondary": edge.leftEdgeSecondary = stringVal(val) ?? edge.leftEdgeSecondary
            case "right_edge_secondary": edge.rightEdgeSecondary = stringVal(val) ?? edge.rightEdgeSecondary
            case "margin_mm":    edge.marginMm     = doubleVal(val) ?? edge.marginMm
            case "activation_travel_mm": edge.activationTravelMm = doubleVal(val) ?? edge.activationTravelMm
            case "scroll_speed": edge.scrollSpeed  = doubleVal(val) ?? edge.scrollSpeed
            case "invert_scroll": edge.invertScroll = boolVal(val)  ?? edge.invertScroll
            case "scroll_momentum": edge.scrollMomentum = boolVal(val) ?? edge.scrollMomentum
            default: break
            }
            i += 1
        }
    }

    private static func parseTuning(_ lines: [String], from i: inout Int, parentIndent: Int, into tuning: inout GlideConfig.Tuning) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "app_switcher_step_threshold":  tuning.appSwitcherStepThreshold  = floatVal(val)  ?? tuning.appSwitcherStepThreshold
            case "app_switcher_debounce":        tuning.appSwitcherDebounce       = doubleVal(val) ?? tuning.appSwitcherDebounce
            case "continuous_step_threshold":     tuning.continuousStepThreshold   = floatVal(val)  ?? tuning.continuousStepThreshold
            case "continuous_debounce":           tuning.continuousDebounce        = doubleVal(val) ?? tuning.continuousDebounce
            case "candidate_frames":             tuning.candidateFrames           = intVal(val)    ?? tuning.candidateFrames
            case "pinch_spread_threshold":       tuning.pinchSpreadThreshold      = floatVal(val)  ?? tuning.pinchSpreadThreshold
            case "pinch_frame_spread_threshold": tuning.pinchFrameSpreadThreshold = floatVal(val)  ?? tuning.pinchFrameSpreadThreshold
            case "swipe_coherence_threshold":    tuning.swipeCoherenceThreshold   = floatVal(val)  ?? tuning.swipeCoherenceThreshold
            case "swipe_angle_tolerance":        tuning.swipeAngleTolerance       = floatVal(val)  ?? tuning.swipeAngleTolerance
            case "tap_hold_duration":            tuning.tapHoldDuration           = doubleVal(val) ?? tuning.tapHoldDuration
            case "force_click_corner_margin":    tuning.forceClickCornerMargin    = floatVal(val)  ?? tuning.forceClickCornerMargin
            case "force_click_margin":
                let marginIndent = ind
                i += 1
                parseForceClickMargin(lines, from: &i, parentIndent: marginIndent, into: &tuning)
                continue
            case "edge_margin":
                let marginIndent = ind
                i += 1
                parseEdgeMargin(lines, from: &i, parentIndent: marginIndent, into: &tuning)
                continue
            case "click_pressure", "force_pressure":
                let blockIndent = ind
                i += 1
                if key == "click_pressure" {
                    parsePressure(lines, from: &i, parentIndent: blockIndent, into: &tuning.clickPressure)
                } else {
                    parsePressure(lines, from: &i, parentIndent: blockIndent, into: &tuning.forcePressure)
                }
                continue
            default: break
            }
            i += 1
        }
    }

    /// Parses `3: 0.5` / `4: 0.5` / `5: 0.5` into slots 0…2.
    private static func parsePressure(_ lines: [String], from i: inout Int, parentIndent: Int, into values: inout [Float]) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            if let key, let fingers = Int(key), (3...5).contains(fingers),
               let v = floatVal(val), values.indices.contains(fingers - 3) {
                values[fingers - 3] = v
            }
            i += 1
        }
    }

    private static func parseForceClickMargin(_ lines: [String], from i: inout Int, parentIndent: Int, into tuning: inout GlideConfig.Tuning) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "left":    tuning.forceClickMarginLeft    = floatVal(val) ?? tuning.forceClickMarginLeft
            case "right":   tuning.forceClickMarginRight   = floatVal(val) ?? tuning.forceClickMarginRight
            case "top":     tuning.forceClickMarginTop     = floatVal(val) ?? tuning.forceClickMarginTop
            case "bottom":  tuning.forceClickMarginBottom  = floatVal(val) ?? tuning.forceClickMarginBottom
            default: break
            }
            i += 1
        }
    }

    private static func parseEdgeMargin(_ lines: [String], from i: inout Int, parentIndent: Int, into tuning: inout GlideConfig.Tuning) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            let (ind, key, val) = tokenize(line)
            if ind <= parentIndent { return }
            switch key {
            case "enabled": tuning.edgeMarginEnabled = boolVal(val)  ?? tuning.edgeMarginEnabled
            case "left":    tuning.edgeMarginLeft    = floatVal(val) ?? tuning.edgeMarginLeft
            case "right":   tuning.edgeMarginRight   = floatVal(val) ?? tuning.edgeMarginRight
            case "top":     tuning.edgeMarginTop     = floatVal(val) ?? tuning.edgeMarginTop
            case "bottom":  tuning.edgeMarginBottom  = floatVal(val) ?? tuning.edgeMarginBottom
            default: break
            }
            i += 1
        }
    }

    private static func parseGestures(_ lines: [String], from i: inout Int, parentIndent: Int, into gestures: inout [GlideConfig.Gesture]) {
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            
            let ind = leadingSpaces(line)
            if ind <= parentIndent { return }
            
            if trimmed.hasPrefix("-") {
                let g = parseGestureBlock(lines, from: &i, blockIndent: ind)
                if !g.type.isEmpty && !g.action.isEmpty { gestures.append(g) }
                continue
            }
            i += 1
        }
    }

    private static func parseStringList(_ lines: [String], from i: inout Int, parentIndent: Int) -> [String]? {
        var items: [String] = []
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { i += 1; continue }
            let ind = leadingSpaces(lines[i])
            if ind <= parentIndent { break }
            if line.hasPrefix("-") {
                let item = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if let s = stringVal(String(item)) { items.append(s) }
                i += 1
                continue
            }
            break
        }
        return items.isEmpty ? nil : items
    }

    private static func parseGestureBlock(_ lines: [String], from i: inout Int, blockIndent: Int) -> GlideConfig.Gesture {
        var g = GlideConfig.Gesture(type: "", direction: nil, fingers: 3,
                                    speed: nil, action: "", appFilter: nil, windowState: nil,
                                    modifierFilter: nil, appPath: nil, menuPath: nil,
                                    shortcutKeyCode: nil, shortcutModifiers: nil,
                                    advancedKeyboard: nil,
                                    reciprocal: true, continuous: false,
                                    continuousNegativeAction: nil,
                                    continuousPositiveAction: nil,
                                    continuousEndAction: nil,
                                    continuousNegativeShortcutKeyCode: nil,
                                    continuousNegativeShortcutModifiers: nil,
                                    continuousPositiveShortcutKeyCode: nil,
                                    continuousPositiveShortcutModifiers: nil,
                                    continuousEndShortcutKeyCode: nil,
                                    continuousEndShortcutModifiers: nil,
                                    continuousBeginKeyboard: nil,
                                    continuousNegativeKeyboard: nil,
                                    continuousPositiveKeyboard: nil,
                                    continuousEndKeyboard: nil,
                                    draft: false)
        let firstLine = lines[i].trimmingCharacters(in: .whitespaces).dropFirst()
        if let colon = firstLine.firstIndex(of: ":") {
            let k = String(firstLine[..<colon]).trimmingCharacters(in: .whitespaces)
            let v = String(firstLine[firstLine.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if k == "type" { g.type = v }
        }
        i += 1
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { i += 1; continue }
            
            let ind = leadingSpaces(line)
            if ind <= blockIndent { return g }
            
            let (_, key, val) = tokenize(line)
            switch key {
            case "type":       g.type      = val ?? g.type
            case "name":       g.name      = stringVal(val)
            case "direction":  g.direction = val
            case "fingers":    g.fingers   = intVal(val) ?? g.fingers
            case "speed":      g.speed     = val
            case "action":     g.action    = mapActionSynonym(stringVal(val) ?? g.action)
            case "app_filter":    g.appFilter    = nullableStringVal(val)
            case "window_state":    g.windowState    = nullableStringVal(val)
            case "modifier_filter": g.modifierFilter = nullableStringVal(val)
            case "zone":            g.zone           = nullableStringVal(val)
            case "app_path":        g.appPath        = nullableStringVal(val)
            case "menu_path":
                let menuIndent = ind
                i += 1
                g.menuPath = parseStringList(lines, from: &i, parentIndent: menuIndent)
                continue
            case "shortcut_key_code": g.shortcutKeyCode = intVal(val)
            case "shortcut_name":     g.shortcutName    = stringVal(val)
            case "script":            g.script          = stringVal(val)
            case "haptic":            g.haptic          = stringVal(val)
            case "haptic_intensity":  g.hapticIntensity = doubleVal(val)
            case "shortcut_modifiers":
                let modIndent = ind
                i += 1
                g.shortcutModifiers = parseStringList(lines, from: &i, parentIndent: modIndent)
                continue
            case "advanced_keyboard":
                let listIndent = ind
                i += 1
                g.advancedKeyboard = parseStringList(lines, from: &i, parentIndent: listIndent)
                continue
            case "reciprocal": g.reciprocal = boolVal(val) ?? g.reciprocal
            case "reciprocal_action": g.reciprocalAction = stringVal(val).map(mapActionSynonym)
            case "continuous": g.continuous = boolVal(val) ?? g.continuous
            case "continuous_update_negative_action": g.continuousNegativeAction = stringVal(val).map(mapActionSynonym)
            case "continuous_update_positive_action": g.continuousPositiveAction = stringVal(val).map(mapActionSynonym)
            case "continuous_end_action":             g.continuousEndAction      = stringVal(val).map(mapActionSynonym)
            case "continuous_update_negative_shortcut_key_code": g.continuousNegativeShortcutKeyCode = intVal(val)
            case "continuous_update_positive_shortcut_key_code": g.continuousPositiveShortcutKeyCode = intVal(val)
            case "continuous_end_shortcut_key_code":             g.continuousEndShortcutKeyCode      = intVal(val)
            case "continuous_update_negative_shortcut_modifiers":
                let modIndent = ind
                i += 1
                g.continuousNegativeShortcutModifiers = parseStringList(lines, from: &i, parentIndent: modIndent)
                continue
            case "continuous_update_positive_shortcut_modifiers":
                let modIndent = ind
                i += 1
                g.continuousPositiveShortcutModifiers = parseStringList(lines, from: &i, parentIndent: modIndent)
                continue
            case "continuous_end_shortcut_modifiers":
                let modIndent = ind
                i += 1
                g.continuousEndShortcutModifiers = parseStringList(lines, from: &i, parentIndent: modIndent)
                continue
            case "continuous_begin_keyboard":
                let listIndent = ind
                i += 1
                g.continuousBeginKeyboard = parseStringList(lines, from: &i, parentIndent: listIndent)
                continue
            case "continuous_update_negative_keyboard":
                let listIndent = ind
                i += 1
                g.continuousNegativeKeyboard = parseStringList(lines, from: &i, parentIndent: listIndent)
                continue
            case "continuous_update_positive_keyboard":
                let listIndent = ind
                i += 1
                g.continuousPositiveKeyboard = parseStringList(lines, from: &i, parentIndent: listIndent)
                continue
            case "continuous_end_keyboard":
                let listIndent = ind
                i += 1
                g.continuousEndKeyboard = parseStringList(lines, from: &i, parentIndent: listIndent)
                continue
            case "enabled":         g.enabled         = boolVal(val) ?? g.enabled
            case "draft":           g.draft           = boolVal(val) ?? g.draft
            case "keyboard_binding": g.keyboardBinding = boolVal(val) ?? g.keyboardBinding
            case "trigger_shortcut_key_code": g.triggerShortcutKeyCode = intVal(val)
            case "trigger_shortcut_modifiers":
                let modIndent = ind
                i += 1
                g.triggerShortcutModifiers = parseStringList(lines, from: &i, parentIndent: modIndent)
                continue
            default: break
            }
            i += 1
        }
        return g
    }

    // ── Low-level tokenizer ──

    private static func tokenize(_ raw: String) -> (Int, String?, String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return (0, nil, nil) }
        let indent = leadingSpaces(raw)
        guard let colon = trimmed.firstIndex(of: ":") else { return (indent, nil, nil) }
        let key  = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
        let rest = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        return (indent, key, rest.isEmpty ? nil : rest)
    }

    private static func leadingSpaces(_ s: String) -> Int { s.prefix(while: { $0 == " " }).count }

    @discardableResult
    private static func scanToKey(_ key: String, in lines: [String], from i: inout Int) -> Bool {
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("\(key):") || t == key { return true }
            i += 1
        }
        return false
    }

    // ── Value converters ──

    private static func floatVal(_ s: String?) -> Float?    { s.flatMap { Float($0) } }
    private static func doubleVal(_ s: String?) -> Double?  { s.flatMap { Double($0) } }
    private static func intVal(_ s: String?) -> Int?        { s.flatMap { Int($0) } }

    private static func boolVal(_ s: String?) -> Bool? {
        switch s?.lowercased() {
        case "true", "yes", "1": return true
        case "false", "no", "0": return false
        default: return nil
        }
    }

    private static func stringVal(_ s: String?) -> String? {
        guard let s else { return nil }
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            return unescapeQuotedString(String(s.dropFirst().dropLast()))
        }
        return s
    }

    private static func unescapeQuotedString(_ s: String) -> String {
        var result = ""
        var escaping = false
        for ch in s {
            if escaping {
                result.append(ch == "n" ? "\n" : ch)
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else {
                result.append(ch)
            }
        }
        if escaping { result.append("\\") }
        return result
    }

    private static func nullableStringVal(_ s: String?) -> String? {
        guard let s, s.lowercased() != "null", s != "~" else { return nil }
        return stringVal(s)
    }

    private static func mapActionSynonym(_ s: String) -> String {
        switch s.lowercased() {
        case "launch app":           return "Open App…"
        case "open spotlight":       return "Spotlight"
        case "screenshot selection":       return "Screenshot (Area)"
        case "take screenshot":            return "Screenshot (Full)"
        case "screenshot clipboard":       return "Screenshot (Area → Clipboard)"
        case "screenshot full clipboard":  return "Screenshot (Full → Clipboard)"
        case "screenshot toolbar":         return "Screenshot Toolbar"
        default: return s
        }
    }
}

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

// ─────────────────────────────────────────────
// MARK: - GlideConfigStore
// ─────────────────────────────────────────────
//
// Manages the live config file at:
//   ~/Library/Application Support/Glide/config.yaml
//
// • save()  — serializes current Settings to disk
// • load()  — reads file and applies it to Settings via Settings.apply(_:)
//
final class GlideConfigStore {
    static let shared = GlideConfigStore()
    private init() {}

    /// Coalesces rapid preference edits (e.g. slider drags) into a single disk write.
    private var pendingSave: DispatchWorkItem?
    private var isDirty = false
    private let saveDebounceInterval: TimeInterval = 0.4
    /// Self-test runs (`--test-*`) rewrite Settings freely and exit mid-test;
    /// they must never reach the user's config.yaml.
    private let isSelfTest = CommandLine.arguments.contains { $0.hasPrefix("--test-") }

    // MARK: Path

    var configURL: URL {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("Glide", isDirectory: true)
        return dir.appendingPathComponent("config.yaml")
    }

    var configPath: String { configURL.path }

    // MARK: Save

    /// Queues a debounced write. In-memory `Settings` are already updated; the engine sees changes immediately.
    func scheduleSave() {
        isDirty = true
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSave = nil
            _ = self.save()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDebounceInterval, execute: work)
    }

    /// Writes immediately if a debounced save is still pending (prefs close, quit, sleep).
    func flushPendingSave() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty else { return }
        _ = save()
    }

    @discardableResult
    func save() -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        isDirty = false
        guard !isSelfTest else { return true }

        let url = configURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let yaml = GlideConfigSerializer.serialize(GlideConfig.fromSettings())
            try yaml.write(to: url, atomically: true, encoding: .utf8)
            AppLogger.debug("[Config] Saved → \(url.lastPathComponent)")
            return true
        } catch {
            AppLogger.debug("[Config] Save failed: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Load

    @discardableResult
    func load() -> Bool {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            AppLogger.debug("[Config] No config file — using defaults")
            return false
        }
        guard let raw = try? String(contentsOf: configURL, encoding: .utf8),
              let cfg = GlideConfigParser.parse(yaml: raw) else {
            AppLogger.debug("[Config] Failed to parse config")
            return false
        }
        Settings.shared.apply(cfg)
        AppLogger.debug("[Config] Loaded from \(configURL.lastPathComponent)")
        return true
    }

    // MARK: Export / Import

    @discardableResult
    func exportTo(_ destination: URL) -> Bool {
        guard save() else { return false }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: configURL, to: destination)
            return true
        } catch {
            AppLogger.debug("[Config] Export failed: \(error.localizedDescription)")
            return false
        }
    }

    /// A gesture in an incoming config that would run code, not just drive the UI.
    struct ExecutableAction {
        /// How the gesture is described to the user, e.g. "3-finger swipe up".
        let gesture: String
        /// "Shell Command", "AppleScript", "Shortcut".
        let kind: String
        /// The command, script, or shortcut name that would run.
        let payload: String
    }

    /// Parses `source` without applying it, so a caller can show what it does
    /// before committing.
    func inspect(_ source: URL) -> GlideConfig? {
        guard let raw = try? String(contentsOf: source, encoding: .utf8) else { return nil }
        return GlideConfigParser.parse(yaml: raw)
    }

    /// Every gesture in `config` bound to an action that executes code.
    ///
    /// Configs are meant to be shared, and three of the available actions run
    /// arbitrary code the moment the gesture is performed — a shell command, an
    /// AppleScript, or a named Shortcut. Importing one is therefore equivalent
    /// to running a script, and the user deserves to be told which.
    static func executableActions(in config: GlideConfig) -> [ExecutableAction] {
        let scripted: Set<String> = [
            GestureAction.runShellCommand.rawValue,
            GestureAction.runAppleScript.rawValue,
            GestureAction.runShortcut.rawValue,
        ]

        return config.gestures.compactMap { gesture -> ExecutableAction? in
            // Continuous sub-actions can't be scripted, so only the primary
            // action and the reciprocal override need checking.
            let actions = [gesture.action, gesture.reciprocalAction].compactMap { $0 }
            guard let action = actions.first(where: { scripted.contains($0) }) else { return nil }

            let kind: String
            let payload: String
            switch action {
            case GestureAction.runShellCommand.rawValue:
                kind = "Shell command"
                payload = gesture.script ?? "(empty)"
            case GestureAction.runAppleScript.rawValue:
                kind = "AppleScript"
                payload = gesture.script ?? "(empty)"
            default:
                kind = "Shortcut"
                payload = gesture.shortcutName ?? "(unnamed)"
            }

            let fingers = "\(gesture.fingers)-finger"
            let motion = gesture.direction.map { "\(gesture.type) \($0)" } ?? gesture.type
            return ExecutableAction(
                gesture: gesture.name ?? "\(fingers) \(motion)",
                kind: kind,
                payload: payload
            )
        }
    }

    /// Applies an already-parsed config. Used by the import flow so the file is
    /// only read and parsed once, with the confirmation step in between.
    @discardableResult
    func apply(_ config: GlideConfig) -> Bool {
        Settings.shared.apply(config)
        save()
        return true
    }

    @discardableResult
    func importFrom(_ source: URL) -> Bool {
        guard let cfg = inspect(source) else { return false }
        return apply(cfg)
    }
}
