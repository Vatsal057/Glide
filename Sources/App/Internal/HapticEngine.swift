import Cocoa
import IOKit

// ─────────────────────────────────────────────
// MARK: - Haptic pattern library
// ─────────────────────────────────────────────

/// One physical pulse strength on the Taptic Engine.
enum HapticStrength: String, CaseIterable, Codable {
    case release = "release"
    case weak    = "weak"
    case medium  = "medium"
    case strong  = "strong"

    /// MTActuator built-in actuation IDs (1 = release/back, 3 = weak, 4 = medium, 6 = strong).
    var actuationID: Int32 {
        switch self {
        case .release: return 1
        case .weak:    return 3
        case .medium:  return 4
        case .strong:  return 6
        }
    }

    /// Public-API stand-in when the private actuator is unavailable.
    var fallback: NSHapticFeedbackManager.FeedbackPattern {
        switch self {
        case .release: return .alignment
        case .weak:    return .alignment
        case .medium:  return .generic
        case .strong:  return .levelChange
        }
    }
}

extension HapticStrength: Comparable {
    static func < (lhs: HapticStrength, rhs: HapticStrength) -> Bool {
        lhs.rank < rhs.rank
    }

    private var rank: Int {
        switch self {
        case .release: return 0
        case .weak:    return 1
        case .medium:  return 2
        case .strong:  return 3
        }
    }

    /// MTActuatorActuate's first float scales the waveform's drive gain; the
    /// framework clamps the scale to 2.0 and the gain to 70. Base gains (read back
    /// from MTActuationCalculateWaveform): release/weak 20, medium 35, strong 50.
    // ponytail: gains measured on one trackpad; re-measure if a model feels capped early.
    private var maxActuationScale: Float {
        switch self {
        case .release, .weak, .medium: return 2.0
        case .strong:                  return 1.4   // 50 × 1.4 = 70, the ceiling
        }
    }

    /// Actuator scale for `intensity` 0…1: 0 keeps the stock pulse (scale 0 =
    /// framework default), 1 drives this strength to its maximum gain.
    func actuationScale(intensity: Double) -> Float {
        let t = Float(min(max(intensity, 0), 1))
        return t > 0 ? 1 + t * (maxActuationScale - 1) : 0
    }
}

/// A named, composable haptic: a sequence of pulses with millisecond offsets.
enum HapticPattern: String, CaseIterable, Codable {
    case none        = "none"
    case softTick    = "soft_tick"
    case tap         = "tap"
    case knock       = "knock"
    case heavyImpact = "heavy_impact"
    case doubleTap   = "double_tap"
    case tripleBuzz  = "triple_buzz"
    case rising      = "rising"
    case falling     = "falling"
    case heartbeat   = "heartbeat"
    // Waveform patterns — custom actuations (see `segments`), scaled by the strength slider.
    case coinDrop    = "coin_drop"
    case rebound     = "rebound"
    case fireworks   = "fireworks"
    case spring      = "spring"

    var displayName: String {
        switch self {
        case .none:        return String(localized: "None")
        case .softTick:    return String(localized: "Soft Tick")
        case .tap:         return String(localized: "Tap")
        case .knock:       return String(localized: "Knock")
        case .heavyImpact: return String(localized: "Heavy Impact")
        case .doubleTap:   return String(localized: "Double Tap")
        case .tripleBuzz:  return String(localized: "Triple Buzz")
        case .rising:      return String(localized: "Rising")
        case .falling:     return String(localized: "Falling")
        case .heartbeat:   return String(localized: "Heartbeat")
        case .coinDrop:    return String(localized: "Coin Drop")
        case .rebound:     return String(localized: "Rebound")
        case .fireworks:   return String(localized: "Fireworks")
        case .spring:      return String(localized: "Spring")
        }
    }

