import Foundation

// ─────────────────────────────────────────────
// MARK: - Material
// ─────────────────────────────────────────────

/// A haptic "surface material": converts millimetres of finger travel into
/// actuator pulses. The grain (`toothMM`), the feel (`strengths`), the
/// ceiling (`maxTickRate`), and the irregularity (`jitter`, `burst`).
struct Material: Codable, Equatable {
    /// mm of finger travel per tick — the texture's grain.
    var toothMM: Double
    /// Pulse strengths, cycled one per tick (e.g. [.weak, .weak, .medium]).
    /// Empty is treated as [.weak].
    var strengths: [HapticStrength]
    /// Ticks-per-second ceiling (anti-buzz).
    var maxTickRate: Double
    /// 0...1 randomisation of tooth spacing (grit/bouclé feel irregular).
    var jitter: Double
    /// Ticks per cluster; <= 1 disables (even spacing).
    var burst: Int
    /// Silent teeth skipped after each burst cluster (bouclé lumpiness).
    var burstGapTeeth: Int

    /// The strength cycle actually played; never empty.
    var effectiveStrengths: [HapticStrength] {
        strengths.isEmpty ? [.weak] : strengths
    }

    init(toothMM: Double, strengths: [HapticStrength], maxTickRate: Double,
         jitter: Double = 0, burst: Int = 0, burstGapTeeth: Int = 0) {
        self.toothMM = toothMM
        self.strengths = strengths
        self.maxTickRate = maxTickRate
        self.jitter = jitter
        self.burst = burst
        self.burstGapTeeth = burstGapTeeth
    }

    /// Clamps every field to a sane range (protects hand-edited YAML).
    func clamped() -> Material {
        Material(
            toothMM: min(max(toothMM, 0.5), 20),
            strengths: strengths.isEmpty ? [.weak] : strengths,
            maxTickRate: min(max(maxTickRate, 1), 120),
            jitter: min(max(jitter, 0), 1),
            burst: min(max(burst, 0), 32),
            burstGapTeeth: min(max(burstGapTeeth, 0), 32)
        )
    }
}

// ─────────────────────────────────────────────
// MARK: - Presets
// ─────────────────────────────────────────────

extension Material {
    // Tick density matches Feel My Mac (~25–40 ticks/s at a normal glide,
    // measured from a recording). Feature surfaces (pebbled, grit, grids)
    // use a fine tooth and a high ceiling: the field is silent between
    // features, so the surface itself sets the rhythm.

    /// Dense, soft, low-contrast fibre — a continuous cushioned weave.
    static let felt = Material(toothMM: 3.2, strengths: [.weak, .weak, .medium],
                               maxTickRate: 40, jitter: 0.12)
    /// Irregular loop clusters — lumpiness comes from the loop map's gaps.
    static let boucle = Material(toothMM: 2.4, strengths: [.weak, .weak, .medium],
                                 maxTickRate: 40, jitter: 0.14)
    /// Rounded stones — roll up each dome, firm crown, silent mortar.
    static let pebbled = Material(toothMM: 2.0, strengths: [.medium],
                                  maxTickRate: 120, jitter: 0.05)
    /// Dense fine grains — light, quick, irregular.
    static let finegrit = Material(toothMM: 1.2, strengths: [.weak],
                                   maxTickRate: 120, jitter: 0.3)
    /// Cushioned square ridges.
    static let softgrid = Material(toothMM: 1.5, strengths: [.weak],
                                   maxTickRate: 120)
    /// Crisp graph-paper lines, one tick per line crossed.
    static let linegrid = Material(toothMM: 1.0, strengths: [.medium],
                                   maxTickRate: 120)
    /// Ultra-fine, cold, rigid detents — a light metallic tooth every 0.8 mm.
    /// Reads as brushed aluminium, not a cushion; for precision scrubbers.
    static let brushedMetal = Material(toothMM: 0.8, strengths: [.weak, .release],
                                       maxTickRate: 90, jitter: 0.02)
    /// Stepped mechanical dial — one firm tooth every 5 mm, no irregularity.
    /// Volume/brightness incrementing; the spacing is the whole point.
    static let cogwheel = Material(toothMM: 5.0, strengths: [.strong],
                                   maxTickRate: 30, jitter: 0.0)
    /// Corduroy ribbing: paired ticks, then a dead band before the next pair.
    static let corduroy = Material(toothMM: 1.6, strengths: [.medium, .weak],
                                   maxTickRate: 60, burst: 2, burstGapTeeth: 2)
    /// High-roughness abrasive drag — coarse, irregular, emphatic.
    /// Boundary warnings and destructive edge zones.
    static let coarseGrit = Material(toothMM: 2.8, strengths: [.medium, .weak, .strong],
                                     maxTickRate: 50, jitter: 0.65)

    /// (config key, material), in UI order — Feel My Mac's surface list.
    static let presets: [(name: String, material: Material)] = [
        ("felt",        .felt),
        ("boucle",      .boucle),
        ("pebbled",     .pebbled),
        ("finegrit",    .finegrit),
        ("softgrid",    .softgrid),
        ("linegrid",    .linegrid),
        ("brushedMetal", .brushedMetal),
        ("cogwheel",    .cogwheel),
        ("corduroy",    .corduroy),
        ("coarseGrit",  .coarseGrit),
    ]

