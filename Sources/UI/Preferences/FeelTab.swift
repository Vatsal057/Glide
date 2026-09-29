import SwiftUI

// ─────────────────────────────────────────────
// MARK: - FeelTab
// ─────────────────────────────────────────────
//
// Surface Feel, redesigned: ONE material for the whole trackpad, picked
// from a visual card grid — no per-gesture table. Tapping a card selects
// the material and previews its haptic tick + synthesized voice together,
// Snick-style. Sound is its own channel: it keeps playing even when the
// General haptic master is off. Advanced per-material tuning stays
// collapsed in a disclosure.

struct FeelTab: View {
    @ObservedObject var store: PreferencesStore

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        let settings = store.surfaceFeel
        let masterHapticsOn = store.hapticFeedbackEnabled
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TuningSection(title: "Surface Feel", icon: "waveform") {
                    Toggle("Surface texture", isOn: enabledBinding(settings))
                    Text("A continuous texture under your finger as you move — the whole pad plays one material.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if settings.enabled && !masterHapticsOn {
                        Text(soundStatusNote(settings))
                            .font(.callout)
                            .foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !settings.enabled {
                        Button("Turn On") { store.updateSurfaceFeel { $0.enabled = true } }
                    }
                }

                TuningSection(title: "Material", icon: "square.grid.2x2") {
                    Text("Tap a material to select it and feel + hear it.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Material.presets, id: \.name) { preset in
                            materialPickerCard(
                                name: preset.name,
                                isSelected: settings.material.lowercased() == preset.name
                            ) {
                                selectMaterial(preset.name)
                            }
                        }
                    }
                }

                TuningSection(title: "Texture Sound", icon: "speaker.wave.2") {
                    Toggle("Play sound with the texture", isOn: soundBinding(settings))
                    if settings.soundEnabled {
                        HStack {
                            Text("Volume")
                            Slider(value: volumeBinding(settings), in: 0...1)
                            Text("\(Int((settings.soundVolume * 100).rounded()))%")
                                .frame(width: 44, alignment: .trailing)
                                .foregroundColor(.secondary)
                        }
                    }
                    Text("Each material has its own soft synthesized voice. Sound is independent — it keeps playing even if haptic feedback is off in General.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                TuningSection(title: "Feel", icon: "slider.horizontal.3") {
                    HStack {
                        Text("Intensity")
                        Slider(value: intensityBinding(settings), in: 0...1)
                        Text("\(Int((settings.intensity * 100).rounded()))%")
                            .frame(width: 44, alignment: .trailing)
                            .foregroundColor(.secondary)
                    }
                    Toggle("Press harder = stronger ticks", isOn: pressureBinding(settings))
                    Text("Uses your touch size to tell light presses from firm ones.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                DisclosureGroup("Advanced tuning") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Fine-tune each material's grain and tick rate. Hidden here because most people never need it.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(Material.presets, id: \.name) { preset in
                            materialTuningCard(
                                name: preset.name,
                                base: preset.material,
                                override: settings.materialOverrides[preset.name]
                            )
                        }
                    }
                    .padding(.top, 4)
                }