    /// (millisecond offset from start, pulse strength). For waveform patterns
    /// this is the fallback played when custom actuations are unavailable.
    var steps: [(ms: Int, strength: HapticStrength)] {
        switch self {
        case .none:        return []
        case .softTick:    return [(0, .weak)]
        case .tap:         return [(0, .medium)]
        case .knock:       return [(0, .strong)]
        case .heavyImpact: return [(0, .strong), (45, .strong), (90, .strong)]
        case .doubleTap:   return [(0, .medium), (90, .medium)]
        case .tripleBuzz:  return [(0, .weak), (55, .weak), (110, .weak)]
        case .rising:      return [(0, .weak), (70, .medium), (140, .strong)]
        case .falling:     return [(0, .strong), (70, .medium), (140, .weak)]
        case .heartbeat:   return [(0, .strong), (180, .strong)]
        case .coinDrop:    return [(0, .weak), (80, .weak), (160, .medium), (400, .strong),
                                   (490, .medium), (545, .weak), (670, .weak)]
        case .rebound:     return [(0, .strong), (112, .medium), (190, .medium), (245, .weak), (283, .weak)]
        case .fireworks:   return [(0, .weak), (100, .weak), (200, .medium), (300, .strong),
                                   (330, .weak), (380, .release), (420, .weak), (480, .release)]
        case .spring:      return [(0, .medium), (40, .weak), (80, .release)]
        }
    }

    /// Pressure split for click / force-click gestures: `buildUp` is scrubbed by finger
    /// pressure on the way to the threshold, `hit` fires at the threshold. The hit is the
    /// pattern's strongest segment onward (Fireworks' burst, Coin Drop's thunk, Rising's
    /// peak); patterns that open with their hit (Knock, Spring…) get a generic build-up.
    var pressureParts: (buildUp: [WaveSegment], hit: [WaveSegment])? {
        guard let segs = segments, !segs.isEmpty else { return nil }
        let energy = segs.map { $0.click / 255 + ($0.tones.map(\.amp).max() ?? 0) }
        let hitIndex = energy.firstIndex(of: energy.max()!)!
        // ponytail: < 4 segments of lead-in is too short to scrub; use the generic one.
        let buildUp = hitIndex >= 4 ? Array(segs[..<hitIndex]) : WaveSegment.genericBuildUp
        return (buildUp, Array(segs[hitIndex...]))
    }

    /// Custom-actuation timeline, or nil for the classic pulse patterns.
    var segments: [WaveSegment]? {
        switch self {
        case .softTick:    return WaveSegment.softTick
        case .tap:         return WaveSegment.tap
        case .knock:       return WaveSegment.knock
        case .heavyImpact: return WaveSegment.heavyImpact
        case .doubleTap:   return WaveSegment.doubleTap
        case .tripleBuzz:  return WaveSegment.tripleBuzz
        case .rising:      return WaveSegment.rising
        case .falling:     return WaveSegment.falling
        case .heartbeat:   return WaveSegment.heartbeat
        case .coinDrop:    return WaveSegment.coinDrop
        case .rebound:     return WaveSegment.rebound
        case .fireworks:   return WaveSegment.fireworks
        case .spring:      return WaveSegment.spring
        case .none:        return nil
        }
    }
}

// ─────────────────────────────────────────────
// MARK: - Waveform segments (custom actuations)
// ─────────────────────────────────────────────

/// One custom actuation: an optional Gaussian click plus up to 5 tones.
/// Firmware limits, decoded from MTActuationCalculateWaveform's output:
/// Gaussian ≤ 8 ms, amplitude byte 0…255; tones ≤ 10.6 ms, 94 Hz…8 kHz,
/// amplitude 0…1 (byte 255). Each actuate call blocks until the previous
/// waveform finishes, so back-to-back segments chain into a continuous tone.
/// Amplitudes here are at gain 1 (intensity 0.4); see `HapticLevel`.
struct WaveSegment {
    struct Tone { var kHz: Double; var amp: Double }
    var click: Double = 0          // Gaussian amplitude, 0…255 at gain 1
    var tones: [Tone] = []
    var gapAfterMS: Double = 0     // silence after this segment

    static func tone(_ kHz: Double, _ amp: Double, click: Double = 0, gap: Double = 0) -> WaveSegment {
        WaveSegment(click: click, tones: [Tone(kHz: kHz, amp: amp)], gapAfterMS: gap)
    }

