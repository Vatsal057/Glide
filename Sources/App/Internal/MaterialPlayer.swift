import Foundation

// ─────────────────────────────────────────────
// MARK: - TextureRenderParams
// ─────────────────────────────────────────────

/// The per-frame render parameters for the texture layer. Built on the main
/// thread from `SurfaceFeelSettings`, snapshotted for the multitouch thread
/// inside `SurfaceFeelSnapshot`.
struct TextureRenderParams: Equatable {
    /// Material key for `HapticField.sample` ("felt", "bouclé", …).
    var fieldKey: String = "felt"
    /// 0...1 — scales relief amplitude (roughness of the surface).
    var roughness: Double = 1.0
    /// 0.5...2 — divides the tooth spacing (pattern density).
    var patternSpacing: Double = 1.0
    /// App force units 0.10...19.00 — relief below this stays silent.
    var minForce: Double = 0.10
    /// App force units 0.10...19.00 — full-scale reference for strength.
    var maxForce: Double = 19.0
    /// 0 (crisp) ... 1 (soft) — temporal smoothing of the relief signal.
    /// Crisp follows the field instantly; soft lengthens each transient.
    var softResponse: Double = 0.35
}

// ─────────────────────────────────────────────
// MARK: - MaterialPlayer
// ─────────────────────────────────────────────

/// Turns millimetres of finger travel into actuator pulses for one material.
///
/// The renderer is a position-sampled field driving distance-spaced pulse
/// trains: a tooth accumulator gates pulses on *travel* (so slow fingers
/// keep spatial registration), and each emitted tick samples the material's
/// relief field (`HapticField`) at the finger's position to pick the pulse
/// strength. Relief at/above 0.85 reserves the strong tap — the actuator's
/// strongest standard pattern.
///
/// Keeps one small state record per contact so each finger gets its own
/// tooth phase, pressure calibration, and relief smoothing. Everything here
/// runs on the multitouch thread: no locks, no main-thread hops, no
/// per-frame allocations beyond dictionary bookkeeping.
final class MaterialPlayer {

    private struct ContactState {
        var accumulator = TickAccumulator()
        var lastX: Float = 0
        var lastY: Float = 0
        var hasLastPosition = false
        var strengthIndex = 0
        var ticksInBurst = 0
        var swallowedTeeth = 0
        /// Smoothed relief height (soft-response transient shaping).
        var lastH: Float = 0
        // Pressure (Q1): rolling per-contact calibration of touch size.
        var sizeSmoothed: Float = 0
        var sizeMin: Float = 0
        var sizeMax: Float = 0
        var frameID: UInt64 = 0
    }

    /// Hard cap on tracked contacts (mirrors the NEXT-STEPS fixed-buffer rule).
    private static let maxContacts = 32

    /// Relief height at/above this reserves the strong tap.
    private static let strongTapThreshold: Float = 0.85
    /// App force full-scale: relief h maps to h × forceScale force units.
    private static let forceScale = 19.0

    private var contacts: [Int32: ContactState] = [:]
    private var frameID: UInt64 = 0
    private let engine = HapticEngine.shared

    /// Starts a new frame. Call once per MT frame, then `consume` once per
    /// contact, then `endFrame`.
    func beginFrame() {
        frameID &+= 1
    }

