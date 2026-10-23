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
        case .tactile:  return "Damped acoustic impulse shaped by the surface."
        case .tonal:    return "A warm resonant tone per material."
        case .rounded:  return "Softened pillowy attack, mellow warm body."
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
/// schedules the current profile's voice on a bounded 3-voice mix with
/// oldest-steal, so fast movement layers into a continuous rasp instead of
/// machine-gunning. The melodic profile plays soft grains whose pitch
/// drifts gently with the same relief height the haptics sampled.
///
/// Threading: `play` runs on the multitouch thread — one short lock around
/// the node pool, then the thread-safe `AVAudioPlayerNode.scheduleBuffer`.
/// Engine start/stop, voice rendering, and the tone EQ stay on main.
final class TextureSound {
    static let shared = TextureSound()

    /// One material's full voice set, rendered once.
    private struct VoiceSet {
        var tactile: AVAudioPCMBuffer
        var tonal: AVAudioPCMBuffer
        var rounded: AVAudioPCMBuffer
        var melodic: [AVAudioPCMBuffer]  // 10 drift grains, base → +4 semitones
        var tickLen: Double              // longest one-shot, for steal accounting
        var grainLen: Double
    }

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

    /// Shortest gap between scheduled ticks for tactile/tonal profiles.
    private static let minIntervalDefault: TimeInterval = 0.016
    /// Minimum gap for melodic profile: gives pentatonic notes room to speak musically without buzz.
    private static let minIntervalMelodic: TimeInterval = 0.040
    /// Bounded mix: Feel My Mac uses a bounded 3-voice mix with oldest-steal.
    private static let maxVoices = 3
    private static let poolSize = 6
    private static let sampleRate = 44100.0
    /// Seconds of silence before the engine stops itself.
    private static let idleStopAfter = 8.0

    /// Pentatonic scale ratios relative to material root:
    /// [0.75, 0.84375, 1.0, 1.125, 1.265625, 1.5, 1.6875, 2.0, 2.25, 2.53125]
    private static let pentatonicRatios: [Double] = [
        3.0 / 4.0,           // P4 down (e.g. 165.0 Hz for 220 Hz root)
        27.0 / 32.0,         // m7 down (e.g. 185.6 Hz)
        1.0,                 // Root (e.g. 220.0 Hz)
        9.0 / 8.0,           // M2 (e.g. 247.5 Hz)
        81.0 / 64.0,         // M3 (e.g. 278.4 Hz)
        3.0 / 2.0,           // P5 (e.g. 330.0 Hz)
        27.0 / 16.0,         // M6 (e.g. 371.25 Hz)
        2.0,                 // Octave (e.g. 440.0 Hz)
        9.0 / 4.0,           // M9 (e.g. 495.0 Hz)
        81.0 / 32.0          // M10 (e.g. 556.9 Hz)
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
        var shouldStart = false
        var shouldStop = false
        lock.lock()
        shouldStart = enabled && !self.enabled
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

        ensureEngine()
        applyTone()
        if shouldStart || enabled {
            startEngineIfNeeded()
        } else if shouldStop {
            lock.lock()
            let eng = engine
            lock.unlock()
            eng?.pause()
        }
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
        let minGap = (profile == .melodic) ? Self.minIntervalMelodic : Self.minIntervalDefault
        guard now - lastPlay >= minGap else { lock.unlock(); return }
        lastPlay = now
        lastTick = now

        var buffer: AVAudioPCMBuffer
        var voiceLen: Double
        var profileGain: Double
        switch profile {
        case .tactile:  buffer = set.tactile; voiceLen = set.tickLen; profileGain = 1.0
        case .tonal:    buffer = set.tonal; voiceLen = set.tickLen; profileGain = 0.9
        case .rounded:  buffer = set.rounded; voiceLen = set.tickLen; profileGain = 0.9
        case .melodic:
            let maxIdx = set.melodic.count - 1
            let idx = min(max(Int((h * Double(maxIdx)).rounded()), 0), maxIdx)
            buffer = set.melodic[idx]; voiceLen = set.grainLen; profileGain = 0.95
        }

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
        let gain = Float(volume * profileGain * strengthGain(strength))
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
            self.startEngineIfNeeded()
            self.lock.lock()
            self.lastTick = CFAbsoluteTimeGetCurrent()
            guard let engine = self.engine, engine.isRunning else {
                self.lock.unlock()
                return
            }
            let set = self.voices[materialKey.lowercased()]
            let node = self.nodes.first
            let gain = Float(self.volume * 0.75)
            let prof = self.profile
            self.lock.unlock()
            guard let set, let node else { return }
            let buffer: AVAudioPCMBuffer
            switch prof {
            case .tactile:  buffer = set.tactile
            case .tonal:    buffer = set.tonal
            case .rounded:  buffer = set.rounded
            case .melodic:  buffer = set.melodic[min(2, set.melodic.count - 1)]
            }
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

        // Idle watchdog: pause the engine after silence so the feature
        // costs nothing when the finger is still.
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let shouldIdle = (self.engine?.isRunning ?? false)
                && (CFAbsoluteTimeGetCurrent() - self.lastTick > Self.idleStopAfter)
            self.lock.unlock()
            if shouldIdle { self.engine?.pause() }
        }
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

