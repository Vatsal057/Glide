import AVFoundation
import Foundation

// ─────────────────────────────────────────────
// MARK: - TextureSound
// ─────────────────────────────────────────────

/// Procedural "voice" for each surface material — the sound half of Surface
/// Feel, Snick-style. Every material owns one short synthesized tick buffer
/// (rendered once on the main thread); each haptic tick schedules it on a
/// small round-robin pool of player nodes, so fast movement layers into a
/// continuous rasp instead of machine-gunning a single node.
///
/// Threading: `play` runs on the multitouch thread — one short lock around
/// the node pool, then the thread-safe `AVAudioPlayerNode.scheduleBuffer`.
/// Engine start/stop and voice rendering stay on the main thread.
final class TextureSound {
    static let shared = TextureSound()

    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var nodes: [AVAudioPlayerNode] = []
    private var cursor = 0
    private var voices: [String: AVAudioPCMBuffer] = [:]

    private var enabled = false
    private var volume: Double = 0.8
    private var materialKey = "felt"
    private var lastPlay: CFAbsoluteTime = 0

    /// Shortest gap between scheduled ticks, shared across contacts.
    private static let minInterval: TimeInterval = 0.018
    private static let poolSize = 6
    private static let sampleRate = 44100.0

    private init() {}

    // MARK: - Settings (any thread; engine work hops to main)

