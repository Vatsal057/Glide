import SwiftUI

// ─────────────────────────────────────────────
// MARK: - FeelTab
//
// Preferences tab for Surface Feel — tactile trackpad textures and procedural audio.
// Follows the standard Glide design system (TuningSection cards, FriendlySlider,
// explainer texts, and standard system light/dark appearance).
// ─────────────────────────────────────────────

struct FeelTab: View {
    @EnvironmentObject var store: PreferencesStore
    @State private var showAdvanced = false

    private var settings: SurfaceFeelSettings { store.surfaceFeel }
    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                introCard

                if settings.enabled {
                    materialSection
                    scopeSection
                    outputChannelsSection
                    hapticSection

                    if settings.soundEnabled {
                        audioSection
                    }

                    advancedSection

                    HStack {
                        Spacer()
                        Button("Reset Surface Feel to Defaults") {
                            withAnimation { store.resetSurfaceFeel() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: settings.enabled)
        }
    }

    // MARK: - Intro Card

    private var introCard: some View {
        TuningSection(title: "Surface Feel", icon: "waveform") {
            Toggle("Enable trackpad surface textures", isOn: binding(\.enabled))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

            explainer("Plays continuous tactile textures and procedural sound under your finger as it moves across the trackpad — like felt, paper, wood, glass, or sand.\n\nIt never interferes with Glide's gestures: TrackPoint and Edge Controls keep their own feel, while cursor movement and scrolling get the surface material.")
        }
    }

    // MARK: - Scope Section

    private var scopeSection: some View {
        TuningSection(title: "Active Touch Scope", icon: "hand.point.up.left") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Touch Scope", selection: binding(\.contactScope)) {
                    ForEach(SurfaceFeelContactScope.allCases, id: \.self) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            explainer(scopeExplainer)
        }
    }

    private var scopeExplainer: String {
        switch settings.contactScope {
        case .both:
            return "Active for both 1-finger cursor movement and 2-finger scrolling. Three- and four-finger gestures remain silent."
        case .cursor:
            return "Active only for 1-finger cursor movement. Two-finger scrolling and multi-finger gestures remain silent."
        case .scroll:
            return "Active only for 2-finger scrolling (like a tactile notched scroll wheel). 1-finger cursor movement and gestures remain silent."
        }
    }

    // MARK: - Output Channels

    private var outputChannelsSection: some View {
        TuningSection(title: "Output Channels", icon: "speaker.wave.2") {
            if !store.hapticFeedbackEnabled {
                soundOnlyNote
            }

            Toggle("Procedural texture sound", isOn: binding(\.soundEnabled))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

            explainer("Synthesizes real-time acoustic grains per tick matching the surface relief. Works alongside haptics or standalone for audio-only feedback.")
        }
    }

    private var soundOnlyNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text("Haptic feedback is turned off in General preferences — you will hear the texture sound if enabled, but feel no physical pulses.")
                .font(.callout)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Turn on") { store.updateHapticFeedback(true) }
                .font(.callout)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - Material Section

