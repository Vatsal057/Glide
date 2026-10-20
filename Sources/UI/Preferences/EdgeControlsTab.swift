import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - EdgeControlsTab
//
// Interactive preferences tab for Trackpad Edge Controls.
// Features an interactive trackpad diagram and per-edge action pickers.
// ─────────────────────────────────────────────────────────────────────────────

struct EdgeControlsTab: View {
    @EnvironmentObject var store: PreferencesStore
    @ObservedObject private var controller = EdgeControlsController.shared
    @State private var selectedEdge: TrackpadPhysicalEdge = .right

    private var settings: EdgeControlsSettings { store.edgeControls }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                introCard

                if settings.enabled {
                    diagramCard
                    edgeAssignmentsCard
                    tuningCard

                    if settings.usesScroll {
                        scrollCard
                    }

                    HStack {
                        Spacer()
                        Button("Reset Edge Controls to Defaults") {
                            withAnimation { store.resetEdgeControls() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
            .animation(.easeInOut(duration: 0.2), value: settings.enabled)
        }
    }

    // MARK: - Intro Card

    private var introCard: some View {
        TuningSection(title: "Edge Controls", icon: "rectangle.inset.filled") {
            Toggle("Enable trackpad edge sliding controls", isOn: Binding(
                get: { settings.enabled },
                set: { val in store.updateEdgeControls { $0.enabled = val } }
            ))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            explainer("Slide a single finger along any outer edge of your trackpad to smoothly adjust volume, display brightness, scroll the window under the cursor, or scrub through open apps.\n\nThe pointer holds still once an edge gesture takes over, and ordinary cursor movement near the rim is left alone until you clearly commit to sliding along it.\n\nVolume and brightness use the native macOS bezel overlays with zero idle CPU overhead.")
        }
    }

    // MARK: - Interactive Trackpad Diagram Card

    private var diagramCard: some View {
        TuningSection(title: "Trackpad Surface", icon: "aspectratio") {
            VStack(spacing: 12) {
                Text("Click an edge or slide on your trackpad to highlight it:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                InteractiveEdgeDiagram(
                    settings: settings,
                    selectedEdge: $selectedEdge,
                    activeEdge: controller.activeEdge
                )
                .frame(height: 180)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: - Edge Assignments Card

    private var edgeAssignmentsCard: some View {
        TuningSection(title: "Edge Actions", icon: "slider.horizontal.below.rectangle") {
            VStack(spacing: 0) {
                edgeSection(
                    for: .top,
                    isSplit: binding(\.splitTop),
                    primaryAction: binding(\.topEdge),
                    secondaryAction: binding(\.topEdgeSecondary)
                )
                Divider().padding(.leading, 36)
                edgeSection(
                    for: .bottom,
                    isSplit: binding(\.splitBottom),
                    primaryAction: binding(\.bottomEdge),
                    secondaryAction: binding(\.bottomEdgeSecondary)
                )
                Divider().padding(.leading, 36)
                edgeSection(
                    for: .left,
                    isSplit: binding(\.splitLeft),
                    primaryAction: binding(\.leftEdge),
                    secondaryAction: binding(\.leftEdgeSecondary)
                )
                Divider().padding(.leading, 36)
                edgeSection(
                    for: .right,
                    isSplit: binding(\.splitRight),
                    primaryAction: binding(\.rightEdge),
                    secondaryAction: binding(\.rightEdgeSecondary)
                )
            }
        }
    }

    private func edgeSection(
        for edge: TrackpadPhysicalEdge,
        isSplit: Binding<Bool>,
        primaryAction: Binding<EdgeAction>,
        secondaryAction: Binding<EdgeAction>
    ) -> some View {
        let isSelected = selectedEdge == edge
        let isActive = controller.activeEdge == edge

        let firstHalfLabel = edge.isHorizontal ? "Left Half" : "Top Half"
        let secondHalfLabel = edge.isHorizontal ? "Right Half" : "Bottom Half"
        let firstHalfIcon = edge.isHorizontal ? "arrow.left.to.line" : "arrow.up.to.line"
        let secondHalfIcon = edge.isHorizontal ? "arrow.right.to.line" : "arrow.down.to.line"

        return VStack(spacing: 8) {
            // Header Row: Edge icon & name, active badge, and Split segmented control
            HStack(spacing: 12) {
                Image(systemName: isSplit.wrappedValue ? "square.split.2x1" : primaryAction.wrappedValue.iconName)
                    .foregroundColor(primaryAction.wrappedValue == .none && !isSplit.wrappedValue ? .secondary : .accentColor)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 24)

                HStack(spacing: 6) {
                    Text(edge.displayName)
                        .font(.body)
                        .fontWeight(isSelected ? .semibold : .regular)

                    if isActive {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text("Active")
                            .font(.caption2)
                            .foregroundColor(.green)
                    }
                }

                Spacer()

                Picker("", selection: isSplit) {
                    Text("Full Edge").tag(false)
                    Text("Split Halves").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
            }

            if !isSplit.wrappedValue {
                // Single Full Edge Action Row
                HStack(spacing: 12) {
                    Text(edge.isHorizontal ? "Slide horizontally (left ⇄ right)" : "Slide vertically (up ⇄ down)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.leading, 36)

                    Spacer()

                    actionPicker(selection: primaryAction)
                }
            } else {
                // Split Halves Rows
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: firstHalfIcon)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Text(firstHalfLabel)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.leading, 36)

                        Spacer()

                        actionPicker(selection: primaryAction)
                    }

                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: secondHalfIcon)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Text(secondHalfLabel)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.leading, 36)

                        Spacer()

                        actionPicker(selection: secondaryAction)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedEdge = edge
        }
    }

    private func actionPicker(selection: Binding<EdgeAction>) -> some View {
        Picker("", selection: selection) {
            ForEach(EdgeAction.allCases) { item in
                Label(item.displayName, systemImage: item.iconName)
                    .tag(item)
            }
        }
        .labelsHidden()
        .frame(width: 210)
    }

    // MARK: - Tuning Card

    private var tuningCard: some View {
        TuningSection(title: "Sensitivity & Margin", icon: "ruler") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Edge Margin Depth")
                            .font(.body)
                        Spacer()
                        Text("\(String(format: "%.1f", settings.marginMm)) mm")
                            .font(.body.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { settings.marginMm },
                            set: { val in store.updateEdgeControls { $0.marginMm = val } }
                        ),
                        in: EdgeControlsSettings.marginMmRange,
                        step: 0.5
                    )
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                explainer("How far inward from each physical edge a swipe can begin. Drifting past it before the gesture takes over hands control straight back to normal cursor motion.\n\nOnce a gesture has taken over it gets 10 mm more room than this, so ordinary finger wander partway through a slide doesn't drop it.")

                Divider().padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Activation Travel")
                            .font(.body)
                        Spacer()
                        Text("\(String(format: "%.1f", settings.activationTravelMm)) mm")
                            .font(.body.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { settings.activationTravelMm },
                            set: { val in store.updateEdgeControls { $0.activationTravelMm = val } }
                        ),
                        in: EdgeControlsSettings.activationTravelMmRange,
                        step: 0.5
                    )
                }
                .padding(.horizontal, 12)

