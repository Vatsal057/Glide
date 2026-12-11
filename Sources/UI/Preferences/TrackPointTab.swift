import SwiftUI

// ─────────────────────────────────────────────
// MARK: - TrackPointTab
//
// Same two-layer shape as TuningTab: plain-language sliders over the raw
// TrackPointSettings fields, with the exact numbers under Advanced.
// ─────────────────────────────────────────────

struct TrackPointTab: View {
    @EnvironmentObject var store: PreferencesStore
    @State private var showAdvanced = false

    private var settings: TrackPointSettings { store.trackPoint }

    var body: some View {
        PreferencesPage(symbol: "dot.circle.and.hand.point.up.left.fill",
                        title: "TrackPoint",
                        summary: "Push to move the pointer, like a pointing stick.",
                        isOn: binding(\.enabled)) {
            activationModeSection
            if settings.activationMode == .cornerZone {
                anchorSection
            }
            feelSection
            scrollSection
            engageSection
            advancedSection
            ResetSection(title: "Reset TrackPoint to Defaults") { store.resetTrackPoint() }
        }
        .animation(.easeOut(duration: 0.2), value: settings.enabled)
    }

    // MARK: - Activation

    private var activationModeSection: some View {
        Section {
            Picker(selection: binding(\.activationMode)) {
                ForEach(TrackPointActivationMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            } label: {
                RowLabel(title: "Start with", info: activationDetail)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Activation")
        } footer: {
            Hint(activationSummary)
        }
    }

    private var activationSummary: String {
        switch settings.activationMode {
        case .twoFingerHold: return "Rest two fingers, then lift one."
        case .cornerZone:    return "Rest a finger in a corner, hold, then push."
        case .anywhere:      return "Rest a finger anywhere, hold, then push."
        case .doubleTapHold: return "Tap, then tap and hold, then push."
        }
    }

    private var activationDetail: String {
        switch settings.activationMode {
        case .twoFingerHold: return "Rest two fingers still anywhere. You'll feel a tick when armed — lift either finger and the other becomes the stick. Moving early leaves the touch to macOS as a normal scroll."
        case .cornerZone:    return "Rest one finger in the chosen corner, hold for a moment, then push. Moving before the hold ends leaves the touch to macOS."
        case .anywhere:      return "Rest one finger still anywhere, hold for a moment, then push. Moving before the hold ends leaves the touch to macOS."
        case .doubleTapHold: return "Tap once, then tap again and keep the finger down. Hold still for a moment and it becomes the stick. With tap-to-click on, the two taps still count as a double-click."
        }
    }

    // MARK: - Anchor

    private var anchorSection: some View {
        Section {
            TrackPointZonePicker(
                selection: settings.zone,
                reach: Double(settings.zoneSize),
                onSelect: { zone in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        store.updateTrackPoint { $0.zone = zone }
                    }
                }
            )
            .frame(height: 190)
            .padding(.vertical, 4)

            FriendlySlider(
                title: "Zone size",
                info: "How much of the corner counts. Bigger is easier to find; smaller leaves more of the trackpad for normal use.",
                leftLabel: "Snug", rightLabel: "Generous",
                value: mapped(\.zoneSize, from: TrackPointSettings.zoneSizeRange)
            )
        } header: {
            Text("Anchor Corner")
        } footer: {
            Hint("Click a corner to choose it.")
        }
    }

    // MARK: - Feel

    private var feelSection: some View {
        Section("Feel") {
            FriendlySlider(
                title: "Top speed",
                info: "How fast the cursor travels at full push.",
                leftLabel: "Strolling", rightLabel: "Flying",
                value: mapped(\.maxSpeed, from: TrackPointSettings.maxSpeedRange)
            )
            FriendlySlider(
                title: "Push distance",
                info: "How far your finger travels to reach top speed.",
                leftLabel: "Long push", rightLabel: "Slight nudge",
                value: mapped(\.pushRange, left: 0.12, right: 0.025)
            )
            FriendlySlider(
                title: "Fine control",
                info: "Higher keeps small pushes slow, so you can land on a pixel and still reach top speed when you lean into it.",
                leftLabel: "Even", rightLabel: "Delicate",
                value: mapped(\.acceleration, from: TrackPointSettings.accelerationRange)
            )
            FriendlySlider(
                title: "Steadiness",
                info: "Push this small is ignored, so a resting finger doesn't drift.",
                leftLabel: "Twitchy", rightLabel: "Planted",
                value: mapped(\.deadZone, from: TrackPointSettings.deadZoneRange)
            )
            FriendlySlider(
                title: "Smoothing",
                info: "Eases finger tremor out of the push. A stick works over a few millimetres, where a tiny wobble swings the aim a long way — smoothing trades a little immediacy for a cursor that goes where you point it.",
                leftLabel: "Immediate", rightLabel: "Glassy",
                value: mapped(\.smoothing, from: TrackPointSettings.smoothingRange)
            )
        }
    }

    // MARK: - Scrolling

    private var scrollSection: some View {
        Section("Scrolling") {
            Toggle(isOn: binding(\.scrollEnabled)) {
                RowLabel(title: "Rest a second finger on the pad to scroll",
                         info: settings.scrollEnabled
                            ? "Engage the stick, then add a finger anywhere: the same push now scrolls whatever the pointer rests on. Lift it to point again — you'll feel a tick each switch."
                            : nil)
            }

            if settings.scrollEnabled {
                FriendlySlider(
                    title: "Scroll speed",
                    info: "How fast the page moves at full push.",
                    leftLabel: "Measured", rightLabel: "Racing",
                    value: mapped(\.scrollSpeed, from: TrackPointSettings.scrollSpeedRange)
                )

    
                Toggle(isOn: binding(\.invertScroll)) {
                    RowLabel(title: "Reverse scroll direction",
                             info: settings.invertScroll
                                ? "Pushing up moves down the page, like dragging content."
                                : "Pushing up moves up the page, like a scrollbar or arrow key.")
                }
            }
        }
    }

    // MARK: - Engaging

    private var engageSection: some View {
        Section {
            SliderRow(
                label: "Hold to engage",
                value: binding(\.activationDelay),
                range: TrackPointSettings.activationDelayRange,
                format: "%.2f s",
                info: settings.activationMode == .twoFingerHold
                    ? "Time both fingers must rest still before lifting one to engage."
                    : "Zero engages instantly; longer leaves normal drags or swipes alone."
            )

            if settings.activationMode == .doubleTapHold {
                SliderRow(
                    label: "Double-tap window",
                    value: binding(\.doubleTapWindow),
                    range: TrackPointSettings.doubleTapWindowRange,
                    format: "%.2f s",
                    info: "Longest pause between the two taps. Shorter is harder to trigger by accident."
                )
            }

            Toggle("Haptic tick on engage and release", isOn: binding(\.hapticFeedback))
        } header: {
            Text("Engaging")
        }
    }

    // MARK: - Advanced

    private var advancedSection: some View {
        FineTuneSection(isExpanded: $showAdvanced) {
                percentRow(\.zoneSize, label: "Zone Size",
                           range: TrackPointSettings.zoneSizeRange,
                           info: "Zone depth along each axis, as a share of the trackpad.")
                percentRow(\.pushRange, label: "Push Range",
                           range: TrackPointSettings.pushRangeRange,
                           info: "Finger travel that maps to top speed.")
                percentRow(\.deadZone, label: "Dead Zone",
                           range: TrackPointSettings.deadZoneRange,
                           info: "Push ignored around the anchor. Capped at 60% of the push range.")
                percentRow(\.activationMovement, label: "Activation Movement",
                           range: 0.004...0.05,
                           info: "Push that cancels engagement during the hold.")
                SliderRow(label: "Max Speed", value: binding(\.maxSpeed),
                          range: TrackPointSettings.maxSpeedRange,
                          format: "%.0f pt/s",
                          info: "Cursor speed at full push.")
                SliderRow(label: "Scroll Speed", value: binding(\.scrollSpeed),
                          range: TrackPointSettings.scrollSpeedRange,
                          format: "%.0f pt/s",
                          info: "Scroll speed at full push, with a second finger down.")
                SliderRow(label: "Smoothing", value: binding(\.smoothing),
                          range: TrackPointSettings.smoothingRange,
                          format: "%.3f s",
                          info: "Time constant for easing the push. 0 disables it.")
                SliderRow(label: "Acceleration Curve", value: binding(\.acceleration),
                          range: TrackPointSettings.accelerationRange,
                          format: "%.2f",
                          info: "Exponent applied to the push. 1.00 is linear.")
        }
    }

    // MARK: - Bindings

    private func binding<T>(_ keyPath: WritableKeyPath<TrackPointSettings, T>) -> Binding<T> {
        Binding(
            get: { store.trackPoint[keyPath: keyPath] },
            set: { newValue in store.updateTrackPoint { $0[keyPath: keyPath] = newValue } }
        )
    }

    /// Raw fraction stored 0–1, displayed 0–100 %.
    @ViewBuilder
    private func percentRow(_ keyPath: WritableKeyPath<TrackPointSettings, Float>,
                            label: String,
                            range: ClosedRange<Float>,
                            info: String) -> some View {
        let percent = Binding<Double>(
            get: { Double(store.trackPoint[keyPath: keyPath]) * 100 },
            set: { newValue in store.updateTrackPoint { $0[keyPath: keyPath] = Float(newValue / 100) } }
        )
        SliderRow(label: label, value: percent,
                  range: Double(range.lowerBound * 100)...Double(range.upperBound * 100),
                  format: "%.1f%%", info: info)
    }

    /// Maps a raw field onto a 0–1 slider, `left`/`right` being the values at the
    /// slider's ends (which may descend, so "more" always reads left to right).
    private func mapped(_ keyPath: WritableKeyPath<TrackPointSettings, Float>,
                        left: Float, right: Float) -> Binding<Double> {
        Binding<Double>(
            get: {
                let fraction = (store.trackPoint[keyPath: keyPath] - left) / (right - left)
                return Double(min(max(fraction, 0), 1))
            },
            set: { fraction in
                let value = left + (right - left) * Float(fraction)
                store.updateTrackPoint { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func mapped(_ keyPath: WritableKeyPath<TrackPointSettings, Float>,
                        from range: ClosedRange<Float>) -> Binding<Double> {
        mapped(keyPath, left: range.lowerBound, right: range.upperBound)
    }

}

// ─────────────────────────────────────────────
// MARK: - TrackPointZonePicker
// ─────────────────────────────────────────────

/// Corner picker drawn as the trackpad itself, with the live zone size. Clicking
/// a corner selects it, so the control and the preview are the same object.
struct TrackPointZonePicker: View {
    let selection: TrackpadZone
    let reach: Double
    let onSelect: (TrackpadZone) -> Void

    var body: some View {
        GeometryReader { geo in
            let pad = padRect(in: geo.size)
            ZStack(alignment: .topLeading) {
                PadSurface()

                ForEach(TrackpadZone.cornerCases, id: \.self) { zone in
                    corner(zone, in: pad.size)
                }
            }
            .frame(width: pad.width, height: pad.height)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("TrackPoint corner")
    }

    @ViewBuilder
    private func corner(_ zone: TrackpadZone, in bounds: CGSize) -> some View {
        let size = CGSize(width: bounds.width * reach, height: bounds.height * reach)
        let active = zone == selection

        Button {
            onSelect(zone)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? Color.accentColor : Color.primary.opacity(0.06))
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(active ? Color.clear : Color.secondary.opacity(0.35),
                                  style: StrokeStyle(lineWidth: 1, dash: active ? [] : [3, 3]))
                if active {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(zone.displayName))
        .accessibilityLabel(Text(zone.displayName))
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .position(center(for: zone, in: bounds, zoneSize: size))
    }

    private func center(for zone: TrackpadZone, in bounds: CGSize, zoneSize: CGSize) -> CGPoint {
        let onLeft = zone == .topLeft || zone == .bottomLeft
        let onTop  = zone == .topLeft || zone == .topRight
        return CGPoint(x: onLeft ? zoneSize.width / 2 : bounds.width - zoneSize.width / 2,
                       y: onTop  ? zoneSize.height / 2 : bounds.height - zoneSize.height / 2)
    }

    /// Apple trackpads are roughly 1.6:1, and the picker only reads correctly if
    /// the drawing has the same proportions as the hardware.
    private func padRect(in available: CGSize) -> CGRect {
        let aspect: CGFloat = 1.6
        var width = available.width
        var height = width / aspect
        if height > available.height {
            height = available.height
            width = height * aspect
        }
        return CGRect(x: 0, y: 0, width: width, height: height)
    }
}
