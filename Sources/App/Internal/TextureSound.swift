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
        case .tactile:  return "Filtered noise shaped by the surface."
        case .tonal:    return "A resonant tone per material."
        case .rounded:  return "Softened attack, mellow body."
        case .melodic:  return "Soft tonal drift that breathes with the relief."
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

    /// Shortest gap between scheduled ticks, shared across contacts.
    private static let minInterval: TimeInterval = 0.016
    /// Bounded mix: at most this many material voices overlap; the oldest is
    /// stolen past the cap.
    private static let maxVoices = 4
    private static let poolSize = 6
    private static let sampleRate = 44100.0
    /// Seconds of silence before the engine stops itself.
    private static let idleStopAfter = 8.0
    /// Gentle pitch drift, not a scale: 10 grains spanning a major third
    /// (4 semitones) above the base. Steps are ~0.4 semitones — below the
    /// threshold of "note" perception — so relief reads as a soft tonal
    /// breathing rather than an instrumental melody.
    private static let driftSemis = [0.0, 0.44, 0.89, 1.33, 1.78,
                                     2.22, 2.67, 3.11, 3.56, 4.0]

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

    /// Tone slider → master lowpass cutoff, 800 Hz … 8 kHz. Main thread only.
    private func applyTone() {
        guard let band = toneEQ?.bands.first else { return }
        band.frequency = Float(800 + tone * 7200)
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
        guard now - lastPlay >= Self.minInterval else { lock.unlock(); return }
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
            let idx = min(max(Int((h * 9).rounded()), 0), 9)
            buffer = set.melodic[idx]; voiceLen = set.grainLen; profileGain = 0.8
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
            let gain = Float(self.volume)
            let prof = self.profile
            self.lock.unlock()
            guard let set, let node else { return }
            let buffer: AVAudioPCMBuffer
            switch prof {
            case .tactile:  buffer = set.tactile
            case .tonal:    buffer = set.tonal
            case .rounded:  buffer = set.rounded
            case .melodic:  buffer = set.melodic[5]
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
        // Master attenuation: 3 stacked voices at peak UI volume would hit
        // ~2.7x and clip hard (which is what stresses speakers). 0.3 keeps
        // the worst case under 1.0 while staying clearly audible.
        subMixer.volume = 0.3
        let eq = AVAudioUnitEQ(numberOfBands: 1)
        if let band = eq.bands.first {
            band.filterType = .lowPass
            band.frequency = Float(800 + tone * 7200)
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
        case .weak:   return 0.45
        case .medium: return 0.70
        case .strong: return 1.0
        }
    }

    // MARK: - Voice synthesis (main thread, once per material)

    /// Per-material character for the four profiles.
    private struct VoiceCharacter {
        var noiseCenter: Double  // tactile bandpass center, Hz
        var toneRoot: Double     // tonal root, Hz
        var melodicBase: Double   // drift base, Hz
    }

    private static func character(for key: String) -> VoiceCharacter {
        switch key {
        case "glass":  return VoiceCharacter(noiseCenter: 4800, toneRoot: 1800, melodicBase: 587)
        case "felt":   return VoiceCharacter(noiseCenter: 420,  toneRoot: 140,  melodicBase: 220)
        case "paper":  return VoiceCharacter(noiseCenter: 2400, toneRoot: 480,  melodicBase: 330)
        case "wood":   return VoiceCharacter(noiseCenter: 900,  toneRoot: 165,  melodicBase: 262)
        case "sand":   return VoiceCharacter(noiseCenter: 6500, toneRoot: 280,  melodicBase: 392)
        default:       return VoiceCharacter(noiseCenter: 650,  toneRoot: 330,  melodicBase: 294) // boucle
        }
    }

    private func renderVoiceSet(for key: String) -> VoiceSet {
        let c = Self.character(for: key)
        let tactile = renderNoiseTick(center: c.noiseCenter, q: 1.4,
                                      duration: 0.08, gain: 0.90, attackMs: 2)
        let tonal = renderToneTick(freq: c.toneRoot, secondPartial: 0.35,
                                   duration: 0.15, decay: 0.045, gain: 0.85, attackMs: 2)
        let rounded = renderNoiseTick(center: min(c.noiseCenter, 1100), q: 1.0,
                                      duration: 0.11, gain: 0.80, attackMs: 6)
        let melodic = Self.driftSemis.map { semi -> AVAudioPCMBuffer in
            let f = c.melodicBase * pow(2.0, semi / 12.0)
            // Near-sine, slow attack, long soft body: a hum that drifts,
            // not a note that plucks. Sits underneath rather than leading.
            return renderToneTick(freq: f, secondPartial: 0.10,
                                  duration: 0.36, decay: 0.09, gain: 0.65, attackMs: 25)
        }
        return VoiceSet(tactile: tactile, tonal: tonal, rounded: rounded,
                        melodic: melodic, tickLen: 0.15, grainLen: 0.36)
    }

    /// Bandpassed-noise tick: white noise through a lowpass-minus-lowpass
    /// band, exponential decay, raised-cosine attack and smooth fade tail so buffers never click.
    private func renderNoiseTick(center: Double, q: Double, duration: Double,
                                 gain: Double, attackMs: Double) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        let bw = center / q
        let fHi = min(center + bw / 2, sr * 0.45)
        let fLo = max(center - bw / 2, 20)
        let aHi = Float(1 - exp(-2 * Double.pi * fHi / sr))
        let aLo = Float(1 - exp(-2 * Double.pi * fLo / sr))
        var lpHi: Float = 0, lpLo: Float = 0
        var lcg = UInt64(0x12345678)

        var peak: Float = 0
        let fadeOutFrames = max(Int(0.005 * sr), 16)
        for i in 0..<count {
            let t = Double(i) / sr
            // Deterministic white noise (LCG) — stable previews.
            lcg = lcg &* 6364136223846793005 &+ 1442695040888963407
            let w32 = UInt32(truncatingIfNeeded: lcg >> 32)
            let white = Float(w32) / Float(UInt32.max) * 2 - 1
            lpHi += aHi * (white - lpHi)
            lpLo += aLo * (white - lpLo)
            let band = lpHi - lpLo
            let env = exp(-t / (duration * 0.38))
            let attack = min(t / (attackMs / 1000), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            var sample = Float(Double(band) * env * shape)

            // Smooth cosine fade tail in final 5ms prevents interruption clicks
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

    /// Decaying sine (+ second partial) tick with a raised-cosine attack and smooth fade tail.
    private func renderToneTick(freq: Double, secondPartial: Double,
                                duration: Double, decay: Double, gain: Double,
                                attackMs: Double, detuneCents: Double = 0) -> AVAudioPCMBuffer {
        let sr = Self.sampleRate
        let count = Int(duration * sr)
        let buffer = makeBuffer(frames: count)
        let ptr = buffer.floatChannelData![0]

        let f = freq * pow(2.0, detuneCents / 1200.0)
        var peak: Float = 0
        let fadeOutFrames = max(Int(0.005 * sr), 16)
        for i in 0..<count {
            let t = Double(i) / sr
            let env = exp(-t / decay)
            let attack = min(t / (attackMs / 1000), 1.0)
            let shape = 0.5 - 0.5 * cos(Double.pi * attack)
            var s = sin(2 * Double.pi * f * t)
            s += secondPartial * sin(2 * Double.pi * f * 2 * t) * exp(-t / (decay * 0.5))
            var sample = Float(s * env * shape)

            // Smooth cosine fade tail in final 5ms prevents interruption clicks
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