    /// Acoustic physical character for each material.
    /// All frequencies are calibrated to sit comfortably in the soothing low-mid register (130 - 580 Hz),
    /// eliminating harsh transient pops and high-frequency piercing clicks.
    private struct VoiceCharacter {
        var rootFreq: Double     // Warm acoustic melodic root frequency (174 - 233 Hz)
        var tactileFreq: Double  // Damped physical contact impulse frequency (165 - 240 Hz)
        var chimeAttack: Double  // Raised-cosine attack (ms)
        var chimeDecay: Double   // Super-exponential decay (s)
        var chimeFifth: Double   // 1.5x partial overtone relative amplitude
        var chimeOctave: Double  // 2.0x partial overtone relative amplitude
    }

    private static func character(for key: String) -> VoiceCharacter {
        switch key.lowercased() {
        case "wood":
            // Benchmark beloved voice: warm acoustic marimba in A3 (165 - 557 Hz).
            return VoiceCharacter(rootFreq: 220.00, tactileFreq: 210.0,
                                  chimeAttack: 2.0, chimeDecay: 0.0115,
                                  chimeFifth: 0.215, chimeOctave: 0.132)
        case "boucle":
            // Cozy wool loops in G3 (147 - 496 Hz): soft cushioned onset, warm lush body.
            return VoiceCharacter(rootFreq: 196.00, tactileFreq: 185.0,
                                  chimeAttack: 2.4, chimeDecay: 0.0125,
                                  chimeFifth: 0.180, chimeOctave: 0.095)
        case "felt":
            // Deepest, softest, most muted flannel body in F3 (131 - 442 Hz): pillowy grand piano damper.
            return VoiceCharacter(rootFreq: 174.61, tactileFreq: 165.0,
                                  chimeAttack: 2.8, chimeDecay: 0.0135,
                                  chimeFifth: 0.120, chimeOctave: 0.060)
        case "paper":
            // Light, dry sketchbook parchment in G#3 (156 - 526 Hz): delicate warm bamboo chime.
            return VoiceCharacter(rootFreq: 207.65, tactileFreq: 220.0,
                                  chimeAttack: 2.0, chimeDecay: 0.0105,
                                  chimeFifth: 0.160, chimeOctave: 0.080)
        case "glass":
            // Serene singing bowl / warm vibraphone in Bb3 (175 - 590 Hz): pure, smooth, zero shrill ping.
            return VoiceCharacter(rootFreq: 233.08, tactileFreq: 240.0,
                                  chimeAttack: 2.5, chimeDecay: 0.0140,
                                  chimeFifth: 0.140, chimeOctave: 0.100)
        case "sand":
            // Earthy terracotta / basalt stone chime in F#3 (139 - 468 Hz): grounded mineral resonance.
            return VoiceCharacter(rootFreq: 185.00, tactileFreq: 175.0,
                                  chimeAttack: 2.2, chimeDecay: 0.0115,
                                  chimeFifth: 0.190, chimeOctave: 0.090)
        default:
            return VoiceCharacter(rootFreq: 220.00, tactileFreq: 210.0,
                                  chimeAttack: 2.0, chimeDecay: 0.0115,
                                  chimeFifth: 0.215, chimeOctave: 0.132)
        }
    }

    private func renderVoiceSet(for key: String) -> VoiceSet {
        let c = Self.character(for: key)

        // 1. Tactile: Damped acoustic physical impulse (trackpad contact tap, zero white-noise static)
        let tactile = renderAcousticTap(freq: c.tactileFreq, duration: 0.024,
                                        attackMs: 2.4, decay: 0.0075, gain: 0.68)

        // 2. Tonal: Pure mellow droplet / mallet pip (calming fundamental sine with subtle second harmonic)
        let tonal = renderMellowPip(freq: c.rootFreq, duration: 0.032,
                                    attackMs: 2.2, decay: 0.0110, gain: 0.72)

        // 3. Rounded: Pillowy soft-attack acoustic thud (deep low-frequency body, zero click or slap)
        let rounded = renderPillowyThud(freq: c.tactileFreq, duration: 0.036,
                                        attackMs: 4.5, decay: 0.0130, gain: 0.65)

        // 4. Melodic: 10 pentatonic notes shaped by surface relief, based on Wood's acoustic model
        let melodic = Self.pentatonicRatios.map { ratio -> AVAudioPCMBuffer in
            let f = c.rootFreq * ratio
            return renderMelodicChime(freq: f, duration: 0.045, attackMs: c.chimeAttack,
                                      decay: c.chimeDecay, fifthAmp: c.chimeFifth,
                                      octaveAmp: c.chimeOctave, gain: 0.78)
        }

        return VoiceSet(tactile: tactile, tonal: tonal, rounded: rounded,
                        melodic: melodic, tickLen: 0.024, grainLen: 0.045)
    }

