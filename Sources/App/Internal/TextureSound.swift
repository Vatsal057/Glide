import AVFoundation
import Foundation

// ─────────────────────────────────────────────
// MARK: - SoundProfile
// ─────────────────────────────────────────────

/// The material-sound voice. Every profile is driven by the same relief
/// sample as the haptics — only the synthesis recipe changes.
enum SoundProfile: String, CaseIterable {
    case tactile
    case tonal
    case rounded
    case melodic

    var displayName: String {
        switch self {
        case .tactile:  return "Tactile"
        case .tonal:    return "Tonal"
        case .rounded:  return "Rounded"
        case .melodic:  return "Melodic"
        }
    }

    var blurb: String {
        switch self {
        case .tactile:  return "The surface itself: knock and grain of the material."
        case .tonal:    return "A warm mallet tone, one note per material."
        case .rounded:  return "Pillowy attack that settles into a mellow note."
        case .melodic:  return "Pentatonic notes shaped by surface relief."
        }
    }
}

// ─────────────────────────────────────────────
// MARK: - TextureSound
// ─────────────────────────────────────────────

/// Procedural material sound — the audio half of Surface Feel. One
/// `AVAudioEngine` with a single source-node pool renders every material
/// voice; the engine stops at idle so the feature costs ~0% CPU when the
/// finger is still.
///
/// Voices are pre-rendered once per material (main thread). Each haptic tick
/// schedules one grain of the current profile on a bounded 4-voice mix with
/// oldest-steal. The relief height the haptics just sampled picks the grain:
/// the melodic note, or which tactile take plays.
///
/// Threading: `play` runs on the multitouch thread — one short lock around
/// the node pool, then the thread-safe `AVAudioPlayerNode.scheduleBuffer`.
/// Engine start/stop, voice rendering, and the tone EQ stay on main.
final class TextureSound {
    static let shared = TextureSound()

    /// One material's grains per profile, rendered once. Each list is picked
    /// low → high by relief height, so the same spot always sounds the same.
    private typealias VoiceSet = [SoundProfile: [AVAudioPCMBuffer]]

    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var toneEQ: AVAudioUnitEQ?
    private var nodes: [AVAudioPlayerNode] = []
    private var cursor = 0
    private var voiceStart: [Double] = []   // per node, last schedule time
    private var lastTick: Double = -1e9
    private var idleTimer: Timer?
    private var voices: [String: VoiceSet] = [:]

    private var enabled = false
    private var volume: Double = 0.8
    private var materialKey = "felt"
    private var profile: SoundProfile = .tactile
    private var tone: Double = 0.3
    private var lastPlay: CFAbsoluteTime = 0

    /// Shortest gap between scheduled grains. Feel My Mac's onsets never come
    /// closer than ~24 ms (measured from a recording); a wider gate drops
    /// notes and turns a glide into a stutter, a narrower one buzzes.
    private static let minInterval: TimeInterval = 0.024
    /// Bounded mix with oldest-steal. Four (Feel My Mac uses three) so the
    /// longer tonal/rounded tails have faded before a node is stolen —
    /// stealing a still-ringing node clicks.
    private static let maxVoices = 4
    private static let poolSize = 6
    private static let sampleRate = 44100.0
    /// Seconds of silence before the engine stops itself.
    private static let idleStopAfter = 8.0

    /// Melodic notes, low → high relief: G-major pentatonic G3 B3 D4 E4 G4 A4 B4.
    /// Fixed for every material — Feel My Mac plays the same key on Bouclé and
    /// Felt; a smoother surface just stays in the middle notes.
    private static let melodicScale: [Double] = [
        196.00, 246.94, 293.66, 329.63, 392.00, 440.00, 493.88
    ]

    private init() {}

    // MARK: - Settings (any thread; engine work hops to main)