    /// Crisp tick: click 20 + 3.6 kHz tone, amp 0.01 (Apple's crisp edge trick).
    static let softTick: [WaveSegment] = [
        .tone(3.6, 0.01, click: 20)
    ]

    /// Soft tap with body: click 35 + 140 Hz tone, amp 0.08, one segment.
    static let tap: [WaveSegment] = [
        .tone(0.14, 0.08, click: 35)
    ]

    /// Knock: click 70 + 110 Hz tone, amp 0.15, plus one fading segment.
    static let knock: [WaveSegment] = [
        .tone(0.11, 0.15, click: 70),
        .tone(0.11, 0.06)
    ]

    /// Heavy Impact: three heavy-thud recipes, 45 ms apart.
    /// Heavy thud recipe: click 70 + 94 Hz tone (amp 0.25), then 2 more 94 Hz segments fading out (0.12, 0.05).
    static let heavyImpact: [WaveSegment] = {
        func thud(gap: Double) -> [WaveSegment] {
            [
                .tone(0.094, 0.25, click: 70),
                .tone(0.094, 0.12),
                .tone(0.094, 0.05, gap: gap)
            ]
        }
        return thud(gap: 45) + thud(gap: 45) + thud(gap: 0)
    }()

    /// Double Tap: Tap, 90 ms gap, Tap.
    static let doubleTap: [WaveSegment] = [
        .tone(0.14, 0.08, click: 35, gap: 90),
        .tone(0.14, 0.08, click: 35)
    ]

    /// Triple Buzz: three 220 Hz buzzes, 3 segments each, 30 ms gaps.
    static let tripleBuzz: [WaveSegment] = {
        func buzz(gap: Double) -> [WaveSegment] {
            [
                .tone(0.22, 0.10),
                .tone(0.22, 0.10),
                .tone(0.22, 0.10, gap: gap)
            ]
        }
        return buzz(gap: 30) + buzz(gap: 30) + buzz(gap: 0)
    }()

    /// Rising: 25-segment sweep up, 120→300 Hz, amp 0.02→0.15.
    static let rising: [WaveSegment] = (0..<25).map { i in
        let t = Double(i) / 24.0
        return .tone(0.12 + 0.18 * t, 0.02 + 0.13 * t)
    }

    /// Falling: 25-segment reverse sweep, 300→120 Hz, amp 0.15→0.02, ending in a soft 94 Hz thud.
    static let falling: [WaveSegment] = {
        var s = (0..<25).map { i -> WaveSegment in
            let t = Double(i) / 24.0
            return .tone(0.30 - 0.18 * t, 0.15 - 0.13 * t)
        }
        s.append(.tone(0.094, 0.08, click: 25))
        return s
    }()

    /// Heartbeat: thud (strong), 120 ms gap, smaller thud, 400 ms rest. Lub-dub.
    static let heartbeat: [WaveSegment] = [
        // Lub (strong thud)
        .tone(0.094, 0.25, click: 70),
        .tone(0.094, 0.12),
        .tone(0.094, 0.05, gap: 120),
        // Dub (smaller thud)
        .tone(0.11, 0.15, click: 45),
        .tone(0.11, 0.07, gap: 400)
    ]

    /// Swelling 150→200 Hz hum, a heavy thunk with two damped bounces, then a ringing chime.
    static let coinDrop: [WaveSegment] = {
        var s = (0..<38).map { i -> WaveSegment in
            let t = Double(i) / 37
            return .tone(0.15 + 0.05 * t, 0.02 + 0.10 * min(t * 1.6, 1))
        }
        s += [.tone(0.094, 0.25, click: 70), .tone(0.094, 0.12), .tone(0.094, 0.05, gap: 90),
              .tone(0.12, 0.08, click: 35, gap: 55), .tone(0.14, 0.04, click: 20, gap: 120)]
        var a = 0.12
        for _ in 0..<24 {
            s.append(WaveSegment(tones: [Tone(kHz: 1.3, amp: a), Tone(kHz: 2.1, amp: a * 0.5)]))
            a *= 0.88
        }
        return s
    }()