    /// Feeds one contact's new position (normalised 0...1 coordinates).
    /// `hapticsOn` gates the actuator pulses; the texture voice plays
    /// whenever its own toggle is on, independent of the haptic master.
    func consume(contactID: Int32, x: Float, y: Float, size: Float,
                 mmPerUnitX: Double, mmPerUnitY: Double,
                 material: Material, intensity: Double, pressSizeScaling: Bool,
                 render: TextureRenderParams,
                 hapticsOn: Bool, timestamp: TimeInterval) {
        var st = contacts[contactID] ?? ContactState()
        st.frameID = frameID

        // ── Pressure calibration: rolling per-contact min/max of touch size,
        //    adapting slowly so grip changes recalibrate within seconds.
        if !st.hasLastPosition {
            st.sizeSmoothed = size
            st.sizeMin = size
            st.sizeMax = size
        } else {
            let sm = st.sizeSmoothed + (size - st.sizeSmoothed) * 0.25
            var mn = min(st.sizeMin, sm)
            var mx = max(st.sizeMax, sm)
            mn += (sm - mn) * 0.002
            mx += (sm - mx) * 0.002
            st.sizeSmoothed = sm
            st.sizeMin = mn
            st.sizeMax = mx
        }

        // ── Travel in millimetres.
        var deltaMM = 0.0
        var dirFactor = 1.0
        if st.hasLastPosition {
            let dx = Double(x - st.lastX) * mmPerUnitX
            let dy = Double(y - st.lastY) * mmPerUnitY
            deltaMM = (dx * dx + dy * dy).squareRoot()

            // Directional grain anisotropy:
            // For directional textures like wood (horizontal grain bands),
            // moving vertically across grain crosses ridges (higher effective travel),
            // while moving horizontally along grain feels smoother.
            if render.fieldKey == "wood" && deltaMM > 0.001 {
                let absX = abs(dx)
                let absY = abs(dy)
                let total = absX + absY
                if total > 0.0001 {
                    let crossRatio = absY / total // 1.0 = across grain, 0.0 = along grain
                    dirFactor = 0.70 + 0.65 * crossRatio
                }
            }
        }
        st.lastX = x
        st.lastY = y
        st.hasLastPosition = true

        // ── Tooth for this material, scaled by the pattern-spacing control.
        var cfg = TickConfiguration()
        cfg.stepSize = max(material.toothMM / max(render.patternSpacing, 0.1), 0.5)
        cfg.maximumTickRate = max(material.maxTickRate, 1)
        cfg.maximumTicksPerSample = 3
        cfg.attenuationVelocity = 400  // fast swipes tick softer, not harder
        cfg.idleTimeout = 2.0          // Give ample time for finger pauses during single-finger cursor movement
        st.accumulator.configuration = cfg

        defer { contacts[contactID] = st }
        guard deltaMM > 0 else { return }

        // ── Jitter: perturb the fed distance so tooth spacing feels irregular
        //    (stick-slip is stochastic, not metronomic).
        var fed = deltaMM * dirFactor
        if material.jitter > 0 {
            let j = (Double.random(in: 0...1) * 2 - 1) * material.jitter
            fed = max(fed * (1 + j), 0)
        }

        let outcome = st.accumulator.consume(delta: fed, timestamp: timestamp,
                                             phase: .active)
        guard outcome.count > 0 else { return }

        // ── Burst: swallow teeth after each cluster to carve the silent gap.
        var emitCount = outcome.count
        if st.swallowedTeeth > 0 {
            let swallowed = min(emitCount, st.swallowedTeeth)
            st.swallowedTeeth -= swallowed
            emitCount -= swallowed
        }

        let presetStrengths = material.effectiveStrengths
        for _ in 0..<emitCount {
            // ── Sample the relief field at the finger's position.
            let (h, _) = HapticField.sample(material: render.fieldKey, x: x, y: y)

            // ── Soft response: temporal smoothing of the relief signal.
            //    Crisp follows the field instantly; soft lengthens each
            //    material-specific transient. The minimum movement distance
            //    (the tooth gate above) is unchanged.
            let hs: Float
            if render.softResponse > 0.01 {
                let a = Float(render.softResponse) * 0.7
                hs = st.lastH * a + h * (1 - a)
            } else {
                hs = h
            }
            st.lastH = hs

            // ── Roughness scales the relief amplitude; the audio follows the
            //    same scaled sample.
            let hr = hs * Float(0.35 + 0.65 * render.roughness)

            // ── App force units; the ceiling acts as sensitivity: a lower
            //    maximum force drives a hotter response.
            let force = Double(hr) * Self.forceScale

            // ── Minimum force: relief below the floor stays silent.
            guard force >= render.minForce else { continue }

            // ── Strength from the force map and material preset rhythm.
            let norm = min(force / max(render.maxForce, 0.1), 1)
            var strength: HapticStrength
            if hr >= Self.strongTapThreshold {
                strength = .strong
            } else if norm >= 0.28 {
                strength = .medium
            } else {
                strength = .weak
            }

            let presetPreferred = presetStrengths[st.strengthIndex % presetStrengths.count]
            st.strengthIndex += 1
            if presetPreferred == .strong && hr > 0.55 {
                strength = .strong
            } else if presetPreferred == .medium && strength == .weak && hr > 0.18 {
                strength = .medium
            }

            if pressSizeScaling {
                let pressure = pressure01(smoothed: st.sizeSmoothed,
                                          minimum: st.sizeMin, maximum: st.sizeMax)
                strength = pressureBiased(strength, pressure: pressure)
            }
            strength = intensityCapped(strength, intensity: intensity)
            if outcome.isAttenuated { strength = weakened(strength) }
            if hapticsOn { engine.pulse(strength) }
            // The texture's voice, if enabled — one short lock inside. It
            // follows the same relief sample, even when haptics are off.
            TextureSound.shared.play(strength: strength, h: Double(hr))
        }

        if material.burst > 1 {
            st.ticksInBurst += emitCount
            if st.ticksInBurst >= material.burst {
                st.ticksInBurst = 0
                st.swallowedTeeth = max(material.burstGapTeeth, 1)
            }
        }
    }

    /// Ends the frame: drops contacts that lifted (didn't appear this frame).
    /// The common case (no lifts) leaves storage untouched.
    func endFrame() {
        let id = frameID
        var hasStale = false
        for state in contacts.values where state.frameID != id {
            hasStale = true
            break
        }
        if hasStale {
            contacts = contacts.filter { $0.value.frameID == id }
        }
        if contacts.count > Self.maxContacts {
            let keep = contacts.sorted { $0.value.frameID > $1.value.frameID }
                .prefix(Self.maxContacts)
            contacts = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    /// Drops all contact state (all fingers lifted, or feature disabled).
    func reset() {
        contacts.removeAll(keepingCapacity: true)
    }

    // MARK: Strength shaping

    /// Normalised press 0...1 from the rolling size calibration.
    private func pressure01(smoothed: Float, minimum: Float, maximum: Float) -> Double {
        let span = maximum - minimum
        guard span > 0.35 else { return 0.5 }
        return Double(min(max((smoothed - minimum) / span, 0), 1))
    }

    /// Firmer press shifts the pick one step stronger; light press weaker.
    private func pressureBiased(_ s: HapticStrength, pressure: Double) -> HapticStrength {
        switch s {
        case .release: return .release
        case .weak:   return pressure > 0.66 ? .medium : .weak
        case .medium: return pressure > 0.66 ? .strong : (pressure < 0.33 ? .weak : .medium)
        case .strong: return pressure < 0.33 ? .medium : .strong
        }
    }

    /// Intensity is a ceiling on how strong texture pulses may get.
    private func intensityCapped(_ s: HapticStrength, intensity: Double) -> HapticStrength {
        let ceiling: HapticStrength =
            intensity < 0.34 ? .weak : (intensity < 0.67 ? .medium : .strong)
        return min(s, ceiling)
    }

    /// Fast movement ticks softer rather than harder.
    private func weakened(_ s: HapticStrength) -> HapticStrength {
        switch s {
        case .release: return .release
        case .weak:   return .weak
        case .medium: return .weak
        case .strong: return .medium
        }
    }
}
