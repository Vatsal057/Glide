import SwiftUI
import CoreGraphics

private struct AppSwitcherPreviewDeckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let neckWidth: CGFloat = 16
        let neckHeight: CGFloat = 14
        let radius: CGFloat = 18
        let midX = rect.midX
        var path = Path()

        path.move(to: CGPoint(x: midX - neckWidth / 2, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + neckHeight + radius),
            control1: CGPoint(x: midX + neckWidth / 2, y: rect.minY),
            control2: CGPoint(x: rect.maxX, y: rect.minY + neckHeight)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addArc(
            center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius),
            radius: radius,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius),
            radius: radius,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + neckHeight + radius))
        path.addCurve(
            to: CGPoint(x: midX - neckWidth / 2, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.minY + neckHeight),
            control2: CGPoint(x: midX - neckWidth / 2, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

struct AppSwitcherTab: View {
    @EnvironmentObject var store: PreferencesStore
    @State private var screenCaptureGranted = CGPreflightScreenCaptureAccess()

    var body: some View {
        PreferencesPage(symbol: "rectangle.2.swap",
                        title: "App Switcher",
                        summary: headerSubtitle,
                        isOn: enabledBinding) {
            Section {
                Picker(selection: switcherBinding(\.style)) {
                    ForEach(AppSwitcherStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                } label: {
                    RowLabel(title: "Style", info: "Newer: Glide's own switcher, with window previews and each app's windows stacked below.\n\nLegacy: swipes send ⌘Tab and macOS draws its own switcher.\n\nIf Glide's panel can't open, it falls back to the macOS switcher.")
                }
                .pickerStyle(.segmented)
            }

            if store.appSwitcher.style == .newer {
                Section { overlayPreview }
                presentationSection
            } else {
                legacyNotice
            }
            behaviorSection
            movementSection
        }
        .onAppear { screenCaptureGranted = CGPreflightScreenCaptureAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenCaptureGranted = CGPreflightScreenCaptureAccess()
        }
    }

    private var overlayPreview: some View {
        let violet = Color.accentColor
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Preview")
                    .font(.headline)
                Spacer()
                Text("← → apps · ↑ ↓ windows")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    previewApp(name: "Mail", symbol: "envelope.fill", selected: false)
                    previewApp(name: "Notes", symbol: "note.text", selected: true)
                    previewApp(name: "Safari", symbol: "safari.fill", selected: false)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "note.text")
                            .foregroundStyle(violet)
                        Text("Notes")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text("• 2 windows")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ZStack(alignment: .top) {
                        previewWindow(title: "Quick Notes", selected: false)
                            .scaleEffect(0.92)
                            .offset(y: 18)
                        previewWindow(title: "Project Notes", selected: true)
                    }
                    .frame(height: 108)
                }
                .padding(.top, 21)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
                .background(.regularMaterial, in: AppSwitcherPreviewDeckShape())
                .frame(width: 220)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example app switcher with Notes selected and a two-window deck")
        }
    }

    private func previewApp(name: String, symbol: String, selected: Bool) -> some View {
        let violet = Color.accentColor
        return VStack(spacing: 4) {
            ZStack {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(violet.opacity(0.18))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(violet, lineWidth: 2.5)
                        }
                }
                Image(systemName: symbol)
                    .font(.title.weight(.medium))
                    .foregroundStyle(selected ? violet : Color.secondary)
            }
            .frame(width: 52, height: 48)

            Text(name)
                .font(.caption2.weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 64)
        }
    }

    private func previewWindow(title: String, selected: Bool) -> some View {
        let violet = Color.accentColor
        return VStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: 142, height: 58)
                .overlay {
                    Image(systemName: "text.alignleft")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            Text(title)
                .font(.caption2.weight(selected ? .semibold : .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 142)
        }
        .padding(7)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(selected ? violet : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1)
        }
    }
    private var headerSubtitle: String {
        switch store.appSwitcher.style {
        case .newer:
            return "Swipe to pick an app, then a window."
        case .legacy:
            return "Swipe to cycle apps with ⌘Tab."
        }
    }

    private var presentationSection: some View {
        Section("Presentation") {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: screenCaptureGranted ? "macwindow.on.rectangle" : "app.dashed")
                        .foregroundStyle(screenCaptureGranted ? Color.accentColor : Color.secondary)
                        .frame(width: 20)
                    RowLabel(title: screenCaptureGranted ? "Window previews are on" : "Showing app icons",
                             info: screenCaptureGranted
                                ? "Each window on the current Space gets a live preview."
                                : "Allow Screen Recording to see window previews. The switcher works fine without it.")
                    Spacer(minLength: 8)
                    if !screenCaptureGranted {
                        Button("Open Privacy Settings") { openScreenRecordingSettings() }
                    }
                }

                Toggle(isOn: switcherBinding(\.animationsEnabled)) {
                    RowLabel(title: "Animate selection",
                             info: "Uses about twice the CPU while you swipe. Leave off for the lightest switcher.")
                }

        }
    }

    private var legacyNotice: some View {
        Section("Presentation") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        keyCapView(symbol: "command", label: "Cmd")
                        Text("+")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        keyCapView(symbol: "arrow.right.to.line", label: "Tab")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                    }

                    RowLabel(title: "Native macOS switcher", caption: "macOS draws the switcher.")
                }

                StatusLabel(text: "No Screen Recording needed.", kind: .ok)
            }
            .padding(.vertical, 4)
        }
    }

    private var behaviorSection: some View {
        Section("Behavior") {
            Toggle(isOn: switcherBinding(\.restoreMinimizedOnCommit)) {
                RowLabel(title: "Restore minimized windows in fallback",
                         info: "Glide\'s switcher always restores just the window you pick. This is for when it falls back to the macOS switcher.")
            }
        }
    }

    private var movementSection: some View {
        Section("Movement") {
                SliderRow(
                    label: "Step Distance",
                    value: tuningBinding(\.appSwitcherStepThreshold),
                    range: 0.001...0.01,
                    format: "%.3f",
                    info: "How far your fingers travel before the selection moves one app."
                )
                SliderRow(
                    label: "Step Delay",
                    value: tuningBinding(\.appSwitcherDebounce),
                    range: 0.05...0.5,
                    format: "%.2f s",
                    info: "The shortest pause between selection changes."
                )
        }
    }

    private func keyCapView(symbol: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
            Text(label)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.06), radius: 1, x: 0, y: 1)
    }

    private func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { store.appSwitcher.enabled },
            set: { newValue in store.updateAppSwitcher { $0.enabled = newValue } }
        )
    }

    private func switcherBinding<T>(_ keyPath: WritableKeyPath<AppSwitcherSettings, T>) -> Binding<T> {
        Binding(
            get: { store.appSwitcher[keyPath: keyPath] },
            set: { newValue in store.updateAppSwitcher { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func tuningBinding<T>(_ keyPath: WritableKeyPath<GestureTuning, T>) -> Binding<T> {
        Binding(
            get: { store.tuning[keyPath: keyPath] },
            set: { newValue in store.updateTuning { $0[keyPath: keyPath] = newValue } }
        )
    }
}