    /// A firm hit, then six bounces that come quicker and softer — a ball settling.
    static let rebound: [WaveSegment] = {
        var s: [WaveSegment] = [.tone(0.12, 0.2, click: 70), .tone(0.12, 0.1, gap: 160)]
        var gap = 160.0, k = 1.0
        for _ in 0..<6 {
            k *= 0.72; gap *= 0.7
            s.append(.tone(0.13, 0.15 * k, click: 50 * k, gap: gap))
        }
        return s
    }()

    /// Rising whistle, a big burst with a ringing body, then fading crackles.
    static let fireworks: [WaveSegment] = {
        var s = (0..<28).map { i -> WaveSegment in
            let t = Double(i) / 27
            return .tone(0.12 + 0.2 * t, 0.01 + 0.11 * pow(t, 1.5))
        }
        s.append(WaveSegment(click: 70, tones: [Tone(kHz: 0.094, amp: 0.3), Tone(kHz: 0.15, amp: 0.2)]))
        for k in 0..<4 { s.append(.tone(0.094, 0.2 * pow(0.6, Double(k)))) }
        s[s.count - 1].gapAfterMS = 40
        // Fixed "random" crackle so it plays identically every time.
        let crackles: [(kHz: Double, gap: Double)] = [(0.32, 25), (0.26, 50), (0.38, 15), (0.29, 60),
            (0.35, 20), (0.25, 40), (0.4, 30), (0.3, 55), (0.27, 18), (0.36, 45), (0.31, 35), (0.28, 0)]
        for (i, c) in crackles.enumerated() {
            let k = pow(0.85, Double(i))
            s.append(.tone(c.kHz, 0.05 * k, click: 35 * k, gap: c.gap))
        }
        return s
    }()

    /// Metal clunk with no click edge: a 130 Hz ring that sags in pitch, plus
    /// inharmonic overtones (2.76×, 5.4× — struck-bar ratios) dying faster.
    static let spring: [WaveSegment] = (0..<20).map { i in
        let n = Double(i)
        let attack = i == 0 ? 0.6 : 1.0
        let f = 0.13 - 0.015 * n / 19
        return WaveSegment(tones: [
            Tone(kHz: f,        amp: 0.25 * pow(0.86, n) * attack),
            Tone(kHz: f * 2.76, amp: 0.12 * pow(0.70, n) * attack),
            Tone(kHz: f * 5.4,  amp: 0.06 * pow(0.55, n) * attack),
        ])
    }

    /// Faint rising rumble (150→230 Hz) for patterns without a lead-in of their own.
    static let genericBuildUp: [WaveSegment] = (0..<16).map { i in
        let t = Double(i) / 15
        return .tone(0.15 + 0.08 * t, 0.01 + 0.05 * t)
    }

    /// Firmware dictionary for this segment at `gain` (clamped to the hardware byte range).
    func dictionary(gain: Double) -> CFDictionary {
        [
            "BaseWaveform": ["Type": "Gaussian", "Amplitude": min(click * gain, 255),
                             "DurationMS": click > 0 ? 8.0 : 6.0],
            "Tones": tones.map { ["Type": "Sine", "FrequencykHz": $0.kHz, "DurationMS": 10.6,
                                  "Amplitude": min($0.amp * gain, 1.0), "DelayMS": 0.0] },
            "BaseMultipliers": ["Light": 1.0, "Medium": 1.0, "Firm": 1.0],
            "ToneMultipliers": ["Light": 1.0, "Medium": 1.0, "Firm": 1.0],
        ] as NSDictionary as CFDictionary
    }
}

// ─────────────────────────────────────────────
// MARK: - Haptic events (what happened → which pattern)
// ─────────────────────────────────────────────

/// Feature moments with their own haptic — things that aren't a single
/// gesture firing. Gesture haptics are set per gesture and finger count in
/// Tuning (see `Haptic.patternForRule`). Persisted under `haptics:`.
enum HapticEvent: String, CaseIterable {
    case switcherOpen      = "switcher_open"
    case switcherStep      = "switcher_step"
    case switcherCommit    = "switcher_commit"
    case reciprocal        = "reciprocal"

