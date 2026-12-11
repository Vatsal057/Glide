import SwiftUI

// ─────────────────────────────────────────────
// MARK: - TuningTab
//
// Two layers:
//  • Friendly controls — presets and 0–100% sliders in plain language that
//    map onto the raw GestureTuning fields underneath.
//  • Advanced disclosure — the raw values for power users. Same storage,
//    so the two stay in sync automatically.
// ─────────────────────────────────────────────

struct TuningTab: View {
    @EnvironmentObject var store: PreferencesStore
    @State private var showAdvanced = false
    @State private var selectedPressureFingers: Int = 3
    @State private var selectedHapticFingers: Int = 3

    var body: some View {
        PreferencesPage(symbol: "slider.horizontal.3",
                        title: "Tuning",
                        summary: "How gestures feel under your fingers.") {

            presetsCard

            Section("Feel") {
                FriendlySlider(
                    title: "Swipe sensitivity",
                    info: "How far your fingers travel before a swipe counts.",
                    leftLabel: "Deliberate", rightLabel: "Light",
                    value: mapped(\.initialThreshold, range: (0.035, 0.006))
                )
                FriendlySlider(
                    title: "Accident protection",
                    info: "Stops pinches, zooms, and resting fingers from being read as swipes. Raise it if gestures fire by accident; lower it if real swipes get ignored.",
                    leftLabel: "Low", rightLabel: "High",
                    value: protectionBinding
                )
                FriendlySlider(
                    title: "Repeat speed",
                    info: "For continuous gestures like volume or brightness: how quickly the action repeats as you keep swiping.",
                    leftLabel: "Relaxed", rightLabel: "Rapid",
                    value: repeatRateBinding
                )
            }

            Section("Clicks") {
                Picker("Fingers", selection: $selectedPressureFingers) {
                    Text("3").tag(3)
                    Text("4").tag(4)
                    Text("5").tag(5)
                }
                .pickerStyle(.segmented)

                FriendlySlider(
                    title: "Click firmness",
                    info: "How hard to press before a multi-finger click fires. All the way left is the trackpad's normal click.",
                    leftLabel: "Normal", rightLabel: "Firm",
                    value: friendlyClickPressureBinding(fingers: selectedPressureFingers)
                )
                FriendlySlider(
                    title: "Force click depth",
                    info: "How deep a force click must press. The middle is close to the macOS default.",
                    leftLabel: "Light", rightLabel: "Deep",
                    value: friendlyForcePressureBinding(fingers: selectedPressureFingers)
                )
            }

            if store.hapticFeedbackEnabled { hapticsSection }

            Section("Trackpad Edges") {
                TrackpadPreview(
                    edgeLeft:   store.tuning.edgeMarginEnabled ? Double(store.tuning.edgeMargin.left) : 0,
                    edgeRight:  store.tuning.edgeMarginEnabled ? Double(store.tuning.edgeMargin.right) : 0,
                    edgeTop:    store.tuning.edgeMarginEnabled ? Double(store.tuning.edgeMargin.top) : 0,
                    edgeBottom: store.tuning.edgeMarginEnabled ? Double(store.tuning.edgeMargin.bottom) : 0,
                    forceLeft:  Double(store.tuning.forceClickMargin.left),
                    forceRight: Double(store.tuning.forceClickMargin.right),
                    forceTop:   Double(store.tuning.forceClickMargin.top),
                    forceBottom: Double(store.tuning.forceClickMargin.bottom)
                )
                .frame(height: 180)
                .padding(.vertical, 4)

                Toggle(isOn: tuningBinding(\.edgeMarginEnabled)) {
                    RowLabel(title: "Ignore touches at the edges",
                             info: "Helps when your palm or thumb brushes the rim. Fingers that start inside keep working.")
                }
                if store.tuning.edgeMarginEnabled {
                    FriendlySlider(
                        title: "Edge size",
                        leftLabel: "Thin", rightLabel: "Wide",
                        value: edgeSizeBinding
                    )
                }
            }

            Section {
                Toggle("Show advanced settings", isOn: $showAdvanced.animation(.easeOut(duration: 0.2)))
            }

            if showAdvanced {
                advancedSections
            }

            ResetSection(title: "Reset to Defaults") { store.resetTuning() }
        }
    }