    /// UI name for a preset key ("finegrit" → "Fine grit").
    static func displayName(for key: String) -> String {
        switch key.lowercased() {
        case "boucle":   return "Bouclé"
        case "finegrit": return "Fine grit"
        case "softgrid": return "Soft grid"
        case "linegrid": return "Line grid"
        case "brushedMetal": return "Brushed Metal"
        case "cogwheel":     return "Cogwheel"
        case "corduroy":     return "Corduroy"
        case "coarseGrit":   return "Coarse Grit"
        default:         return key.capitalized
        }
    }

    /// Case-insensitive lookup; nil for unknown names.
    static func preset(named name: String) -> Material? {
        let key = name.lowercased()
        return presets.first { $0.name == key }?.material
    }
}

// ─────────────────────────────────────────────
// MARK: - SurfaceFeelContactScope
// ─────────────────────────────────────────────

/// Determines which touch interactions trigger surface feel (haptic & audio).
enum SurfaceFeelContactScope: String, CaseIterable, Codable {
    /// Plays for both single-finger cursor movement and two-finger scrolling.
    case both = "both"
    /// Plays only for single-finger cursor movement.
    case cursor = "cursor"
    /// Plays only for two-finger scrolling.
    case scroll = "scroll"

    var displayName: String {
        switch self {
        case .both:   return "Both"
        case .cursor: return "1 Finger"
        case .scroll: return "Scroll"
        }
    }
}

// ─────────────────────────────────────────────
// MARK: - SurfaceFeelSettings
// ─────────────────────────────────────────────

/// The `surface_feel:` config section. Pure value type; `Settings` owns the
/// canonical copy and `TouchTracker` holds an MT-thread-safe snapshot.
struct SurfaceFeelSettings: Equatable {
    /// Master switch for the continuous texture layer. P0 default is off —
    /// opt in via config until feel + CPU are validated.
    var enabled: Bool = false
    /// Active finger scope: both (1 finger + scroll), cursor (1 finger only), or scroll (2 fingers only).
    var contactScope: SurfaceFeelContactScope = .both
    /// Global surface material: a preset name ("felt", "pebbled", …).
    var material: String = "felt"
    /// 0...1 — caps how strong texture pulses may get.
    var intensity: Double = 0.8
    /// Whether contact size (press) biases pulse strength (decided: yes).
    var pressSizeScaling: Bool = true
    /// Preset name → user-tuned material. Applied over the built-in preset.
    var materialOverrides: [String: Material] = [:]
    /// Procedural texture sound: each material plays its own short voice
    /// per tick, Snick-style. Off by default until the voices are tuned.
    var soundEnabled: Bool = false
    /// 0...1 master volume for the texture sound.
    var soundVolume: Double = 0.8
    /// 0...1 — scales relief amplitude (roughness of the surface).
    var roughness: Double = 1.0
    /// 0.5...2 — divides the tooth spacing (pattern density).
    var patternSpacing: Double = 1.0
    /// App force units — relief below this stays silent.
    var minForce: Double = 0.10
    /// App force units — full-scale reference for strength.
    var maxForce: Double = 19.0
    /// 0 (crisp) ... 1 (soft) — temporal smoothing of the relief signal.
    /// Crisp changes faster; soft lengthens the material-specific transient.
    /// The minimum movement distance is unchanged.
    var softResponse: Double = 0.35
    /// SoundProfile raw value ("tactile", "tonal", "rounded", "melodic").
    var audioProfile: String = "tactile"
    /// 0...1 — master lowpass tone for the material sound.
    var tone: Double = 0.3

    /// The material that plays for unclaimed contacts.
    func resolvedGlobalMaterial() -> Material {
        let key = material.lowercased()
        let base = Material.preset(named: key) ?? .felt
        return materialOverrides[key] ?? base
    }

    /// The validated sound profile.
    var resolvedAudioProfile: SoundProfile {
        SoundProfile(rawValue: audioProfile.lowercased()) ?? .tactile
    }

    static func normalized(_ s: SurfaceFeelSettings) -> SurfaceFeelSettings {
        var n = s
        n.intensity = min(max(n.intensity, 0), 1)
        if Material.preset(named: n.material) == nil { n.material = "felt" }
        n.soundVolume = min(max(n.soundVolume, 0), 1)
        n.roughness = min(max(n.roughness, 0), 1)
        n.patternSpacing = min(max(n.patternSpacing, 0.5), 2)
        n.minForce = min(max(n.minForce, 0.10), 19)
        n.maxForce = min(max(n.maxForce, 0.10), 19)
        if n.maxForce < n.minForce { n.maxForce = n.minForce }
        n.softResponse = min(max(n.softResponse, 0), 1)
        n.audioProfile = n.audioProfile.lowercased()
        if SoundProfile(rawValue: n.audioProfile) == nil { n.audioProfile = "tactile" }
        n.tone = min(max(n.tone, 0), 1)
        n.materialOverrides = Dictionary(
            uniqueKeysWithValues:
                n.materialOverrides.compactMap { key, material in
                    let k = key.lowercased()
                    guard Material.preset(named: k) != nil else { return nil }
                    return (k, material.clamped())
                }
        )
        return n
    }
}