    var displayName: String {
        switch self {
        case .switcherOpen:      return String(localized: "App Switcher Open")
        case .switcherStep:      return String(localized: "App Switcher Step")
        case .switcherCommit:    return String(localized: "App Switcher Commit")
        case .reciprocal:        return String(localized: "Reciprocal Gesture")
        }
    }

    /// Engagement rises, browsing ticks softly, confirmation double-taps.
    var defaultPattern: HapticPattern {
        switch self {
        case .switcherOpen:      return .rising
        case .switcherStep:      return .softTick
        case .switcherCommit:    return .doubleTap
        case .reciprocal:        return .doubleTap
        }
    }

    static var defaultAssignments: [HapticEvent: HapticPattern] {
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.defaultPattern) })
    }
}

/// Per-haptic intensity, 0…1. Maps to waveform gain exponentially (felt
/// strength is roughly logarithmic): 0 → 0.25×, 0.4 → 1× (as designed), 1 → 8×.
enum HapticLevel {
    static let `default` = 0.4

    static func gain(_ level: Double) -> Double {
        0.25 * pow(32, min(max(level, 0), 1))
    }
}

// ─────────────────────────────────────────────
// MARK: - HapticEngine (private MTActuator, NSHaptic fallback)
// ─────────────────────────────────────────────

/// Drives the trackpad's Taptic Engine directly through the private
/// MultitouchSupport MTActuator API (same framework the touch tracker
/// already dlopens). Falls back to NSHapticFeedbackManager when the
/// actuator is unavailable (non-Force-Touch pads, symbol changes).
final class HapticEngine {

    static let shared = HapticEngine()

    private typealias CreateFn  = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenFn    = @convention(c) (CFTypeRef) -> Int32
    private typealias CloseFn   = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuateFn = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32
    private typealias WaveFromDictFn = @convention(c) (CFDictionary, UnsafeRawPointer?) -> Unmanaged<CFTypeRef>?
    private typealias WaveActuateFn = @convention(c) (CFTypeRef, CFTypeRef, UInt32, Float, Float) -> Int32

    private var fnCreate:  CreateFn?
    private var fnOpen:    OpenFn?
    private var fnClose:   CloseFn?
    private var fnActuate: ActuateFn?
    private var fnWaveFromDict: WaveFromDictFn?
    private var fnWaveActuate:  WaveActuateFn?
    private var actuator:  CFTypeRef?

    /// The live actuator handle, read under `pulseLock`: a wake re-acquire
    /// swaps it (see `reacquireAfterWake`), and an unsynchronized read could
    /// retain a handle that is being closed and released at the same time.
    private var currentActuator: CFTypeRef? {
        pulseLock.lock(); defer { pulseLock.unlock() }
        return actuator
    }

    /// Custom actuations available — waveform patterns play for real, not their pulse fallback.
    var waveformsAvailable: Bool {
        !forcePulseFallback && currentActuator != nil && fnWaveFromDict != nil && fnWaveActuate != nil
    }

    /// Test hook: play every pattern as its synchronous pulse fallback, so click
    /// dedup/hold suites count one pulse per play instead of async segments.
    var forcePulseFallback = false

    /// Waveform actuate calls block 4–10 ms each, so they never run on main or the MT thread.
    private let waveQueue = DispatchQueue(label: "glide.haptic.waveform", qos: .userInteractive)
    /// Bumped by every play/cancel; a running waveform stops when it no longer matches.
    private let generationLock = NSLock()
    private var generation = 0

    private func bumpGeneration() -> Int {
        generationLock.lock(); defer { generationLock.unlock() }
        generation += 1
        return generation
    }

    private func isCurrent(_ g: Int) -> Bool {
        generationLock.lock(); defer { generationLock.unlock() }
        return generation == g
    }

