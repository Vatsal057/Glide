import SwiftUI

// ─────────────────────────────────────────────
// MARK: - FeelTab — the Material Lab
// ─────────────────────────────────────────────
//
// Surface Feel as a lab: one material for the whole trackpad, a live
// haptic response map (the exact field the renderer samples), four sound
// profiles, and an advanced page for hardware, force ceiling, and temporal
// response.
//
// Every binding `get` reads live from `store.surfaceFeel` — a captured
// value makes toggles snap back off, because SwiftUI reconciles the
// control against a stale `get`.

struct FeelTab: View {
    @EnvironmentObject var store: PreferencesStore

    private var settings: SurfaceFeelSettings { store.surfaceFeel }

    @State private var page = 0  // 0 Material · 1 Audio · 2 Advanced

    // Lab palette (the tab renders dark, like lab equipment).
    private let cardFill = Color(red: 0.105, green: 0.105, blue: 0.125)
    private let cardStroke = Color.white.opacity(0.08)
    private let accent = Color(red: 0.70, green: 0.40, blue: 1.0)
    private let accentSoft = Color(red: 0.70, green: 0.40, blue: 1.0).opacity(0.16)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                outputStrip

                if settings.enabled && !store.hapticFeedbackEnabled {
                    soundOnlyNote
                }

                Picker("Section", selection: $page) {
                    Text("Material").tag(0)
                    Text("Audio").tag(1)
                    Text("Advanced").tag(2)
                }
                .pickerStyle(.segmented)