    /// Damped acoustic contact tap: simulates the physical mechanical impulse of finger contact
    /// on a resilient surface. Uses raised-cosine onset to eliminate Dirac click spikes.
    private func renderAcousticTap(freq: Double, duration: Double = 0.024,
                                   attackMs: Double = 2.4, decay: Double = 0.0075,
                                   gain: Double = 0.68) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        var peak: Float = 0
        let fadeOutFrames = max(Int(0.003 * sr), 8)
        for i in 0..<count {
            let t = Double(i) / sr
            let attack = min(t / (attackMs / 1000.0), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            let env = exp(-t / decay) * shape

            var s = sin(2 * Double.pi * freq * t)
            s += 0.15 * sin(2 * Double.pi * 1.4 * freq * t) * exp(-t / (decay * 0.60))

            var sample = Float(s * env)
            let remaining = count - 1 - i
            if remaining < fadeOutFrames {
                let tailFactor = Double(remaining) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * tailFactor))
            }

            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        normalize(ptr: ptr, count: count, peak: peak, targetGain: Float(gain))
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    /// Mellow resonant droplet / mallet pip: a pure calming tone with gentle attack and soft decay.
    private func renderMellowPip(freq: Double, duration: Double = 0.032,
                                 attackMs: Double = 2.2, decay: Double = 0.0110,
                                 gain: Double = 0.72) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        var peak: Float = 0
        let fadeOutFrames = max(Int(0.003 * sr), 8)
        for i in 0..<count {
            let t = Double(i) / sr
            let attack = min(t / (attackMs / 1000.0), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            let env = exp(-t / decay) * shape

            var s = sin(2 * Double.pi * freq * t)
            s += 0.06 * sin(2 * Double.pi * 2.0 * freq * t) * exp(-t / (decay * 0.50))

            var sample = Float(s * env)
            let remaining = count - 1 - i
            if remaining < fadeOutFrames {
                let tailFactor = Double(remaining) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * tailFactor))
            }

            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        normalize(ptr: ptr, count: count, peak: peak, targetGain: Float(gain))
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    /// Pillowy acoustic thud: rounded attack and deep low-frequency warmth that cushions the ear.
    private func renderPillowyThud(freq: Double, duration: Double = 0.036,
                                  attackMs: Double = 4.5, decay: Double = 0.0130,
                                  gain: Double = 0.65) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        var peak: Float = 0
        let fadeOutFrames = max(Int(0.004 * sr), 12)
        for i in 0..<count {
            let t = Double(i) / sr
            let attack = min(t / (attackMs / 1000.0), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            let env = exp(-t / decay) * shape

            let s = sin(2 * Double.pi * (freq * 0.85) * t)

            var sample = Float(s * env)
            let remaining = count - 1 - i
            if remaining < fadeOutFrames {
                let tailFactor = Double(remaining) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * tailFactor))
            }

            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        normalize(ptr: ptr, count: count, peak: peak, targetGain: Float(gain))
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    /// Warm acoustic pentatonic chime: fundamental + perfect-fifth bar overtone (1.5x) + octave partial (2.0x),
    /// shaped with a gentle raised-cosine attack and organic super-exponential decay.
    /// Formulated from the benchmark Wood melodic voice.
    private func renderMelodicChime(freq: Double, duration: Double = 0.045,
                                    attackMs: Double = 2.0, decay: Double = 0.0115,
                                    fifthAmp: Double = 0.215, octaveAmp: Double = 0.132,
                                    gain: Double = 0.78) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        var peak: Float = 0
        let fadeOutFrames = max(Int(0.003 * sr), 8)
        for i in 0..<count {
            let t = Double(i) / sr
            let attack = min(t / (attackMs / 1000.0), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            let env = exp(-pow(t / decay, 1.45)) * shape

            // Acoustic resonator partials (matches Wood Melodic marimba resonance):
            var s = sin(2 * Double.pi * freq * t)
            s += fifthAmp * sin(2 * Double.pi * 1.5 * freq * t) * exp(-t / (decay * 0.70))
            s += octaveAmp * sin(2 * Double.pi * 2.0 * freq * t) * exp(-t / (decay * 0.60))

            var sample = Float(s * env)
            let remaining = count - 1 - i
            if remaining < fadeOutFrames {
                let tailFactor = Double(remaining) / Double(fadeOutFrames)
                sample *= Float(0.5 - 0.5 * cos(Double.pi * tailFactor))
            }

            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        normalize(ptr: ptr, count: count, peak: peak, targetGain: Float(gain))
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