    // MARK: - Presets

    private struct Preset {
        let name: String
        let icon: String
        let blurb: String
        let apply: (inout GestureTuning) -> Void
        let matches: (GestureTuning) -> Bool
    }

    private var presets: [Preset] {
        [
            Preset(name: "Relaxed", icon: "leaf",
                   blurb: "Forgiving",
                   apply: { t in
                       t.initialThreshold = 0.010
                       t.swipeCoherenceThreshold = 0.20
                       t.pinchSpreadThreshold = 0.030
                       t.pinchFrameSpreadThreshold = 0.014
                       t.candidateFrames = 2
                       t.swipeAngleTolerance = 45
                   },
                   matches: { t in abs(t.initialThreshold - 0.010) < 0.0015 && t.candidateFrames == 2 }),
            Preset(name: "Balanced", icon: "circle.lefthalf.filled",
                   blurb: "Recommended",
                   apply: { t in
                       t.initialThreshold = 0.014
                       t.swipeCoherenceThreshold = 0.30
                       t.pinchSpreadThreshold = 0.015
                       t.pinchFrameSpreadThreshold = 0.008
                       t.candidateFrames = 3
                       t.swipeAngleTolerance = 45
                   },
                   matches: { t in abs(t.initialThreshold - 0.014) < 0.0015 && t.candidateFrames == 3 && abs(t.pinchSpreadThreshold - 0.015) < 0.004 }),
            Preset(name: "Precise", icon: "scope",
                   blurb: "Deliberate",
                   apply: { t in
                       t.initialThreshold = 0.020
                       t.swipeCoherenceThreshold = 0.45
                       t.pinchSpreadThreshold = 0.010
                       t.pinchFrameSpreadThreshold = 0.006
                       t.candidateFrames = 4
                       t.swipeAngleTolerance = 35
                   },
                   matches: { t in abs(t.initialThreshold - 0.020) < 0.0015 && t.candidateFrames == 4 }),
        ]
    }