    /// Pushes the sound state. Called from
    /// `SurfaceFeelEngine.settingsDidChange`.
    func updateSettings(enabled: Bool, volume: Double, materialKey: String,
                        profile: SoundProfile, tone: Double) {
        if Thread.isMainThread {
            applySettings(enabled: enabled, volume: volume, materialKey: materialKey,
                          profile: profile, tone: tone)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applySettings(enabled: enabled, volume: volume,
                                    materialKey: materialKey,
                                    profile: profile, tone: tone)
            }
        }
    }

    private func applySettings(enabled: Bool, volume: Double, materialKey: String,
                               profile: SoundProfile, tone: Double) {
        var shouldStop = false
        lock.lock()
        shouldStop = !enabled && self.enabled
        self.enabled = enabled
        self.volume = volume
        self.materialKey = materialKey.lowercased()
        self.profile = profile
        self.tone = tone
        if enabled {
            self.lastTick = CFAbsoluteTimeGetCurrent()
        }
        lock.unlock()

        // Sound off: build nothing. The engine and every material's voices
        // used to be created at launch whether or not sound was ever enabled.
        if enabled {
            ensureEngine()
            applyTone()
            startEngineIfNeeded()
        } else if shouldStop {
            pauseEngine()
        }
    }

    /// Main thread only.
    private func pauseEngine() {
        idleTimer?.invalidate()
        idleTimer = nil
        lock.lock()
        let eng = engine
        lock.unlock()
        eng?.pause()
    }

    /// Tone slider → master acoustic lowpass cutoff, 700 Hz … 3200 Hz.
    /// Keeps sounds soothing, organic, and gentle on the ears across the full slider range.
    private func applyTone() {
        guard let band = toneEQ?.bands.first else { return }
        band.frequency = Float(700 + tone * 2500)
    }

    private func startEngineIfNeeded() {
        lock.lock()
        guard let eng = engine else { lock.unlock(); return }
        let currentNodes = nodes
        lock.unlock()

        if !eng.isRunning {
            do {
                try eng.start()
            } catch {
                AppLogger.debug("[TextureSound] Failed to start engine: \(error)")
                return
            }
        }
        for node in currentNodes {
            node.stop()
            node.play()
        }
        armIdleTimer()
    }

    /// Idle watchdog: pauses the engine after silence so the feature costs
    /// nothing when the finger is still. Lives only while the engine runs —
    /// it used to tick once a second for the life of the process.
    /// Main thread only.
    private func armIdleTimer() {
        guard idleTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let idle = CFAbsoluteTimeGetCurrent() - self.lastTick > Self.idleStopAfter
            self.lock.unlock()
            if idle { self.pauseEngine() }
        }
        timer.tolerance = 0.5
        idleTimer = timer
    }

    // MARK: - Tick playback (multitouch thread)

    /// Schedules the current material's voice once. `h` is the relief height
    /// (0...1) the haptics just sampled — the melodic profile drifts its
    /// pitch gently with it. No-op unless enabled.
    func play(strength: HapticStrength, h: Double) {
        lock.lock()
        guard enabled, let running = engine, !nodes.isEmpty else {
            lock.unlock(); return
        }
        guard running.isRunning else {
            // Engine idled out — restart on main; this tick is skipped.
            // Refresh lastTick here so the idle watchdog doesn't stop the
            // engine again before the next tick lands.
            lastTick = CFAbsoluteTimeGetCurrent()
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEnabled else { return }
                self.startEngineIfNeeded()
            }
            return
        }
        guard let set = voices[materialKey] else { lock.unlock(); return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastPlay >= Self.minInterval,
              let grains = set[profile], !grains.isEmpty else { lock.unlock(); return }
        lastPlay = now
        lastTick = now

        let maxIdx = grains.count - 1
        let buffer = grains[min(max(Int((h * Double(maxIdx)).rounded()), 0), maxIdx)]
        let voiceLen = Double(buffer.frameLength) / Self.sampleRate

        // Bounded mix with oldest-steal.
        var active = 0
        var oldestIdx = 0
        var oldestStart = Double.infinity
        for i in 0..<nodes.count {
            let s = voiceStart[i]
            if now - s < voiceLen { active += 1 }
            if s < oldestStart { oldestStart = s; oldestIdx = i }
        }
        let idx: Int
        if active < Self.maxVoices {
            idx = cursor
            cursor = (cursor + 1) % nodes.count
        } else {
            idx = oldestIdx
        }
        voiceStart[idx] = now
        let node = nodes[idx]
        let gain = Float(volume * Self.profileGain(profile) * strengthGain(strength))
        lock.unlock()

        node.volume = gain
        if running.isRunning {
            if !node.isPlaying { node.play() }
            node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        }
    }

    private var isEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return enabled
    }

    /// One-shot voice preview for the preferences UI (main thread). Audible
    /// even when the sound toggle is off — that is the point of trying it.
    func preview(materialKey: String) {
        let playBlock = { [weak self] in
            guard let self else { return }
            self.ensureEngine()
            self.applyTone()
            self.startEngineIfNeeded()
            self.lock.lock()
            self.lastTick = CFAbsoluteTimeGetCurrent()
            guard let engine = self.engine, engine.isRunning else {
                self.lock.unlock()
                return
            }
            let set = self.voices[materialKey.lowercased()]
            let node = self.nodes.first
            let gain = Float(self.volume * 0.75 * Self.profileGain(self.profile))
            let prof = self.profile
            self.lock.unlock()
            guard let grains = set?[prof], !grains.isEmpty, let node else { return }
            let buffer = grains[grains.count / 2]
            node.volume = gain
            node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        }
        if Thread.isMainThread { playBlock() }
        else { DispatchQueue.main.async(execute: playBlock) }
    }

    // MARK: - Engine

    /// Builds the engine, renders every voice, and attaches the node pool.
    /// Main thread only.
    private func ensureEngine() {
        lock.lock()
        defer { lock.unlock() }
        guard engine == nil else { return }
        self.lastTick = CFAbsoluteTimeGetCurrent()
        let eng = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate,
                                   channels: 1)!
        for preset in Material.presets {
            voices[preset.name] = renderVoiceSet(for: preset.name)
        }
        let subMixer = AVAudioMixerNode()
        // Master attenuation: keeps peak mix well within comfortable listening headroom.
        subMixer.volume = 0.28
        let eq = AVAudioUnitEQ(numberOfBands: 1)
        if let band = eq.bands.first {
            band.filterType = .lowPass
            band.frequency = Float(700 + tone * 2500)
            band.bypass = false
        }
        eng.attach(subMixer)
        eng.attach(eq)
        eng.connect(subMixer, to: eq, format: format)
        eng.connect(eq, to: eng.mainMixerNode, format: format)
        toneEQ = eq
        for _ in 0..<Self.poolSize {
            let node = AVAudioPlayerNode()
            eng.attach(node)
            eng.connect(node, to: subMixer, format: format)
            nodes.append(node)
            voiceStart.append(-1e9)
        }
        engine = eng
    }

    private func strengthGain(_ s: HapticStrength) -> Double {
        switch s {
        case .release: return 0.30
        case .weak:    return 0.50
        case .medium:  return 0.72
        case .strong:  return 1.0
        }
    }

    // MARK: - Voice synthesis (main thread, once per material)

    /// Per-profile level so switching profiles doesn't jump in loudness
    /// (matched by RMS of a typical glide; melodic is the measured anchor).
    private static func profileGain(_ p: SoundProfile) -> Double {
        switch p {
        case .tactile: return 1.10
        case .tonal:   return 1.30   // low notes read quieter (A-weighted)
        case .rounded: return 1.22
        case .melodic: return 0.95
        }
    }

    /// The physical character of each surface. Every pitch sits in G-major
    /// pentatonic, so all profiles stay consonant with the melodic scale.
    /// The locked Feel My Mac profiles couldn't be measured; these are tuned
    /// for a soft, low-mid, click-free sound.
    private struct VoiceCharacter {
        var note: Double                          // tonal / rounded pitch (Hz)
        var knock: Double                         // tactile body pitch (Hz)
        var modes: [(ratio: Double, amp: Double)] // tactile body partials
        var decay: Double                         // tactile body τ (s)
        var grit: Double                          // tactile surface-noise mix 0...1
        var gritHz: Double                        // surface-noise lowpass (Hz)
    }

    private static func character(for key: String) -> VoiceCharacter {
        switch key.lowercased() {
        case "boucle":
            // Wool loops: a soft pluck with some fibre brush. B3.
            return VoiceCharacter(note: 246.94, knock: 246.94, modes: [(1, 1), (2.4, 0.2)],
                                  decay: 0.007, grit: 0.40, gritHz: 1500)
        case "pebbled":
            // Small stones: free-bar modes (1 : 2.76 : 5.4), barely any brush. D4.
            return VoiceCharacter(note: 293.66, knock: 587.33,
                                  modes: [(1, 1), (2.76, 0.35), (5.40, 0.12)],
                                  decay: 0.009, grit: 0.12, gritHz: 2500)
        case "finegrit":
            // Fine grains: a tiny bright body under a sandy sparkle. E4.
            return VoiceCharacter(note: 329.63, knock: 493.88, modes: [(1, 1), (2.3, 0.25)],
                                  decay: 0.003, grit: 0.60, gritHz: 2000)
        case "softgrid":
            // Rubbery ridge: a round low tap, almost no noise. A3.
            return VoiceCharacter(note: 220.00, knock: 329.63, modes: [(1, 1), (2, 0.10)],
                                  decay: 0.012, grit: 0.08, gritHz: 900)
        case "linegrid":
            // Ruled line: a clean little woodblock tick. G4.
            return VoiceCharacter(note: 392.00, knock: 493.88, modes: [(1, 1), (3, 0.18)],
                                  decay: 0.008, grit: 0.05, gritHz: 2000)
        default: // "felt"
            // Felt: a fabric brush over a muffled thump. G3.
            return VoiceCharacter(note: 196.00, knock: 220.00, modes: [(1, 1), (2, 0.15)],
                                  decay: 0.006, grit: 0.55, gritHz: 1200)
        }
    }

    /// Per-grain energy for the energy-normalized profiles: the mean of the
    /// peak-normalized melodic grains, so levels match across profiles.
    private static let grainEnergy = 55.0

    private func renderVoiceSet(for key: String) -> VoiceSet {
        let c = Self.character(for: key)
        return [
            // Struck surface: four takes (pitch ±3%, fresh grit) so a glide
            // never machine-guns one sample.
            .tactile: [0.97, 0.985, 1.0, 1.03].enumerated().map { i, detune in
                renderGrain(freq: c.knock * detune, modes: c.modes, modeDamping: 1,
                            attackMs: 1.0, decay: c.decay, grit: c.grit, gritHz: c.gritHz,
                            seed: UInt32(i + 1), duration: 0.040, energy: Self.grainEnergy)
            },
            // Warm mallet tone: sine + soft 2nd/3rd harmonics.
            .tonal: [renderGrain(freq: c.note, modes: [(1, 1), (2, 0.08), (3, 0.025)],
                                 modeDamping: 0.5, attackMs: 3.0, decay: 0.013,
                                 duration: 0.075, energy: Self.grainEnergy)],
            // Pillow: slow attack, the pitch settles from 12% sharp.
            .rounded: [renderGrain(freq: c.note, modes: [(1, 1), (2, 0.05)],
                                   modeDamping: 0.5, attackMs: 6.0, decay: 0.014,
                                   glide: 0.12, duration: 0.080, energy: Self.grainEnergy)],
            // Marimba grain per scale note, same on every material (partials
            // and decay measured from Feel My Mac).
            .melodic: Self.melodicScale.map { f in
                renderGrain(freq: f, modes: [(1, 1), (1.5, 0.215), (2, 0.132)],
                            attackMs: 1.5, decay: 0.008, duration: 0.045)
            },
        ]
    }

    /// One struck-body grain: damped sine partials plus optional lowpassed
    /// noise ("grit") for surface texture. Raised-cosine attack (no click),
    /// exponential decay, raised-cosine fade over the last 3 ms.
    /// - modeDamping: partial k decays at τ / ratio^modeDamping (0 = together).
    /// - glide: start this fraction sharp, settling over ~1.5 τ.
    /// - energy: normalize to this sum of squares instead of to `gain` peak.
    ///   Noisy grains have a high crest factor, so peak-normalizing them
    ///   leaves them several dB quieter than the tonal ones.
    private func renderGrain(freq: Double, modes: [(ratio: Double, amp: Double)],
                             modeDamping: Double = 0, attackMs: Double, decay: Double,
                             glide: Double = 0, grit: Double = 0, gritHz: Double = 1000,
                             seed: UInt32 = 1, duration: Double,
                             gain: Double = 0.78, energy: Double? = nil) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        var phase = 0.0                // fundamental phase (cycles), so glide stays continuous
        var rng = seed &* 747796405 &+ 2891336453
        var lp = 0.0
        let lpA = 1 - exp(-2 * Double.pi * gritHz / sr)
        let fadeOutFrames = max(Int(0.003 * sr), 8)
        var peak: Float = 0
        for i in 0..<count {
            let t = Double(i) / sr
            let attack = min(t / (attackMs / 1000.0), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)

            phase += freq * (1 + glide * exp(-t / (decay * 1.5))) / sr
            var body = 0.0
            for m in modes {
                let tau = decay / pow(m.ratio, modeDamping)
                body += m.amp * sin(2 * Double.pi * m.ratio * phase) * exp(-t / tau)
            }

            rng = rng &* 1664525 &+ 1013904223
            lp += lpA * (Double(rng >> 8) / Double(1 << 24) * 2 - 1 - lp)
            let s = (1 - grit) * body + grit * 2.5 * lp * exp(-t / (decay * 0.6))

            var sample = Float(s * shape)
            let remaining = count - 1 - i
            if remaining < fadeOutFrames {
                let tailFactor = Double(remaining) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * tailFactor))
            }
            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        if let energy {
            var sum: Float = 0
            for i in 0..<count { sum += ptr[i] * ptr[i] }
            let g = min((Float(energy) / max(sum, 1e-9)).squareRoot(), 0.98 / max(peak, 1e-9))
            for i in 0..<count { ptr[i] *= g }
        } else {
            normalize(ptr: ptr, count: count, peak: peak, targetGain: Float(gain))
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    private func makeBuffer(frames: Int) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate,
                                   channels: 1)!
        return AVAudioPCMBuffer(pcmFormat: format,
                                frameCapacity: AVAudioFrameCount(frames))!
    }

    private func normalize(ptr: UnsafeMutablePointer<Float>, count: Int, peak: Float, targetGain: Float = 0.85) {
        guard peak > 0.001 else { return }
        let g = (0.85 * targetGain) / peak
        for i in 0..<count { ptr[i] *= g }
    }
}