                if page == 0 {
                    materialPage
                } else if page == 1 {
                    audioPage
                } else {
                    advancedPage
                }
            }
            .padding()
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Output strip

    private var outputStrip: some View {
        HStack(spacing: 12) {
            outputCard(
                title: "Haptic output",
                active: settings.enabled,
                toggle: hapticOutputBinding
            )
            outputCard(
                title: "Audio output",
                active: settings.soundEnabled,
                toggle: audioOutputBinding
            )
        }
    }

    private func outputCard(title: String, active: Bool,
                            toggle: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(active ? "Active" : "Off")
                    .font(.subheadline)
                    .foregroundColor(active ? .green : .secondary)
            }
            Spacer()
            Toggle(title, isOn: toggle)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(cardStroke, lineWidth: 1))
    }

    private var soundOnlyNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(settings.soundEnabled
                 ? "Haptic feedback is off in General — you'll hear the texture but feel nothing."
                 : "Haptic feedback is off in General, so the texture is silent. Turn on Audio output above to hear it without the buzz.")
                .font(.callout)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Turn on") { store.updateHapticFeedback(true) }
                .font(.callout)
        }
        .padding(12)
        .background(Color.orange.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Material page

    private var materialPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            featuredCard
            surfaceGrid
            labCard {
                VStack(spacing: 12) {
                    sliderRow(title: "Surface roughness",
                              value: roughnessBinding, range: 0...1,
                              format: { "\(Int(($0 * 100).rounded()))%" })
                    sliderRow(title: "Pattern spacing",
                              value: spacingBinding, range: 0.5...2,
                              format: { String(format: "%.2fx", $0) })
                }
            }
        }
    }

    private var featuredCard: some View {
        let key = settings.material.lowercased()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(key.capitalized)
                        .font(.title3.weight(.semibold))
                    Text(HapticField.descriptor(for: key))
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text("HAPTIC RESPONSE MAP")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(accentSoft)
                    .clipShape(Capsule(style: .continuous))
            }
            ResponseMapView(materialKey: key)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(cardStroke, lineWidth: 1))
            Text("Brightness is force, pale bloom is softness, and feature size is real spacing. Orange marks Strong Tap-eligible relief.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(specLine)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(cardStroke, lineWidth: 1))
    }

    private var specLine: String {
        let mat = Material.preset(named: settings.material) ?? .felt
        return String(format: "force %.2f–%.2f · grain %.1f mm · ≤%.0f/s",
                      settings.minForce, settings.maxForce,
                      mat.toothMM, mat.maxTickRate)
    }

    private var surfaceGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SURFACE")
                .font(.caption2.weight(.bold))
                .foregroundColor(.secondary)
            Text("Choose the surface and its spatial character. The visible map is the field sampled by the haptic renderer.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)],
                      spacing: 12) {
                ForEach(Material.presets, id: \.name) { preset in
                    surfaceCard(name: preset.name,
                                isSelected: settings.material.lowercased() == preset.name)
                }
            }
        }
    }

    private func surfaceCard(name: String, isSelected: Bool) -> some View {
        Button {
            store.updateSurfaceFeel { $0.material = name }
            auditionMaterial(name)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let img = TextureArt.image(for: name) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.white.opacity(0.05)
                    }
                }
                .frame(height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                HStack(spacing: 6) {
                    Text(name.capitalized)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(accent)
                    }
                }
            }
            .padding(10)
            .background(cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? accent : cardStroke,
                        lineWidth: isSelected ? 2.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Card-tap audition: walk the relief weak → strong, plus the voice.
    private func auditionMaterial(_ name: String) {
        if store.hapticFeedbackEnabled {
            for i in 0..<10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.09) { [weak store] in
                    guard let store, store.hapticFeedbackEnabled else { return }
                    let h = Float(i) / 9
                    HapticEngine.shared.pulse(h >= 0.85 ? .strong : h >= 0.45 ? .medium : .weak)
                }
            }
        }
        TextureSound.shared.preview(materialKey: name)
    }

    // MARK: - Audio page

    private var audioPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Material sounds render on one lightweight engine with an independent level.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            labCard {
                Toggle(isOn: audioOutputBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Material sound")
                            .font(.headline)
                        Text("Follows the same procedural response as the surface, even when haptics are off.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)],
                      spacing: 12) {
                ForEach(SoundProfile.allCases, id: \.rawValue) { profile in
                    profileCard(profile,
                                isSelected: settings.resolvedAudioProfile == profile)
                }
            }

            labCard {
                VStack(spacing: 12) {
                    sliderRow(title: "Volume",
                              value: volumeBinding, range: 0...1,
                              format: { "\(Int(($0 * 100).rounded()))%" })
                    sliderRow(title: "Tone",
                              value: toneBinding, range: 0...1,
                              format: { $0 < 0.34 ? "Low" : $0 < 0.67 ? "Mid" : "High" })
                }
            }

            Text("Continuous material uses a bounded three-voice mix; the engine sleeps when the finger is still.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func profileCard(_ profile: SoundProfile, isSelected: Bool) -> some View {
        Button {
            store.updateSurfaceFeel { $0.audioProfile = profile.rawValue }
            TextureSound.shared.preview(materialKey: settings.material)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                WaveformThumb(profile: profile)
                    .frame(height: 44)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                HStack(spacing: 6) {
                    Text(profile.displayName)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(accent)
                    }
                }
                Text(profile.blurb)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? accent : cardStroke,
                        lineWidth: isSelected ? 2.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Advanced page

    private var advancedPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hardware selection, output ceiling, and temporal response.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            labCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("HARDWARE")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.secondary)
                    HStack {
                        Text("Trackpad")
                        Spacer()
                        Text("Built-in Trackpad")
                            .foregroundColor(.secondary)
                    }
                    .font(.callout)
                    Divider()
                        .background(cardStroke)
                    Button("Restore defaults") { store.resetSurfaceFeel() }
                        .font(.callout)
                }
            }

            labCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("RESPONSE")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.secondary)
                    sliderRow(title: "Minimum force",
                              value: minForceBinding, range: 0.10...19.00,
                              format: { String(format: "%.2f", $0) })
                    sliderRow(title: "Maximum force",
                              value: maxForceBinding, range: 0.10...19.00,
                              format: { String(format: "%.2f", $0) })
                    if settings.maxForce >= 18.99 {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text("Maximum ceiling selected. Strong relief uses the protected Strong Tap pattern — Apple's strongest standard tap — without taking over system clicks.")
                                .font(.caption)
                                .foregroundColor(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Crisp")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: softResponseBinding, in: 0...1)
                            Text("Soft")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Text("Soft response")
                            .font(.callout)
                        Text("Crisp changes faster; Soft lengthens the material-specific transient. The minimum movement distance is unchanged.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: - Shared pieces

    private func labCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(cardStroke, lineWidth: 1))
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>,
                           format: @escaping (Double) -> String) -> some View {
        HStack {
            Text(title)
                .frame(minWidth: 118, alignment: .leading)
            Slider(value: value, in: range)
            Text(format(value.wrappedValue))
                .frame(minWidth: 52, alignment: .trailing)
                .foregroundColor(.secondary)
        }
        .font(.callout)
    }

    // MARK: - Bindings (all `get`s read live from `store.surfaceFeel`)

    private var hapticOutputBinding: Binding<Bool> {
        Binding(
            get: { store.surfaceFeel.enabled },
            set: { val in store.updateSurfaceFeel { $0.enabled = val } }
        )
    }

    private var audioOutputBinding: Binding<Bool> {
        Binding(
            get: { store.surfaceFeel.soundEnabled },
            set: { val in store.updateSurfaceFeel { $0.soundEnabled = val } }
        )
    }

    private var roughnessBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.roughness },
            set: { val in store.updateSurfaceFeel { $0.roughness = val } }
        )
    }

    private var spacingBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.patternSpacing },
            set: { val in store.updateSurfaceFeel { $0.patternSpacing = val } }
        )
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.soundVolume },
            set: { val in store.updateSurfaceFeel { $0.soundVolume = val } }
        )
    }

    private var toneBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.tone },
            set: { val in store.updateSurfaceFeel { $0.tone = val } }
        )
    }

    private var minForceBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.minForce },
            set: { val in store.updateSurfaceFeel { $0.minForce = val } }
        )
    }

    private var maxForceBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.maxForce },
            set: { val in store.updateSurfaceFeel { $0.maxForce = val } }
        )
    }

    private var softResponseBinding: Binding<Double> {
        Binding(
            get: { store.surfaceFeel.softResponse },
            set: { val in store.updateSurfaceFeel { $0.softResponse = val } }
        )
    }
}