    /// Pushes the sound state. Called from
    /// `SurfaceFeelEngine.settingsDidChange`.
    func updateSettings(enabled: Bool, volume: Double, materialKey: String) {
        if Thread.isMainThread {
            applySettings(enabled: enabled, volume: volume, materialKey: materialKey)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applySettings(enabled: enabled, volume: volume,
                                    materialKey: materialKey)
            }
        }
    }

    private func applySettings(enabled: Bool, volume: Double, materialKey: String) {
        var shouldStart = false
        var shouldStop = false
        lock.lock()
        shouldStart = enabled && !self.enabled
        shouldStop = !enabled && self.enabled
        self.enabled = enabled
        self.volume = volume
        self.materialKey = materialKey.lowercased()
        lock.unlock()

        if shouldStart {
            ensureEngine()
            try? engine?.start()
        } else if shouldStop {
            engine?.stop()
        }
    }

    // MARK: - Tick playback (multitouch thread)

    /// Schedules the current material's voice once. No-op unless enabled.
    func play(strength: HapticStrength) {
        lock.lock()
        guard enabled,
              let running = engine, running.isRunning,
              let voice = voices[materialKey] else {
            lock.unlock()
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastPlay >= Self.minInterval else { lock.unlock(); return }
        lastPlay = now
        let node = nodes[cursor]
        cursor = (cursor + 1) % nodes.count
        let gain = Float(volume * strengthGain(strength))
        lock.unlock()

        node.volume = gain
        if !node.isPlaying { node.play() }
        node.scheduleBuffer(voice, at: nil, options: .interrupts)
    }

    /// One-shot voice preview for the preferences UI (main thread). Audible
    /// even when the sound toggle is off — that is the point of trying it.
    func preview(materialKey: String) {
        let playBlock = { [weak self] in
            guard let self else { return }
            self.ensureEngine()
            if self.engine?.isRunning == false { try? self.engine?.start() }
            self.lock.lock()
            let voice = self.voices[materialKey.lowercased()]
            let node = self.nodes.first
            let gain = Float(self.volume)
            self.lock.unlock()
            guard let voice, let node else { return }
            node.volume = gain
            if !node.isPlaying { node.play() }
            node.scheduleBuffer(voice, at: nil, options: .interrupts)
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
        let eng = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate,
                                   channels: 1)!
        for preset in Material.presets {
            voices[preset.name] = renderVoice(for: preset.name)
        }
        for _ in 0..<Self.poolSize {
            let node = AVAudioPlayerNode()
            eng.attach(node)
            eng.connect(node, to: eng.mainMixerNode, format: format)
            nodes.append(node)
        }
        engine = eng
    }

    private func strengthGain(_ s: HapticStrength) -> Double {
        switch s {
        case .weak:   return 0.45
        case .medium: return 0.70
        case .strong: return 1.0
        }
    }

    // MARK: - Voice synthesis

    /// One recipe per material: a decaying sine "body" plus filtered-noise
    /// "grit". Hand-tuned by spec; adjust freely.
    private struct VoiceRecipe {
        var duration: Double
        var toneFreq: Double     // Hz, 0 = no tone
        var toneDecay: Double    // seconds (exponential tau)
        var toneGain: Double
        var noiseCutoff: Double  // Hz, one-pole lowpass on white noise
        var noiseHighpass: Double // Hz, 0 = off (subtractive)
        var noiseGain: Double
        var secondBumpAt: Double // seconds, 0 = off
        var secondBumpGain: Double
    }

    private static func recipe(for key: String) -> VoiceRecipe {
        switch key {
        case "glass":
            // Soft high ping, almost no grit.
            return VoiceRecipe(duration: 0.09, toneFreq: 2400, toneDecay: 0.012,
                               toneGain: 0.30, noiseCutoff: 6000, noiseHighpass: 3000,
                               noiseGain: 0.05, secondBumpAt: 0, secondBumpGain: 0)
        case "felt":
            // Muted low thud.
            return VoiceRecipe(duration: 0.11, toneFreq: 0, toneDecay: 0.02,
                               toneGain: 0, noiseCutoff: 320, noiseHighpass: 0,
                               noiseGain: 0.55, secondBumpAt: 0, secondBumpGain: 0)
        case "paper":
            // Dry mid scratch.
            return VoiceRecipe(duration: 0.08, toneFreq: 0, toneDecay: 0.02,
                               toneGain: 0, noiseCutoff: 2200, noiseHighpass: 700,
                               noiseGain: 0.50, secondBumpAt: 0, secondBumpGain: 0)
        case "wood":
            // Woody knock: low body + click transient.
            return VoiceRecipe(duration: 0.10, toneFreq: 175, toneDecay: 0.035,
                               toneGain: 0.60, noiseCutoff: 5000, noiseHighpass: 1500,
                               noiseGain: 0.22, secondBumpAt: 0, secondBumpGain: 0)
        case "sand":
            // Gritty hiss.
            return VoiceRecipe(duration: 0.07, toneFreq: 0, toneDecay: 0.02,
                               toneGain: 0, noiseCutoff: 9000, noiseHighpass: 4000,
                               noiseGain: 0.42, secondBumpAt: 0, secondBumpGain: 0)
        default: // "boucle"
            // Soft lumpy thump with a smaller echo bump.
            return VoiceRecipe(duration: 0.13, toneFreq: 420, toneDecay: 0.05,
                               toneGain: 0.38, noiseCutoff: 900, noiseHighpass: 0,
                               noiseGain: 0.30, secondBumpAt: 0.045,
                               secondBumpGain: 0.22)
        }
    }

    /// Renders one voice into a mono float buffer. Main thread only.
    private func renderVoice(for key: String) -> AVAudioPCMBuffer {
        let r = Self.recipe(for: key)
        let sr = Self.sampleRate
        let count = Int(r.duration * sr)
        let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                      frameCapacity: AVAudioFrameCount(count))!
        let ptr = buffer.floatChannelData![0]

        var lp: Float = 0    // lowpass state, noise path
        var lpHP: Float = 0  // second lowpass, for the subtractive highpass
        let aLP = Float(1 - exp(-2 * Double.pi * r.noiseCutoff / sr))
        let aHP: Float = r.noiseHighpass > 0
            ? Float(1 - exp(-2 * Double.pi * r.noiseHighpass / sr)) : 0

        var peak: Float = 0
        for i in 0..<count {
            let t = Double(i) / sr
            var s = 0.0

            if r.toneFreq > 0 {
                s += sin(2 * Double.pi * r.toneFreq * t)
                    * exp(-t / r.toneDecay) * r.toneGain
            }
            if r.secondBumpAt > 0, t >= r.secondBumpAt {
                let tb = t - r.secondBumpAt
                s += sin(2 * Double.pi * r.toneFreq * tb)
                    * exp(-tb / (r.toneDecay * 0.7)) * r.secondBumpGain
            }
            let white = Float.random(in: -1...1)
            lp += aLP * (white - lp)
            var grit = lp
            if r.noiseHighpass > 0 {
                lpHP += aHP * (white - lpHP)
                grit = lp - lpHP
            }
            let noiseEnv = exp(-t / (r.duration * 0.45))
            s += Double(grit) * noiseEnv * r.noiseGain

            // 2 ms raised-cosine attack, so buffers never click.
            let attack = min(t / 0.002, 1.0)
            let sample = Float(s * (0.5 - 0.5 * cos(Double.pi * attack)))
            ptr[i] = sample
            peak = max(peak, abs(sample))
        }
        if peak > 0.001 {
            let g = 0.85 / peak
            for i in 0..<count { ptr[i] *= g }
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }
}