                explainer("How far you must slide along an edge before it takes over. This is the main dial for accidental triggers: raise it if edge controls fire while you are just moving the pointer near the rim, lower it if they feel slow to engage.\n\nThe slide also has to run roughly parallel to the edge, so moving diagonally away from it keeps controlling the cursor no matter how far you go.")
            }
            .padding(.bottom, 6)
        }
    }

    // MARK: - Scroll Card

    private var scrollCard: some View {
        TuningSection(title: "Edge Scrolling", icon: "arrow.up.arrow.down") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Scroll Speed")
                            .font(.body)
                        Spacer()
                        Text("\(String(format: "%.0f", settings.scrollSpeed)) pt/mm")
                            .font(.body.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { settings.scrollSpeed },
                            set: { val in store.updateEdgeControls { $0.scrollSpeed = val } }
                        ),
                        in: EdgeControlsSettings.scrollSpeedRange,
                        step: 1
                    )
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                explainer("How much the page moves for each millimetre your finger travels along the edge. Lower is more precise, higher covers a long document in one slide.")

                Divider().padding(.horizontal, 12)

                Toggle("Glide after lifting your finger", isOn: binding(\.scrollMomentum))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                explainer(settings.scrollMomentum
                          ? "A flick keeps scrolling and coasts to a stop, the way two-finger scrolling does."
                          : "Scrolling stops the moment you lift, for tighter control over exactly where you land.")

                Divider().padding(.horizontal, 12)

                Toggle("Reverse scroll direction", isOn: binding(\.invertScroll))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                explainer(settings.invertScroll
                          ? "Sliding up a side edge, or right along a top or bottom edge, moves up the page — the scrollbar convention."
                          : "Sliding up a side edge, or right along a top or bottom edge, moves down the page, matching the system's natural scrolling.")

                explainer("Every edge scrolls vertically, including the top and bottom. The pointer holds still while you scroll, so it always lands on the window it started over.")
                    .padding(.bottom, 2)
            }
            .padding(.bottom, 6)
        }
    }

    // MARK: - Helpers

    private func binding<T>(_ keyPath: WritableKeyPath<EdgeControlsSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { val in store.updateEdgeControls { $0[keyPath: keyPath] = val } }
        )
    }

    private func explainer(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Interactive Trackpad Diagram
// ─────────────────────────────────────────────────────────────────────────────

private struct InteractiveEdgeDiagram: View {
    let settings: EdgeControlsSettings
    @Binding var selectedEdge: TrackpadPhysicalEdge
    let activeEdge: TrackpadPhysicalEdge?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Pad surface background
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1.5)
                    )

                // Edge Strips
                edgeStrips(for: .top, in: geo)
                edgeStrips(for: .bottom, in: geo)
                edgeStrips(for: .left, in: geo)
                edgeStrips(for: .right, in: geo)

                // Trackpad center label
                VStack(spacing: 4) {
                    Image(systemName: "hand.point.up.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("Standard Cursor Area")
                        .font(.caption2)
                        .foregroundColor(.secondary.opacity(0.6))
                }
            }
        }
    }

    @ViewBuilder
    private func edgeStrips(for edge: TrackpadPhysicalEdge, in geo: GeometryProxy) -> some View {
        let w = geo.size.width
        let h = geo.size.height
        let isSplit = settings.isSplit(edge)
        let gap: CGFloat = 3

        switch edge {
        case .top:
            let totalW = w - 48
            let y: CGFloat = 4
            if isSplit {
                let hw = (totalW - gap) / 2
                edgeStrip(edge: edge, action: settings.topEdge, rect: CGRect(x: 24, y: y, width: hw, height: 26))
                edgeStrip(edge: edge, action: settings.topEdgeSecondary, rect: CGRect(x: 24 + hw + gap, y: y, width: hw, height: 26))
            } else {
                edgeStrip(edge: edge, action: settings.topEdge, rect: CGRect(x: 24, y: y, width: totalW, height: 26))
            }

        case .bottom:
            let totalW = w - 48
            let y = h - 30
            if isSplit {
                let hw = (totalW - gap) / 2
                edgeStrip(edge: edge, action: settings.bottomEdge, rect: CGRect(x: 24, y: y, width: hw, height: 26))
                edgeStrip(edge: edge, action: settings.bottomEdgeSecondary, rect: CGRect(x: 24 + hw + gap, y: y, width: hw, height: 26))
            } else {
                edgeStrip(edge: edge, action: settings.bottomEdge, rect: CGRect(x: 24, y: y, width: totalW, height: 26))
            }

        case .left:
            let totalH = h - 8
            let x: CGFloat = 4
            if isSplit {
                let hh = (totalH - gap) / 2
                edgeStrip(edge: edge, action: settings.leftEdge, rect: CGRect(x: x, y: 4, width: 26, height: hh))
                edgeStrip(edge: edge, action: settings.leftEdgeSecondary, rect: CGRect(x: x, y: 4 + hh + gap, width: 26, height: hh))
            } else {
                edgeStrip(edge: edge, action: settings.leftEdge, rect: CGRect(x: x, y: 4, width: 26, height: totalH))
            }

        case .right:
            let totalH = h - 8
            let x = w - 30
            if isSplit {
                let hh = (totalH - gap) / 2
                edgeStrip(edge: edge, action: settings.rightEdge, rect: CGRect(x: x, y: 4, width: 26, height: hh))
                edgeStrip(edge: edge, action: settings.rightEdgeSecondary, rect: CGRect(x: x, y: 4 + hh + gap, width: 26, height: hh))
            } else {
                edgeStrip(edge: edge, action: settings.rightEdge, rect: CGRect(x: x, y: 4, width: 26, height: totalH))
            }
        }
    }

    private func edgeStrip(edge: TrackpadPhysicalEdge, action: EdgeAction, rect: CGRect) -> some View {
        let isSelected = selectedEdge == edge
        let isActive = activeEdge == edge
        let isConfigured = action != .none

        let fillColor: Color = {
            if isActive { return Color.green.opacity(0.35) }
            if isSelected { return Color.accentColor.opacity(0.25) }
            if isConfigured { return Color.accentColor.opacity(0.12) }
            return Color.secondary.opacity(0.08)
        }()

        let strokeColor: Color = {
            if isActive { return Color.green }
            if isSelected { return Color.accentColor }
            if isConfigured { return Color.accentColor.opacity(0.4) }
            return Color.clear
        }()

        return RoundedRectangle(cornerRadius: 8)
            .fill(fillColor)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(strokeColor, lineWidth: (isActive || isSelected) ? 2 : 1)
            )
            .overlay(
                HStack(spacing: 4) {
                    if isConfigured {
                        Image(systemName: action.iconName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(isActive ? .green : (isSelected ? .accentColor : .primary.opacity(0.7)))
                    }
                }
            )
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.15)) {
                    selectedEdge = edge
                }
            }
    }
}