// ─────────────────────────────────────────────
// MARK: - ResponseMapView
// ─────────────────────────────────────────────

/// The haptic response map: the material's relief field rendered as the
/// renderer sees it. Brightness is force, pale bloom is softness, orange
/// marks Strong Tap-eligible relief (h ≥ 0.85).
private struct ResponseMapView: View {
    let materialKey: String

    private let nx = 96
    private let ny = 60

    var body: some View {
        Canvas { ctx, size in
            let cw = size.width / CGFloat(nx)
            let ch = size.height / CGFloat(ny)
            for j in 0..<ny {
                for i in 0..<nx {
                    let x = (Float(i) + 0.5) / Float(nx)
                    let y = (Float(j) + 0.5) / Float(ny)
                    let (h, soft) = HapticField.sample(material: materialKey, x: x, y: y)
                    let rect = CGRect(x: CGFloat(i) * cw, y: CGFloat(j) * ch,
                                      width: cw + 0.5, height: ch + 0.5)
                    ctx.fill(Path(rect), with: .color(mapColor(h: h, soft: soft)))
                }
            }
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .background(Color(red: 0.04, green: 0.02, blue: 0.07))
    }

    private func mapColor(h: Float, soft: Float) -> Color {
        if h >= 0.85 {
            return Color(red: 0.98, green: 0.55, blue: 0.18)
        }
        let t = Double(h)
        let r: Double, g: Double, b: Double
        if t < 0.5 {
            let u = t / 0.5
            r = 0.06 + 0.30 * u
            g = 0.02 + 0.08 * u
            b = 0.10 + 0.45 * u
        } else {
            let u = (t - 0.5) / 0.5
            r = 0.36 + 0.55 * u
            g = 0.10 + 0.25 * u
            b = 0.55 + 0.30 * u
        }
        let bloom = Double(soft) * t * 0.5
        return Color(red: r + (0.96 - r) * bloom,
                     green: g + (0.82 - g) * bloom,
                     blue: b + (0.99 - b) * bloom)
    }
}

// ─────────────────────────────────────────────
// MARK: - WaveformThumb
// ─────────────────────────────────────────────

/// Stylized waveform thumbnail for a sound profile card.
private struct WaveformThumb: View {
    let profile: SoundProfile

    var body: some View {
        Canvas { ctx, size in
            let n = 72
            var path = Path()
            for i in 0..<n {
                let t = Double(i) / Double(n - 1)
                let v = sample(t)
                let p = CGPoint(x: t * size.width,
                                y: size.height / 2 - v * size.height * 0.42)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            ctx.stroke(path, with: .color(Color(red: 0.70, green: 0.40, blue: 1.0)),
                       lineWidth: 1.5)
        }
    }

    private func sample(_ t: Double) -> Double {
        switch profile {
        case .tactile:
            // Jagged noise burst, fast decay.
            return (lcgNoise(Int(t * 1000), seed: 3) * 0.9) * exp(-t * 7)
        case .tonal:
            // Clean resonant decay.
            return sin(t * 22 * .pi) * exp(-t * 3.5)
        case .rounded:
            // Slow attack, mellow.
            let attack = smoothstep(0, 0.3, t)
            return sin(t * 14 * .pi) * attack * exp(-t * 3)
        case .melodic:
            // Three pitched plucks.
            let p1 = sin(t * 30 * .pi) * exp(-t * 9)
            let p2 = sin((t - 0.33) * 38 * .pi) * exp(-max(0, t - 0.33) * 9)
                * (t >= 0.33 ? 1 : 0)
            let p3 = sin((t - 0.66) * 45 * .pi) * exp(-max(0, t - 0.66) * 9)
                * (t >= 0.66 ? 1 : 0)
            return (p1 + p3 * 0.8 + p2 * 0.9) * 0.6
        }
    }

    private func lcgNoise(_ i: Int, seed: Int) -> Double {
        var s = UInt64(i &* 1103515245 &+ seed &+ 12345)
        s = s &* 6364136223846793005 &+ 1442695040888963407
        let w = UInt32(truncatingIfNeeded: s >> 32)
        return Double(w) / Double(UInt32.max) * 2 - 1
    }

    private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