    private var materialSection: some View {
        TuningSection(title: "Surface Material", icon: "square.grid.3x3") {
            explainer("Select the tactile material for the trackpad. Click Audition or any material to feel and hear its texture.")

            VStack(spacing: 8) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                    GridItem(.flexible(), spacing: 10)],
                          spacing: 10) {
                    ForEach(Material.presets, id: \.name) { preset in
                        materialTile(name: preset.name,
                                     isSelected: settings.material.lowercased() == preset.name)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)

            Divider().padding(.horizontal, 12).padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                ResponseMapView(materialKey: settings.material.lowercased(),
                                specLine: specLine) { normX, normY in
                    let (h, _) = HapticField.sample(material: settings.material, x: normX, y: normY)
                    let strength: HapticStrength = (h >= 0.85) ? .strong : (h >= 0.40 ? .medium : .weak)
                    if store.hapticFeedbackEnabled {
                        HapticEngine.shared.pulse(strength)
                    }
                    if store.surfaceFeel.soundEnabled {
                        TextureSound.shared.play(strength: strength, h: Double(h))
                    } else {
                        TextureSound.shared.preview(materialKey: settings.material)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func materialTile(name: String, isSelected: Bool) -> some View {
        Button {
            store.updateSurfaceFeel { $0.material = name }
            auditionMaterial(name)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let img = TextureArt.image(for: name) {
                        Image(nsImage: img)
                            .interpolation(.none)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(name == "boucle" ? "Bouclé" : name.capitalized)
                            .font(.body.weight(isSelected ? .semibold : .regular))
                            .foregroundColor(.primary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "speaker.wave.2.fill")
                                .foregroundColor(.accentColor.opacity(0.8))
                                .font(.caption2)
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.accentColor)
                                .font(.subheadline)
                        }
                    }
                    Text(TextureArt.subtitle(for: name))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .background(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var specLine: String {
        let mat = Material.preset(named: settings.material) ?? .felt
        return String(format: "grain %.1f mm · ≤%.0f ticks/s", mat.toothMM, mat.maxTickRate)
    }

    private func auditionMaterial(_ name: String) {
        let mat = Material.preset(named: name) ?? .felt
        let hapticsOn = store.hapticFeedbackEnabled
        let soundOn = store.surfaceFeel.soundEnabled
        // Coordinated 5-tick physical swipe simulation (accelerating then decelerating)
        let intervals: [Double] = [0.0, 0.045, 0.095, 0.155, 0.225]
        let strengths = mat.effectiveStrengths
        for (i, t) in intervals.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak store] in
                guard store != nil else { return }
                let s = strengths[i % strengths.count]
                if hapticsOn {
                    HapticEngine.shared.pulse(s)
                }
                if soundOn {
                    TextureSound.shared.play(strength: s, h: Double(i) / Double(intervals.count - 1))
                }
            }
        }
        if !soundOn {
            TextureSound.shared.preview(materialKey: name)
        }
    }

    // MARK: - Haptic Section

    private var hapticSection: some View {
        TuningSection(title: "Haptic Feel", icon: "speedometer") {
            FriendlySlider(
                title: "Texture intensity",
                subtitle: "Strength ceiling for surface pulses across the trackpad.",
                leftLabel: "Subtle",
                rightLabel: "Pronounced",
                value: binding(\.intensity)
            )

            Divider().padding(.horizontal, 12)

            FriendlySlider(
                title: "Surface roughness",
                subtitle: "Amplitude of relief peaks and surface grain.",
                leftLabel: "Smooth",
                rightLabel: "Rough",
                value: binding(\.roughness)
            )

            Divider().padding(.horizontal, 12)

            FriendlySlider(
                title: "Pattern spacing",
                subtitle: "Density of the surface grain spacing.",
                leftLabel: "Dense",
                rightLabel: "Spaced",
                value: mappedPatternSpacing
            )

            Divider().padding(.horizontal, 12)

            Toggle("Scale strength with finger pressure", isOn: binding(\.pressSizeScaling))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
    }

    private var mappedPatternSpacing: Binding<Double> {
        Binding(
            get: { (settings.patternSpacing - 0.5) / 1.5 },
            set: { norm in
                let val = 0.5 + norm * 1.5
                store.updateSurfaceFeel { $0.patternSpacing = val }
            }
        )
    }

    // MARK: - Audio Section

    private var audioSection: some View {
        TuningSection(title: "Sound Profile", icon: "waveform") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Audio Profile", selection: Binding(
                    get: { settings.resolvedAudioProfile },
                    set: { profile in
                        store.updateSurfaceFeel { $0.audioProfile = profile.rawValue }
                        TextureSound.shared.preview(materialKey: settings.material)
                    }
                )) {
                    ForEach(SoundProfile.allCases, id: \.self) { prof in
                        Text(prof.displayName).tag(prof)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                HStack(spacing: 12) {
                    WaveformThumb(profile: settings.resolvedAudioProfile)
                        .frame(width: 80, height: 36)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(settings.resolvedAudioProfile.blurb)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)

                Divider().padding(.horizontal, 12)

                FriendlySlider(
                    title: "Sound volume",
                    subtitle: "Master acoustic level for surface audio ticks.",
                    leftLabel: "Quiet",
                    rightLabel: "Loud",
                    value: binding(\.soundVolume)
                )

                Divider().padding(.horizontal, 12)

                FriendlySlider(
                    title: "Tone color",
                    subtitle: "Lowpass filtering from warm body to crisp transient attack.",
                    leftLabel: "Mellow",
                    rightLabel: "Bright",
                    value: binding(\.tone)
                )
            }
        }
    }