    private var presetsCard: some View {
        Section {
            HStack(spacing: 10) {
                ForEach(presets, id: \.name) { preset in
                    let active = preset.matches(store.tuning)
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { store.updateTuning(preset.apply) }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: preset.icon)
                                .font(.title2)
                                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                            Text(preset.name)
                                .font(.headline)
                            Text(preset.blurb)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(active ? Color.accentColor : Color.primary.opacity(0.08),
                                              lineWidth: active ? 1.5 : 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(preset.blurb)
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Bindings & mappings

    private func tuningBinding<T>(_ keyPath: WritableKeyPath<GestureTuning, T>) -> Binding<T> {
        Binding(
            get: { store.tuning[keyPath: keyPath] },
            set: { newValue in store.updateTuning { $0[keyPath: keyPath] = newValue } }
        )
    }

    private var speedLogicBinding: Binding<SpeedLogic> { tuningBinding(\.speedLogic) }

    /// Maps a raw field onto a 0–1 slider. `range` runs from the value at the
    /// slider's LEFT end to the value at its RIGHT end (may be descending).
    private func mapped(_ keyPath: WritableKeyPath<GestureTuning, Float>, range: ClosedRange<Float>) -> Binding<Double> {
        mappedValue(get: { $0[keyPath: keyPath] }, set: { $0[keyPath: keyPath] = $1 }, left: range.lowerBound, right: range.upperBound)
    }

    private func mapped(_ keyPath: WritableKeyPath<GestureTuning, Float>, range: (Float, Float)) -> Binding<Double> {
        mappedValue(get: { $0[keyPath: keyPath] }, set: { $0[keyPath: keyPath] = $1 }, left: range.0, right: range.1)
    }

    private func mappedValue(get: @escaping (GestureTuning) -> Float,
                             set: @escaping (inout GestureTuning, Float) -> Void,
                             left: Float, right: Float) -> Binding<Double> {
        Binding<Double>(
            get: {
                let v = get(store.tuning)
                let t = (v - left) / (right - left)
                return Double(min(max(t, 0), 1))
            },
            set: { t in
                let v = left + (right - left) * Float(t)
                store.updateTuning { set(&$0, v) }
            }
        )
    }

    /// One "protection" knob drives the whole veto family proportionally.
    /// Advanced users can still pull the individual fields apart below.
    private var protectionBinding: Binding<Double> {
        Binding<Double>(
            get: {
                // Canonical field: pinch spread threshold, 0.06 (loose) → 0.008 (strict)
                let t = (0.06 - Double(store.tuning.pinchSpreadThreshold)) / (0.06 - 0.008)
                return min(max(t, 0), 1)
            },
            set: { t in
                store.updateTuning { tuning in
                    tuning.pinchSpreadThreshold      = Float(0.06 - (0.06 - 0.008) * t)
                    tuning.pinchFrameSpreadThreshold = max(0.003, tuning.pinchSpreadThreshold * 0.55)
                    tuning.swipeCoherenceThreshold   = Float(0.12 + (0.50 - 0.12) * t)
                    tuning.candidateFrames           = Int((2.0 + 3.0 * t).rounded())
                }
            }
        )
    }

    /// Repeat rate drives both the distance and the pause between repeats.
    private var repeatRateBinding: Binding<Double> {
        Binding<Double>(
            get: {
                let t = (0.06 - Double(store.tuning.continuousStepThreshold)) / (0.06 - 0.012)
                return min(max(t, 0), 1)
            },
            set: { t in
                store.updateTuning { tuning in
                    tuning.continuousStepThreshold = Float(0.06 - (0.06 - 0.012) * t)
                    tuning.continuousDebounce      = 0.20 - (0.20 - 0.03) * t
                }
            }
        )
    }

    /// One size slider sets all four margins; per-edge control lives in Advanced.
    private var edgeSizeBinding: Binding<Double> {
        Binding<Double>(
            get: {
                let m = store.tuning.edgeMargin
                let maxMargin = max(max(m.left, m.right), max(m.top, m.bottom))
                return min(max(Double(maxMargin) / 0.20, 0), 1)
            },
            set: { t in
                let v = Float(0.20 * t)
                store.updateTuning { tuning in
                    tuning.edgeMargin.left = v; tuning.edgeMargin.right = v
                    tuning.edgeMargin.top = v;  tuning.edgeMargin.bottom = v
                }
            }
        )
    }

    private func friendlyClickPressureBinding(fingers: Int) -> Binding<Double> {
        let i = ClickPressure.index(fingers: fingers)
        return Binding<Double>(
            get: { Double(store.tuning.clickThreshold(fingers: fingers)) },
            set: { v in store.updateTuning { t in t.clickPressure[i] = Float(v) } }
        )
    }

    private func friendlyForcePressureBinding(fingers: Int) -> Binding<Double> {
        let i = ClickPressure.index(fingers: fingers)
        return Binding<Double>(
            get: {
                let raw = store.tuning.forceThreshold(fingers: fingers)
                let span = ClickPressure.forceRange.upperBound - ClickPressure.forceRange.lowerBound
                return Double((raw - ClickPressure.forceRange.lowerBound) / span)
            },
            set: { v in
                let oldPattern = Haptic.patternForPressure(direction: .forceClick, fingers: fingers)
                let span = ClickPressure.forceRange.upperBound - ClickPressure.forceRange.lowerBound
                let raw = Float(ClickPressure.forceRange.lowerBound + Float(v) * span)
                store.updateTuning { t in
                    t.forcePressure[i] = raw
                }
                let newPattern = Haptic.patternForPressure(direction: .forceClick, fingers: fingers)
                if newPattern != oldPattern {
                    HapticEngine.shared.play(newPattern)
                }
            }
        )
    }

    // MARK: - Haptics

    /// Pattern + intensity per gesture kind × finger count. A gesture's own
    /// haptic setting overrides its cell.
    private var hapticsSection: some View {
        Section {
            Picker("Fingers", selection: $selectedHapticFingers) {
                ForEach(3...5, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)

            ForEach(GestureDirection.allCases, id: \.self) { direction in
                let key = Haptic.cellKey(direction, fingers: selectedHapticFingers)
                HapticRow(
                    title: direction.displayName,
                    automaticLabel: "Automatic",
                    pattern: Binding(get: { store.gestureHaptics[key] },
                                     set: { store.updateGestureHaptic($0, for: key) }),
                    level: Binding(get: { store.hapticLevel(for: key) },
                                   set: { store.updateHapticLevel($0, for: key) }),
                    resolved: { store.gestureHaptics[key] ?? automaticPreview(direction, fingers: selectedHapticFingers) })
            }

            HStack {
                Spacer()
                Button("Reset Haptics") { store.resetGestureHaptics() }
            }
        } header: {
            Text("Haptics")
        } footer: {
            Text("Automatic picks by what the gesture does: quitting falls, snapping knocks, window moves tap. A gesture's own haptic setting overrides this.")
        }
    }

    /// What Automatic plays for this cell: the last matching gesture's automatic
    /// pattern, else a tap (force clicks: by depth).
    private func automaticPreview(_ direction: GestureDirection, fingers: Int) -> HapticPattern {
        if let rule = store.rules.last(where: { $0.fingers == fingers && $0.direction == direction }) {
            return Haptic.automaticPattern(for: rule)
        }
        return direction == .forceClick ? Haptic.patternForPressure(direction: .forceClick, fingers: fingers) : .tap
    }

    // MARK: - Advanced

    @ViewBuilder
    private var advancedSections: some View {
        Section("Direction") {
            FriendlySlider(
                title: "Diagonal strictness",
                info: "Stricter means a swipe must be clearly up, down, left, or right. Sloppy diagonals are ignored.",
                leftLabel: "Easygoing", rightLabel: "Strict",
                value: mapped(\.swipeAngleTolerance, range: (45, 25))
            )
            AngleToleranceCompass(angleDegrees: Double(store.tuning.swipeAngleTolerance))
                .frame(height: 160)
                .accessibilityLabel(Text(String(format: String(localized: "Direction cones, %lld degrees either side"),
                                                Int(store.tuning.swipeAngleTolerance))))
        }

        Section("Swipe Speed") {
            Picker(selection: speedLogicBinding) {
                Text("Simple").tag(SpeedLogic.simple)
                Text("Classic").tag(SpeedLogic.classic)
            } label: {
                RowLabel(title: "Detection",
                         info: "Only matters for gestures set to Fast or Slow.\n\nSimple: one average-speed reading. Predictable.\nClassic: peak speed, acceleration, and timing. Snappier, less consistent.")
            }
            .pickerStyle(.segmented)
            FriendlySlider(
                title: "Fast swipes",
                info: "How easily a quick flick counts as Fast.",
                leftLabel: "Real flick", rightLabel: "Easy",
                value: mapped(\.fastVelocityThreshold, range: (0.016, 0.005))
            )
            FriendlySlider(
                title: "Slow swipes",
                info: "How gentle a swipe can be and still count as Slow.",
                leftLabel: "Very gentle", rightLabel: "Easy",
                value: mapped(\.slowVelocityThreshold, range: 0.002...0.007)
            )
        }

        Section("Protection Details") {
            FriendlySlider(
                title: "Pinch rejection",
                info: "How readily a swipe is cancelled when your fingers spread or close, as in a pinch or zoom.",
                leftLabel: "Lenient", rightLabel: "Strict",
                value: pinchRejectionBinding
            )
            FriendlySlider(
                title: "Finger alignment",
                info: "How closely all fingers must move together for a swipe to count.",
                leftLabel: "Loose", rightLabel: "Tight",
                value: mapped(\.swipeCoherenceThreshold, range: 0.1...1.0)
            )
            FriendlySlider(
                title: "Decision time",
                info: "How long Glide watches your fingers before deciding a swipe is real. Longer is more careful but feels slower.",
                leftLabel: "Instant", rightLabel: "Careful",
                value: candidateFramesBinding
            )
        }

        Section("Timing") {
            FriendlySlider(
                title: "Tap & hold time",
                info: "How long fingers must rest still to fire a Tap & Hold gesture.",
                leftLabel: "Quick", rightLabel: "Long",
                valueText: String(format: "%.1f s", store.tuning.tapHoldDuration),
                value: secondsBinding(\.tapHoldDuration, range: 0.3...3.0)
            )
            FriendlySlider(
                title: "Repeat spacing",
                info: "For continuous gestures: how far you swipe between each repeat.",
                leftLabel: "Wide", rightLabel: "Tight",
                value: mapped(\.continuousStepThreshold, range: (0.08, 0.005))
            )
            FriendlySlider(
                title: "Repeat pause",
                info: "For continuous gestures: the shortest gap between repeats.",
                leftLabel: "None", rightLabel: "Long",
                valueText: String(format: "%.2f s", store.tuning.continuousDebounce),
                value: secondsBinding(\.continuousDebounce, range: 0...0.25)
            )
        }

        Section {
            percentSlider("Left",   \.forceClickMargin.left,   range: 0.15...0.45)
            percentSlider("Right",  \.forceClickMargin.right,  range: 0.15...0.45)
            percentSlider("Top",    \.forceClickMargin.top,    range: 0.15...0.45)
            percentSlider("Bottom", \.forceClickMargin.bottom, range: 0.15...0.45)
        } header: {
            HStack(spacing: 4) {
                Text("Force-Click Zones")
                InfoButton(text: "How much of the trackpad each edge zone covers, for force clicks set to a zone. Shown on the trackpad picture above.")
            }
        }

        if store.tuning.edgeMarginEnabled {
            Section {
                percentSlider("Left",   \.edgeMargin.left,   range: 0...0.20)
                percentSlider("Right",  \.edgeMargin.right,  range: 0...0.20)
                percentSlider("Top",    \.edgeMargin.top,    range: 0...0.20)
                percentSlider("Bottom", \.edgeMargin.bottom, range: 0...0.20)
            } header: {
                HStack(spacing: 4) {
                    Text("Ignored Edges")
                    InfoButton(text: "Set each edge separately. Touches that start in these strips are ignored.")
                }
            }
        }
    }

    // MARK: - Advanced bindings

    /// Pinch spread and its per-frame twin move together, as the protection knob does.
    private var pinchRejectionBinding: Binding<Double> {
        Binding<Double>(
            get: {
                let t = (0.2 - Double(store.tuning.pinchSpreadThreshold)) / (0.2 - 0.005)
                return min(max(t, 0), 1)
            },
            set: { t in
                store.updateTuning { tuning in
                    tuning.pinchSpreadThreshold      = Float(0.2 - (0.2 - 0.005) * t)
                    tuning.pinchFrameSpreadThreshold = max(0.003, tuning.pinchSpreadThreshold * 0.55)
                }
            }
        )
    }

    private var candidateFramesBinding: Binding<Double> {
        Binding<Double>(
            get: { Double(store.tuning.candidateFrames - 1) / 11 },
            set: { t in store.updateTuning { $0.candidateFrames = 1 + Int((t * 11).rounded()) } }
        )
    }

    private func secondsBinding(_ keyPath: WritableKeyPath<GestureTuning, TimeInterval>,
                                range: ClosedRange<Double>) -> Binding<Double> {
        let span = range.upperBound - range.lowerBound
        return Binding<Double>(
            get: { min(max((store.tuning[keyPath: keyPath] - range.lowerBound) / span, 0), 1) },
            set: { t in store.updateTuning { $0[keyPath: keyPath] = range.lowerBound + span * t } }
        )
    }

    /// A share of the trackpad, shown as a whole percentage.
    private func percentSlider(_ title: String, _ keyPath: WritableKeyPath<GestureTuning, Float>,
                               range: ClosedRange<Float>) -> some View {
        FriendlySlider(title: title,
                       valueText: "\(Int((store.tuning[keyPath: keyPath] * 100).rounded()))%",
                       value: mapped(keyPath, range: range))
    }
}

// MARK: - Angle Tolerance Compass

struct AngleToleranceCompass: View {
    let angleDegrees: Double   // half-width of each cone (20–45)

    private struct DirectionInfo {
        let angle: Double   // math angle in radians (0=right, CCW positive)
        let label: String
        let color: Color
    }

    private var directions: [DirectionInfo] {
        [
            DirectionInfo(angle:  .pi / 2, label: "Up",    color: .accentColor),
            DirectionInfo(angle: -.pi / 2, label: "Down",  color: .accentColor),
            DirectionInfo(angle:  .pi,     label: "Left",  color: .accentColor),
            DirectionInfo(angle:  0,       label: "Right", color: .accentColor),
        ]
    }

    var body: some View {
        GeometryReader { geo in
            let size   = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size * 0.40
            let rad    = angleDegrees * .pi / 180
            let halfDead = (.pi / 2 - 2 * rad) / 2   // dead zone half-arc per diagonal

            ZStack {
                // Outer circle background
                Circle()
                    .fill(Color.primary.opacity(0.05))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                    .frame(width: size * 0.84, height: size * 0.84)

                // Direction cones
                ForEach(Array(directions.enumerated()), id: \.offset) { _, dir in
                    coneSlice(center: center, radius: radius,
                               midAngle: dir.angle, halfArc: rad,
                               color: dir.color.opacity(0.28))
                }

                // Dead zone diagonals
                if halfDead > 0.01 {
                    let diagonals: [Double] = [45, 135, -45, -135].map { $0 * .pi / 180 }
                    ForEach(diagonals, id: \.self) { mid in
                        coneSlice(center: center, radius: radius,
                                   midAngle: mid, halfArc: halfDead,
                                   color: Color.secondary.opacity(0.10))
                    }
                }

                // Crosshair
                Path { p in
                    p.move(to: CGPoint(x: center.x - radius, y: center.y))
                    p.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                    p.move(to: CGPoint(x: center.x, y: center.y - radius))
                    p.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                }
                .stroke(Color.secondary.opacity(0.35), lineWidth: 0.5)

                // Cone boundary arc lines
                ForEach(Array(directions.enumerated()), id: \.offset) { _, dir in
                    Path { p in
                        let a1 = dir.angle - rad
                        let a2 = dir.angle + rad
                        let p1 = CGPoint(x: center.x + radius * cos(a1), y: center.y - radius * sin(a1))
                        let p2 = CGPoint(x: center.x + radius * cos(a2), y: center.y - radius * sin(a2))
                        p.move(to: center); p.addLine(to: p1)
                        p.move(to: center); p.addLine(to: p2)
                    }
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 0.5)
                }

                // Direction labels
                ForEach(Array(directions.enumerated()), id: \.offset) { _, dir in
                    let labelR = radius + 16.0
                    Text(dir.label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .position(
                            x: center.x + labelR * cos(dir.angle),
                            y: center.y - labelR * sin(dir.angle)
                        )
                }

                // "Dead Zone" text in top-right diagonal if there's room
                if halfDead > 0.06 {
                    let dzAngle = 45.0 * .pi / 180
                    let dzR = radius * 0.62
                    Text("Ignored")
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .position(
                            x: center.x + dzR * cos(dzAngle),
                            y: center.y - dzR * sin(dzAngle)
                        )
                }

                // Center dot
                Circle()
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 5, height: 5)
                    .position(center)
            }
            .animation(.easeInOut(duration: 0.2), value: angleDegrees)
        }
    }

    @ViewBuilder
    private func coneSlice(center: CGPoint, radius: Double, midAngle: Double, halfArc: Double, color: Color) -> some View {
        // SwiftUI canvas angles: 0 = right, clockwise positive; math: CCW positive, so negate
        let start = -(midAngle + halfArc)
        let end   = -(midAngle - halfArc)
        Path { path in
            path.move(to: center)
            path.addArc(center: center, radius: radius,
                        startAngle: .radians(start),
                        endAngle:   .radians(end),
                        clockwise: false)
            path.closeSubpath()
        }
        .fill(color)
    }
}

// MARK: - Trackpad Preview

struct TrackpadPreview: View {
    let edgeLeft, edgeRight, edgeTop, edgeBottom: Double
    let forceLeft, forceRight, forceTop, forceBottom: Double

    @State private var dotPosition: CGPoint? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            
            let el = w * edgeLeft
            let er = w * edgeRight
            let et = h * edgeTop
            let eb = h * edgeBottom

            let fl = w * forceLeft
            let fr = w * forceRight
            let ft = h * forceTop
            let fb = h * forceBottom

            ZStack {
                // Trackpad body — mimics a real glass trackpad
                PadSurface()

                // Force Click margin zones
                if fl > 0 {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.06))
                        .frame(width: fl)
                        .frame(maxHeight: .infinity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(Rectangle().fill(Color.accentColor.opacity(0.45)).frame(width: 1).frame(maxHeight: .infinity), alignment: .trailing)
                }
                if fr > 0 {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.06))
                        .frame(width: fr)
                        .frame(maxHeight: .infinity)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .overlay(Rectangle().fill(Color.accentColor.opacity(0.45)).frame(width: 1).frame(maxHeight: .infinity), alignment: .leading)
                }
                if ft > 0 {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.06))
                        .frame(height: ft)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .overlay(Rectangle().fill(Color.accentColor.opacity(0.45)).frame(height: 1).frame(maxWidth: .infinity), alignment: .bottom)
                }
                if fb > 0 {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.06))
                        .frame(height: fb)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .overlay(Rectangle().fill(Color.accentColor.opacity(0.45)).frame(height: 1).frame(maxWidth: .infinity), alignment: .top)
                }

                // Edge margin zones (drawn over force click zones)
                if el > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: el)
                        .frame(maxHeight: .infinity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(Rectangle().fill(Color.secondary.opacity(0.6)).frame(width: 1).frame(maxHeight: .infinity), alignment: .trailing)
                }
                if er > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: er)
                        .frame(maxHeight: .infinity)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .overlay(Rectangle().fill(Color.secondary.opacity(0.6)).frame(width: 1).frame(maxHeight: .infinity), alignment: .leading)
                }
                if et > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: et)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .overlay(Rectangle().fill(Color.secondary.opacity(0.6)).frame(height: 1).frame(maxWidth: .infinity), alignment: .bottom)
                }
                if eb > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: eb)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .overlay(Rectangle().fill(Color.secondary.opacity(0.6)).frame(height: 1).frame(maxWidth: .infinity), alignment: .top)
                }

                // Hover dot
                if let pos = dotPosition {
                    let inEdgeMargin = pos.x < el || pos.x > w - er || pos.y < et || pos.y > h - eb
                    let inForceZone = pos.x < fl || pos.x > w - fr || pos.y < ft || pos.y > h - fb
                    
                    let dotColor = inEdgeMargin ? Color.secondary : (inForceZone ? Color.accentColor : Color.primary)
                    
                    Circle()
                        .fill(dotColor)
                        .shadow(color: dotColor.opacity(0.5), radius: 4)
                        .frame(width: 12, height: 12)
                        .offset(x: pos.x - w / 2, y: pos.y - h / 2)
                        .animation(.easeOut(duration: 0.05), value: pos)
                }

                // Margin labels
                Group {
                    if el > 24 { Text(String(format: "%.0f%%", edgeLeft * 100))
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .frame(width: el)
                        .frame(maxWidth: .infinity, alignment: .leading) }
                    if er > 24 { Text(String(format: "%.0f%%", edgeRight * 100))
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .frame(width: er)
                        .frame(maxWidth: .infinity, alignment: .trailing) }
                }

                // Helper label at bottom
                VStack {
                    Spacer()
                    Text("Point here to preview")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc): dotPosition = loc
                case .ended:           dotPosition = nil
                }
            }
        }
    }
}