                Button("Reset Surface Feel") { store.resetSurfaceFeel() }
                    .padding(.top, 4)
            }
            .padding()
        }
    }

    // MARK: - Bindings

    private func enabledBinding(_ settings: SurfaceFeelSettings) -> Binding<Bool> {
        Binding(
            get: { settings.enabled },
            set: { newValue in store.updateSurfaceFeel { $0.enabled = newValue } }
        )
    }

    private func soundBinding(_ settings: SurfaceFeelSettings) -> Binding<Bool> {
        Binding(
            get: { settings.soundEnabled },
            set: { newValue in store.updateSurfaceFeel { $0.soundEnabled = newValue } }
        )
    }

    private func volumeBinding(_ settings: SurfaceFeelSettings) -> Binding<Double> {
        Binding(
            get: { settings.soundVolume },
            set: { newValue in store.updateSurfaceFeel { $0.soundVolume = newValue } }
        )
    }

    private func intensityBinding(_ settings: SurfaceFeelSettings) -> Binding<Double> {
        Binding(
            get: { settings.intensity },
            set: { newValue in store.updateSurfaceFeel { $0.intensity = newValue } }
        )
    }

    private func pressureBinding(_ settings: SurfaceFeelSettings) -> Binding<Bool> {
        Binding(
            get: { settings.pressSizeScaling },
            set: { newValue in store.updateSurfaceFeel { $0.pressSizeScaling = newValue } }
        )
    }

    // MARK: - Material picker

    private func selectMaterial(_ name: String) {
        store.updateSurfaceFeel { $0.material = name }
        playPreview(materialKey: name)
    }

    /// Card tap preview: haptic ticks (only when the master haptic toggle
    /// is on) plus the material's voice (always audible — that is the point
    /// of trying it).
    private func playPreview(materialKey: String) {
        if store.hapticFeedbackEnabled, let material = Material.preset(named: materialKey) {
            let strengths = material.effectiveStrengths
            for i in 0..<12 {
                let delay = Double(i) * 0.07
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak store] in
                    guard let store, store.hapticFeedbackEnabled else { return }
                    HapticEngine.shared.pulse(strengths[i % strengths.count])
                }
            }
        }
        TextureSound.shared.preview(materialKey: materialKey)
    }

    private func materialPickerCard(name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let img = TextureArt.image(for: name) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Color.secondary.opacity(0.12)
                    }
                }
                .frame(height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    Text(name.capitalized)
                        .font(.headline)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.accentColor)
                    }
                }
                Text(Self.blurb(for: name))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                            lineWidth: isSelected ? 2.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private static func blurb(for name: String) -> String {
        switch name.lowercased() {
        case "glass":  return "Sparse whisper — polished and quiet."
        case "felt":   return "Dense and soft — the default."
        case "paper":  return "Dry rasp, like a page edge."
        case "wood":   return "Regular grain with a knot."
        case "sand":   return "Coarse and irregular."
        case "boucle": return "Lumpy clusters with gaps."
        default:        return ""
        }
    }

    private func soundStatusNote(_ settings: SurfaceFeelSettings) -> String {
        settings.soundEnabled
            ? "Haptic feedback is off in General — you'll hear the texture but feel nothing."
            : "Haptic feedback is off in General, so the texture is silent. Turn on texture sound above to hear it without the buzz."
    }

    // MARK: - Advanced tuning

    private func setMaterialOverride(name: String, base: Material, current: Material?,
                                     mutate: (inout Material) -> Void) {
        var m = current ?? base
        mutate(&m)
        let tuned = m.clamped()
        store.updateSurfaceFeel { $0.materialOverrides[name] = tuned }
    }

    private func materialTuningCard(name: String, base: Material, override: Material?) -> some View {
        let mat = override ?? base
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name.capitalized)
                    .font(.headline)
                Spacer()
                if override != nil {
                    Text("Tuned")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                    Button("Reset") {
                        store.updateSurfaceFeel { $0.materialOverrides.removeValue(forKey: name) }
                    }
                    .font(.caption)
                }
            }
            HStack {
                Text("Grain")
                    .frame(width: 64, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { mat.toothMM },
                        set: { v in setMaterialOverride(name: name, base: base, current: override) { $0.toothMM = v } }
                    ),
                    in: 0.5...20
                )
                Text(String(format: "%.1f mm", mat.toothMM))
                    .frame(width: 64, alignment: .trailing)
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("Tick rate")
                    .frame(width: 64, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { mat.maxTickRate },
                        set: { v in setMaterialOverride(name: name, base: base, current: override) { $0.maxTickRate = v } }
                    ),
                    in: 1...120
                )
                Text(String(format: "%.0f/s", mat.maxTickRate))
                    .frame(width: 64, alignment: .trailing)
                    .foregroundColor(.secondary)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