    // MARK: - Advanced Section

    private var advancedSection: some View {
        TuningSection(title: "Advanced", icon: "slider.horizontal.2.square") {
            DisclosureGroup("Advanced Force & Transient Controls", isExpanded: $showAdvanced) {
                VStack(spacing: 10) {
                    FriendlySlider(
                        title: "Soft response",
                        subtitle: "Temporal smoothing of the relief signal (crisp transients vs soft body).",
                        leftLabel: "Crisp",
                        rightLabel: "Soft",
                        value: binding(\.softResponse)
                    )

                    Divider().padding(.horizontal, 12)

                    FriendlySlider(
                        title: "Minimum force",
                        subtitle: "App force units — relief below this stays silent.",
                        leftLabel: "Low threshold",
                        rightLabel: "High threshold",
                        value: mappedMinForce
                    )

                    Divider().padding(.horizontal, 12)

                    FriendlySlider(
                        title: "Maximum force",
                        subtitle: "App force reference for full-scale strength.",
                        leftLabel: "Sensitive",
                        rightLabel: "Firm",
                        value: mappedMaxForce
                    )
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private var mappedMinForce: Binding<Double> {
        Binding(
            get: { (settings.minForce - 0.10) / 18.90 },
            set: { norm in
                let val = 0.10 + norm * 18.90
                store.updateSurfaceFeel { $0.minForce = val }
            }
        )
    }

    private var mappedMaxForce: Binding<Double> {
        Binding(
            get: { (settings.maxForce - 0.10) / 18.90 },
            set: { norm in
                let val = 0.10 + norm * 18.90
                store.updateSurfaceFeel { $0.maxForce = val }
            }
        )
    }

    // MARK: - Helpers

    private func binding<T>(_ keyPath: WritableKeyPath<SurfaceFeelSettings, T>) -> Binding<T> {
        Binding(
            get: { store.surfaceFeel[keyPath: keyPath] },
            set: { val in store.updateSurfaceFeel { $0[keyPath: keyPath] = val } }
        )
    }

    private func explainer(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }
}

// ─────────────────────────────────────────────
// MARK: - ResponseMapView
// ─────────────────────────────────────────────

/// The haptic response map: the material's relief field rendered as the
/// renderer sees it. Brightness is force, pale bloom is softness, orange
/// marks Strong Tap-eligible relief (h ≥ 0.85).
/// Matches Feel My Mac's tactile canvas and interactive touch auditioning.
private struct ResponseMapView: View {
    let materialKey: String
    let specLine: String
    var onAuditionCell: ((Float, Float) -> Void)? = nil

    @State private var hoverPoint: CGPoint? = nil
    @State private var isTouching = false
    @State private var lastCell: (Int, Int)? = nil
    @State private var lastAuditionTime: CFAbsoluteTime = 0
    @State private var lastAuditionLocation: CGPoint? = nil

    private let canvasDimension: CGFloat = 300

    private var displayName: String {
        materialKey.lowercased() == "boucle" ? "Bouclé" : materialKey.capitalized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header: Name + Subtitle on left, "Haptic response map" pill on right
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.primary)
                    Text(TextureArt.subtitle(for: materialKey))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Haptic response map")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(Color.accentColor.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(Capsule())
            }

            // Interactive Texture Area Canvas (Centered 1:1 Square)
            HStack {
                Spacer()
                ZStack {
                    if let img = TextureArt.image(for: materialKey) {
                        Image(nsImage: img)
                            .interpolation(.none)
                            .resizable()
                            .aspectRatio(1, contentMode: .fit)
                    } else {
                        Color(red: 0.12, green: 0.13, blue: 0.18)
                    }

                    // Touch bloom halo overlay tracking finger or cursor
                    if let p = hoverPoint {
                        Circle()
                            .fill(
                                RadialGradient(
                                    gradient: Gradient(colors: [
                                        Color.white.opacity(0.55),
                                        Color.white.opacity(0.20),
                                        Color.clear
                                    ]),
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: canvasDimension * 0.14
                                )
                            )
                            .frame(width: canvasDimension * 0.28, height: canvasDimension * 0.28)
                            .position(p)
                            .allowsHitTesting(false)
                            .blendMode(.plusLighter)
                    }
                }
                .frame(width: canvasDimension, height: canvasDimension)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            isTouching = true
                            let p = val.location
                            let clampedX = min(max(p.x, 0), canvasDimension)
                            let clampedY = min(max(p.y, 0), canvasDimension)
                            hoverPoint = CGPoint(x: clampedX, y: clampedY)

                            let now = CFAbsoluteTimeGetCurrent()
                            let dist: CGFloat
                            if let lastLoc = lastAuditionLocation {
                                dist = hypot(clampedX - lastLoc.x, clampedY - lastLoc.y)
                            } else {
                                dist = 999
                            }

                            let cellX = Int(clampedX / canvasDimension * 48)
                            let cellY = Int(clampedY / canvasDimension * 48)
                            let cellChanged = (lastCell?.0 != cellX || lastCell?.1 != cellY)

                            // Rate limit auditions to smooth musical cadence (at least 38ms between notes, or ~8pt travel)
                            if cellChanged && (dist >= 7.0 || now - lastAuditionTime >= 0.040) {
                                lastCell = (cellX, cellY)
                                lastAuditionLocation = CGPoint(x: clampedX, y: clampedY)
                                lastAuditionTime = now
                                let normX = Float(clampedX / canvasDimension)
                                let normY = Float(clampedY / canvasDimension)
                                onAuditionCell?(normX, normY)
                            }
                        }
                        .onEnded { _ in
                            isTouching = false
                            withAnimation(.easeOut(duration: 0.25)) {
                                hoverPoint = nil
                            }
                            lastCell = nil
                            lastAuditionLocation = nil
                        }
                )
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let clampedX = min(max(location.x, 0), canvasDimension)
                        let clampedY = min(max(location.y, 0), canvasDimension)
                        hoverPoint = CGPoint(x: clampedX, y: clampedY)
                    case .ended:
                        if !isTouching {
                            hoverPoint = nil
                        }
                    }
                }
                Spacer()
            }

            // Spec Caption
            Text(TextureArt.specCaption(for: materialKey))
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)

            HStack {
                Spacer()
                Text(specLine)
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.8))
            }
        }
        .padding(16)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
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
            ctx.stroke(path, with: .color(Color.accentColor), lineWidth: 1.5)
        }
    }

    private func sample(_ t: Double) -> Double {
        switch profile {
        case .tactile:
            return (lcgNoise(Int(t * 1000), seed: 3) * 0.9) * exp(-t * 7)
        case .tonal:
            return sin(t * 22 * .pi) * exp(-t * 3.5)
        case .rounded:
            let attack = smoothstep(0, 0.3, t)
            return sin(t * 14 * .pi) * attack * exp(-t * 3)
        case .melodic:
            let attack = smoothstep(0, 0.22, t)
            let decay = exp(-t * 2.2)
            let freq = 12.0 + 3.5 * t
            return sin(t * freq * .pi) * attack * decay * 0.85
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
