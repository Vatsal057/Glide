import Combine
import SwiftUI
import ServiceManagement

struct GeneralTab: View {
    @EnvironmentObject var store: PreferencesStore
    @ObservedObject private var updater = UpdateChecker.shared

    var body: some View {
        Form {
            permissionSection

            Section("Behavior") {
                Toggle("Launch Glide at login", isOn: Binding(get: { store.launchAtLoginEnabled }, set: store.updateLaunchAtLogin))
                Picker(selection: Binding(get: { store.windowTargetingMode == .focusedThenCursor }, set: { b in store.updateWindowTargetingMode(b ? .focusedThenCursor : .cursorThenFocused) })) {
                    Text("Focused window first").tag(true)
                    Text("Window under pointer first").tag(false)
                } label: {
                    RowLabel(title: "Window actions target", info: "Which window snap, close, and minimize act on.")
                }
            }

            hapticsCard
            nativeGesturesCard
            backupSection
            aboutCard
            diagnosticsSection
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .onAppear {
            store.reload()
            updater.checkIfDue()
        }
        .onChange(of: store.configAlert) { alert in
            if alert != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    if store.configAlert == alert {
                        store.configAlert = nil
                    }
                }
            }
        }
    }

    // MARK: - Permission

    private var permissionSection: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: store.accessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.title2)
                    .foregroundStyle(store.accessibilityGranted ? Color.accentColor : Color.orange)
                    .frame(width: 44, height: 44)
                    .background((store.accessibilityGranted ? Color.accentColor : Color.orange).opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(store.accessibilityGranted ? "Glide has the access it needs" : "Glide needs Accessibility access")
                        .font(.title3.weight(.semibold))
                    Text(store.accessibilityGranted
                         ? "Nothing leaves your Mac."
                         : "Turn Glide on in System Settings.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                if !store.accessibilityGranted {
                    Button("Open System Settings") {
                        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                        NSWorkspace.shared.open(url)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Haptics

    private var hapticsCard: some View {
        Section {
            Toggle(isOn: Binding(get: { store.hapticFeedbackEnabled }, set: store.updateHapticFeedback)) {
                RowLabel(title: "Haptic feedback", info: "A tap on the trackpad when Glide recognizes a gesture. Choosing a pattern below plays it.")
            }

            if store.hapticFeedbackEnabled {
                LabeledContent {
                    Slider(value: Binding(get: { store.hapticStrength }, set: store.updateHapticStrength),
                           in: 0...1) { editing in
                        if !editing { HapticEngine.shared.play(.coinDrop) }   // feel the new level
                    }
                } label: {
                    RowLabel(title: "Pattern strength",
                             info: "How hard waveform patterns (Soft Tick, Tap, Knock, Heavy Impact, Double Tap, Triple Buzz, Rising, Falling, Heartbeat, Coin Drop, Rebound, Fireworks and Spring) play. The far right is the trackpad's maximum.")
                }

                DisclosureGroup("Customize patterns") {
                    ForEach(HapticEvent.allCases, id: \.self) { event in
                        Picker(event.displayName, selection: Binding(
                            get: { store.hapticAssignments[event] ?? event.defaultPattern },
                            set: { store.updateHapticPattern($0, for: event) })) {
                            ForEach(HapticPattern.allCases, id: \.self) { pattern in
                                Text(pattern.displayName).tag(pattern)
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Reset Haptics") { store.resetHapticAssignments() }
                    }
                }
            }
        } header: {
            Text("Haptics")
        }
    }

    // MARK: - Native Gesture Conflicts

    private var nativeGesturesCard: some View {
        Section("macOS Gesture Conflicts") {
                Toggle(isOn: Binding(get: { store.autoDisableNativeGestures },
                                     set: store.updateAutoDisableNativeGestures)) {
                    RowLabel(title: "Turn off clashing macOS gestures",
                             info: "When a built-in macOS gesture shares a trigger with one of yours.")
                }

                if store.nativeConflicts.isEmpty {
                    StatusLabel(text: "No conflicts — no macOS gesture shares a trigger with yours.", kind: .ok)
                } else {
                    ForEach(store.nativeConflicts) { conflict in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(conflict.native.title)
                                    .font(.callout.weight(.medium))
                                Text("Collides with: \(conflict.glideTriggers.joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                if !conflict.native.appliesWithoutLogout {
                                    Text("May need a log out & back in to fully take effect.")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Button("Disable") { store.disableNativeConflict(conflict) }
                                .help("Turns the native macOS gesture off (restarts the Dock)")
                        }
                    }

                    if store.nativeConflicts.count > 1 {
                        HStack {
                            Spacer()
                            Button("Disable All Conflicts") { store.disableAllNativeConflicts() }
                        }
                    }
                }

                // ── Re-enable anything Glide turned off ──
                if !store.disabledNativeGestures.isEmpty {
                    HStack {
                        Text("Turned off by Glide")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if store.disabledNativeGestures.count > 1 {
                            Button("Re-enable All") { store.reEnableAllNativeGestures() }
                        }
                    }

                    ForEach(store.disabledNativeGestures) { gesture in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "slash.circle")
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                            Text(gesture.title)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Re-enable") { store.reEnableNativeGesture(gesture) }
                                .help("Restores the native macOS gesture to how it was before Glide disabled it")
                        }
                    }
                }
        }
    }

    // MARK: - About

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var aboutCard: some View {
        Section("About") {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Glide").font(.headline)
                            Text("v\(appVersion)").font(.caption.weight(.medium)).materialPill()
                        }
                        Text("Free and open source. Everything stays on your Mac.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Welcome Tour") {
                        OnboardingController.shared.show()
                    }
                    Button("GitHub") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/Vatsal057/Glide")!)
                    }
                }
                .padding(.vertical, 4)

                updateRow
        }
    }

    // MARK: - Updates

    private var updateRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                updateStatus
                Spacer()
                updateActions
            }

            if case .downloading(let fraction) = updater.state {
                // Indeterminate when GitHub didn't send a content length.
                if let fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
        }
    }

    @ViewBuilder
    private var updateActions: some View {
        switch updater.state {
        case .available(let update):
            HStack(spacing: 8) {
                Button("Release Notes") { NSWorkspace.shared.open(update.pageURL) }
                Button(update.canSelfInstall ? "Download & Install" : "Download") {
                    updater.downloadAndInstall(update)
                }
                .buttonStyle(.borderedProminent)
            }

        case .installed:
            Button("Relaunch Now") { updater.relaunch() }
                .buttonStyle(.borderedProminent)

        case .manualInstall(let dmg, _):
            Button("Open Installer") { updater.revealDownload(dmg) }
                .buttonStyle(.borderedProminent)

        case .downloading, .installing:
            EmptyView()

        case .idle, .checking, .upToDate, .failed:
            Button("Check for Updates") { updater.check() }
                .disabled(updater.state.isBusy)
        }
    }

    @ViewBuilder
    private var updateStatus: some View {
        switch updater.state {
        case .idle:
            EmptyView()

        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…").font(.callout).foregroundStyle(.secondary)
            }

        case .upToDate:
            StatusLabel(text: "You're on the latest version", kind: .ok)

        case .available(let update):
            Label("Update available — \(update.tag)", systemImage: "arrow.down.circle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .materialPill()
                .shimmer(active: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)

        case .downloading(let fraction):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(fraction.map { "Downloading… \(Int($0 * 100))%" } ?? "Downloading…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Installing…").font(.callout).foregroundStyle(.secondary)
            }

        case .installed(let version):
            StatusLabel(text: "Updated to v\(version) — relaunch to finish", kind: .ok)

        case .manualInstall(_, let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsSection: some View {
        Section {
            Toggle(isOn: Binding(get: { store.debugLoggingEnabled }, set: store.updateDebugLogging)) {
                RowLabel(title: "Debug logging", info: "Writes gesture details to Console. Leave off unless you're reporting a bug.")
            }
            DisclosureGroup("Gesture statistics") {
                statRow("Total gestures", "\(store.rules.count)")
                statRow("Active gestures", "\(store.rules.filter(\.isActive).count)")
                statRow("Finger counts in use", "\(store.diagnostics.configuredFingerCounts)")
                statRow("Open App gestures missing an app", "\(store.diagnostics.openAppRulesMissingTarget)",
                        warn: store.diagnostics.openAppRulesMissingTarget > 0)
                statRow("Reverse-undo pairs", "\(store.rules.filter { $0.reciprocalEnabled && $0.direction.hasSpeed }.count)")
                statRow("Gestures needing a modifier key", "\(store.rules.filter { $0.modifierFilter != .any }.count)")
            }
        } header: {
            Text("Diagnostics")
        }
    }

    private func statRow(_ label: String, _ value: String, warn: Bool = false) -> some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                if warn {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Needs attention")
                }
                Text(value).monospacedDigit()
            }
        }
    }

    // MARK: - Backup

    private var configPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent("Glide/config.yaml").path
    }

    private var backupSection: some View {
        Section {
            LabeledContent {
                Button("Show in Finder") { openConfigFolder() }
            } label: {
                RowLabel(title: "Configuration file", caption: configPath)
                    .textSelection(.enabled)
            }

            if let alert = store.configAlert {
                switch alert {
                case .exportSuccess(let path):
                    StatusLabel(text: "Exported to \(path)", kind: .ok)
                case .importSuccess:
                    StatusLabel(text: "Configuration imported.", kind: .ok)
                case .error(let msg):
                    StatusLabel(text: msg, kind: .warning)
                }
            }

            HStack {
                Button("Export…") { store.exportConfig() }
                    .help("Save your gestures and settings as a .yaml file")
                Button("Import…") { store.importConfig() }
                    .help("Replace your gestures and settings with a saved .yaml file")
                Spacer()
                Button("Reset Gestures…", role: .destructive) { confirmReset() }
            }
        } header: {
            Text("Backup")
        }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset to Default Gestures?"
        alert.informativeText = "This will replace all your gestures with the built-in defaults. This cannot be undone."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        if alert.runModal() == .alertFirstButtonReturn {
            store.resetRules()
        }
    }

    private func openConfigFolder() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let glideDir = support.appendingPathComponent("Glide")
        try? FileManager.default.createDirectory(at: glideDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(glideDir)
    }
}