    private init() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let h = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { return }
        func sym<T>(_ name: String) -> T? { dlsym(h, name).map { unsafeBitCast($0, to: T.self) } }
        fnCreate  = sym("MTActuatorCreateFromDeviceID")
        fnOpen    = sym("MTActuatorOpen")
        fnClose   = sym("MTActuatorClose")
        fnActuate = sym("MTActuatorActuate")
        fnWaveFromDict = sym("MTActuationCreateFromDictionary")
        fnWaveActuate  = sym("MTActuationActuate")
        openActuator()
    }

    /// Enumerate multitouch devices and open the first one that actuates.
    /// Re-callable: across a sleep/wake cycle the trackpad is re-enumerated,
    /// so a wake re-acquire closes the old handle first and opens fresh.
    /// - Returns: whether an actuator is open afterwards.
    @discardableResult
    private func openActuator() -> Bool {
        guard let create = fnCreate, let open = fnOpen else { return false }
        closeActuator()
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("AppleMultitouchDevice"),
                                           &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let ref = IORegistryEntryCreateCFProperty(service, "Multitouch ID" as CFString,
                                                            kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let deviceID = (ref as? UInt64) ?? (ref as? NSNumber)?.uint64Value else { continue }
            guard let candidate = create(deviceID)?.takeRetainedValue() else { continue }
            if open(candidate) == KERN_SUCCESS {
                pulseLock.lock()
                actuator = candidate
                pulseLock.unlock()
                AppLogger.debug("[Haptic] Actuator open — device 0x\(String(deviceID, radix: 16))")
                return true
            }
        }
        AppLogger.debug("[Haptic] No actuator — using NSHapticFeedbackManager fallback")
        return false
    }

    /// Closes and releases the current handle. Caller must hold `pulseLock`:
    /// playback threads read the handle under the same lock, so a close can
    /// never land between their read and their actuate call.
    private func closeActuatorLocked() {
        guard let actuator else { return }
        _ = fnClose?(actuator)
        self.actuator = nil
    }

    private func closeActuator() {
        pulseLock.lock()
        closeActuatorLocked()
        pulseLock.unlock()
    }

    // MARK: Wake recovery

    /// Retry schedule for re-acquiring the actuator after a wake: the wake
    /// notification arrives before the trackpad has necessarily come back
    /// (same reasoning as EngineBridge.verifyDeviceAfterWake), so the re-open
    /// is retried over the next seconds and stops at the first success.
    private static let reacquireDelays: [Double] = [0, 0.75, 1.5, 3.0, 5.0]

    /// Bumped by every wake; a retry chain whose token is no longer current
    /// has been superseded and stops. Main thread only.
    private var reacquireToken = 0

    /// Re-acquires the actuator after a sleep/wake cycle.
    ///
    /// The trackpad is re-enumerated across sleep, so the handle opened at
    /// launch can outlive the hardware it stood for: actuation on it fails
    /// and playback quietly degrades to the weak NSHapticFeedbackManager
    /// fallback until the app is relaunched. Recovery means replacing the
    /// handle — the same reason MultitouchBridge.restart() exists. The stale
    /// handle is closed right away (playback then falls back deterministically
    /// instead of riding a dead handle), and the re-open is retried because
    /// the pad may not have come back yet at wake time. Safe to call more
    /// than once per wake.
    func reacquireAfterWake() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.reacquireAfterWake() }
            return
        }
        guard fnCreate != nil, fnOpen != nil else { return }   // framework never loaded
        cancelPending()          // waveforms riding the stale handle must stop
        closeActuator()
        reacquireToken += 1
        scheduleReacquire(attempt: 0, token: reacquireToken)
    }

    private func scheduleReacquire(attempt: Int, token: Int) {
        guard attempt < Self.reacquireDelays.count else {
            AppLogger.debug("[Haptic] Wake re-acquire gave up — staying on NSHapticFeedbackManager fallback")
            return
        }
        let delay = Self.reacquireDelays[attempt]
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            guard token == self.reacquireToken else { return }   // superseded by a newer wake
            guard self.currentActuator == nil else { return }    // already back
            if self.openActuator() {
                AppLogger.debug("[Haptic] Actuator re-acquired after wake (attempt \(attempt + 1))")
            } else {
                self.scheduleReacquire(attempt: attempt + 1, token: token)
            }
        }
    }

    // MARK: Playback

    private var scheduledWorkItems: [DispatchWorkItem] = []

    func cancelPending() {
        _ = bumpGeneration()   // stops any waveform in flight
        if Thread.isMainThread {
            scheduledWorkItems.forEach { $0.cancel() }
            scheduledWorkItems.removeAll()
        } else {
            DispatchQueue.main.sync { self.cancelPending() }
        }
    }

    func play(event: HapticEvent) {
        play(Settings.shared.hapticPattern(for: event), level: Settings.shared.hapticLevel(for: event.rawValue))
    }

    /// `level` 0…1 is this haptic's intensity setting (see `HapticLevel`).
    func play(_ pattern: HapticPattern, level: Double = HapticLevel.default) {
        guard Settings.shared.hapticFeedbackEnabled, pattern != .none else { return }
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.play(pattern, level: level) }
            return
        }
        cancelPending()
        if let segments = pattern.segments, waveformsAvailable {
            let g = bumpGeneration()
            let gain = HapticLevel.gain(level)
            waveQueue.async { [weak self] in self?.playSegments(segments, gain: gain, generation: g) }
            return
        }
        let pulseIntensity = Self.fallbackIntensity(level)
        for step in pattern.steps {
            if step.ms == 0 {
                pulse(step.strength, intensity: pulseIntensity)
            } else {
                let item = DispatchWorkItem { [weak self] in
                    self?.pulse(step.strength, intensity: pulseIntensity)
                }
                scheduledWorkItems.append(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(step.ms), execute: item)
            }
        }
    }

    // MARK: Build-up playback (pressure for clicks / force clicks, travel for swipes)

    /// Live build-up being scrubbed. Main thread only.
    private var scrub: (pattern: HapticPattern, index: Int, at: TimeInterval)?
    /// A build-up idle this long belongs to an abandoned gesture; the next one starts from 0.
    private static let scrubStale: TimeInterval = 0.3
    /// Build-up position of the live scrub, for the self-test.
    var scrubIndex: Int? { scrub?.index }

    /// Moves the build-up of `pattern` to `fraction` (0…1) of the way to its threshold,
    /// playing the segments crossed — forward toward the threshold, backward when backing off.
    func scrubBuildUp(_ pattern: HapticPattern, level: Double, fraction: Double) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.scrubBuildUp(pattern, level: level, fraction: fraction) }
            return
        }
        guard Settings.shared.hapticFeedbackEnabled, waveformsAvailable,
              let buildUp = pattern.pressureParts?.buildUp else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if scrub?.pattern != pattern || now - (scrub?.at ?? 0) > Self.scrubStale { scrub = (pattern, 0, now) }
        scrub!.at = now
        let from = scrub!.index
        let to = Int((min(max(fraction, 0), 1) * Double(buildUp.count)).rounded(.down))
        guard to != from else { return }
        scrub!.index = to
        let crossed = to > from ? Array(buildUp[from..<to]) : Array(buildUp[to..<from].reversed())
        // ponytail: a fast press jumps many segments; only the last 4 play so the feel keeps up.
        let burst = crossed.suffix(4).map { var s = $0; s.gapAfterMS = 0; return s }
        let g = bumpGeneration()
        let gain = HapticLevel.gain(level)
        waveQueue.async { [weak self] in self?.playSegments(Array(burst), gain: gain, generation: g) }
    }

    func endBuildUpScrub() {
        guard Thread.isMainThread else { DispatchQueue.main.async { self.endBuildUpScrub() }; return }
        scrub = nil
    }

    /// The threshold moment of a click / force click: just the hit (the pressure already
    /// played the build-up, or there was no pressure range to play it over).
    /// Classic pulse patterns and the pulse fallback play whole.
    func playHit(_ pattern: HapticPattern, level: Double) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.playHit(pattern, level: level) }
            return
        }
        scrub = nil
        guard Settings.shared.hapticFeedbackEnabled, waveformsAvailable,
              let hit = pattern.pressureParts?.hit else { return play(pattern, level: level) }
        cancelPending()
        let g = bumpGeneration()
        let gain = HapticLevel.gain(level)
        waveQueue.async { [weak self] in self?.playSegments(hit, gain: gain, generation: g) }
    }

    /// Stock pulses can't go below stock, so only levels above the default push harder.
    // ponytail: levels under 0.4 play stock on the fallback path.
    private static func fallbackIntensity(_ level: Double) -> Double {
        max(0, (level - HapticLevel.default) / (1 - HapticLevel.default))
    }

    /// Release vs press click size. A real button springs back a little lighter than it went down.
    // ponytail: one ratio for every pattern; tune by feel.
    static let releaseRatio = 0.8

    /// The "click back": a bare Gaussian sized from the press pattern's strongest click
    /// (stock release size 19 as the floor, e.g. for tone-only patterns like Spring).
    /// No tones — the stock release mutes its tones at the default Medium click
    /// setting, and at kHz they're heard more than felt.
    static func releaseSegment(after pressed: HapticPattern) -> [WaveSegment] {
        let peak = pressed.segments?.map(\.click).max() ?? 0
        return [WaveSegment(click: max(19, peak * releaseRatio))]
    }

    /// Level of the last click-release haptic, for the self-test.
    private(set) var lastReleaseLevel: Double?

    /// The mechanical "click back" when a click's fingers lift, at that click's intensity.
    /// 0.4 (default) feels like stock. Cuts off a press haptic still playing — the fingers lifted.
    func playRelease(level: Double, after pressed: HapticPattern) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.playRelease(level: level, after: pressed) }
            return
        }
        lastReleaseLevel = level
        if waveformsAvailable {
            let g = bumpGeneration()
            let gain = HapticLevel.gain(level)
            waveQueue.async { [weak self] in self?.playSegments(Self.releaseSegment(after: pressed), gain: gain, generation: g) }
        } else {
            pulse(.release, intensity: Self.fallbackIntensity(level))
        }
    }

    /// Runs on `waveQueue`. Each segment is created and fired in turn; the
    /// blocking actuate call paces the chain, `gapAfterMS` adds silence.
    // ponytail: rebuilds each CFDictionary per play; cache per (pattern, gain) if it ever shows in a profile.
    private func playSegments(_ segments: [WaveSegment], gain: Double, generation g: Int) {
        guard currentActuator != nil, let fromDict = fnWaveFromDict, let actuate = fnWaveActuate else { return }
        for seg in segments {
            guard isCurrent(g) else { return }
            guard let wave = fromDict(seg.dictionary(gain: gain), nil)?.takeRetainedValue() else { continue }
            // Held across the blocking call: an MT-thread surface pulse may wait up to ~10 ms.
            // The actuator is re-read under the lock, so a wake re-acquire
            // swapping the handle mid-play can never actuate on the closed one.
            pulseLock.lock()
            pulseCount += 1
            if let actuator {
                _ = actuate(wave, actuator, 0, 1, 1)
            }
            pulseLock.unlock()
            if seg.gapAfterMS > 0 { usleep(useconds_t(seg.gapAfterMS * 1000)) }
        }
    }

    /// Serializes concurrent actuator calls — surface-feel pulses from the MT
    /// thread can race discrete pattern pulses from main.
    private let pulseLock = NSLock()
    private(set) var pulseCount: Int = 0

    func resetPulseCount() {
        cancelPending()
        pulseLock.lock()
        pulseCount = 0
        pulseLock.unlock()
    }

    /// Fires one raw actuator pulse. Safe to call from the multitouch thread:
    /// the private-actuator path runs inline on the caller, and only the
    /// NSHapticFeedbackManager fallback hops to main.
    ///
    /// Callers gate on the master haptic toggle themselves — see
    /// SurfaceFeelEngine, which snapshots it for the MT thread.
    func pulse(_ strength: HapticStrength, intensity: Double = 0) {
        pulseLock.lock()
        pulseCount += 1
        let ok: Bool
        if let actuator, let actuate = fnActuate {
            ok = actuate(actuator, strength.actuationID, 0,
                         strength.actuationScale(intensity: intensity), 0) == KERN_SUCCESS
        } else {
            ok = false
        }
        pulseLock.unlock()
        guard !ok else { return }

        let pattern = strength.fallback
        if Thread.isMainThread {
            NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        } else {
            DispatchQueue.main.async {
                NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
            }
        }
    }
}
