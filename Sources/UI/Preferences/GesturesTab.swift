import SwiftUI

// ─────────────────────────────────────────────
// MARK: - GesturesTab
//
// Every trigger → action binding in one place: trackpad gestures grouped by
// finger count, then global keyboard shortcuts. Searchable from the toolbar,
// filterable by finger count; the editor sits on the right.
// ─────────────────────────────────────────────

/// What the gesture list shows.
private enum RuleFilter: Hashable {
    case all, fingers(Int), keyboard
}

struct GesturesTab: View {
    @EnvironmentObject var store: PreferencesStore
    @State private var selectedRule: GestureRule.ID? = nil
    @State private var searchText = ""
    @State private var filter: RuleFilter = .all
    @State private var renameTarget: GestureRule.ID? = nil
    @State private var renameText = ""

    private func matches(_ rule: GestureRule) -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return rule.displayName.lowercased().contains(q)
            || rule.action.rawValue.lowercased().contains(q)
            || rule.direction.rawValue.lowercased().contains(q)
            || (rule.triggerShortcut?.displayString.lowercased().contains(q) ?? false)
    }

    private var visibleGroups: [(fingers: Int, rules: [GestureRule])] {
        if filter == .keyboard { return [] }
        return store.rulesGroupedByFingers().compactMap { group in
            if case .fingers(let f) = filter, group.fingers != f { return nil }
            let rules = group.rules.filter(matches)
            return rules.isEmpty ? nil : (fingers: group.fingers, rules: rules)
        }
    }

    private var visibleKeyboardRules: [GestureRule] {
        switch filter {
        case .all, .keyboard: return store.keyboardRules.filter(matches)
        case .fingers:        return []
        }
    }

    private var isEmpty: Bool { visibleGroups.isEmpty && visibleKeyboardRules.isEmpty }

    var body: some View {
        HSplitView {
            // ── Left: rule list ──
            VStack(spacing: 0) {
                Picker("Show", selection: $filter) {
                    Text("All").tag(RuleFilter.all)
                    ForEach(3...5, id: \.self) { n in
                        Text("\(n)").tag(RuleFilter.fingers(n))
                            .help(Text(String(format: String(localized: "%lld-finger gestures"), n)))
                    }
                    Image(systemName: "keyboard").tag(RuleFilter.keyboard)
                        .help("Keyboard shortcuts")
                        .accessibilityLabel("Keyboard shortcuts")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(10)

                List(selection: $selectedRule) {
                    ForEach(visibleGroups, id: \.fingers) { group in
                        Section(header: Text(String(format: String(localized: "%lld Fingers"), group.fingers))) {
                            ForEach(group.rules) { rule in
                                RuleRow(rule: rule)
                                    .tag(rule.id)
                                    .contextMenu { contextMenu(for: rule) }
                            }
                        }
                    }
                    if !visibleKeyboardRules.isEmpty {
                        Section("Keyboard Shortcuts") {
                            ForEach(visibleKeyboardRules) { rule in
                                RuleRow(rule: rule)
                                    .tag(rule.id)
                                    .contextMenu { contextMenu(for: rule) }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .overlay {
                    if isEmpty { listEmptyState }
                }

                Divider()

                HStack {
                    addMenu
                    Spacer()
                    Text(String(format: String(localized: "%lld active · %lld total"),
                                store.rules.filter(\.isActive).count,
                                store.rules.filter { !$0.isDraft }.count))
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .monospacedDigit()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)

            // ── Right: rule editor ──
            Group {
                if let id = selectedRule,
                   let idx = store.rules.firstIndex(where: { $0.id == id }) {
                    RuleEditor(rule: $store.rules[idx], onDelete: {
                        selectedRule = nil
                        store.removeRule(id)
                    }, onDuplicate: {
                        if let newID = store.duplicateRule(id) { selectedRule = newID }
                    })
                    .id(id)
                } else {
                    EmptyHint(symbol: "hand.draw",
                              title: "No Gesture Selected",
                              message: "Pick a gesture or shortcut on the left, or add a new one.")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search gestures")
        .alert("Rename Gesture", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let id = renameTarget { store.renameRule(id, to: renameText) }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        } message: {
            Text("Give this gesture a name you'll recognize, like “Zoom out in Photos”. Leave empty to go back to the automatic name.")
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Trackpad Gesture") { addGesture() }
            Button("Keyboard Shortcut") { addShortcut() }
        } label: {
            Label(filter == .keyboard ? "Add Shortcut" : "Add Gesture", systemImage: "plus")
        } primaryAction: {
            if filter == .keyboard { addShortcut() } else { addGesture() }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func addGesture() {
        let id = store.addRule()
        searchText = ""; filter = .all
        selectedRule = id
    }

    private func addShortcut() {
        searchText = ""
        selectedRule = store.addHotkey()
    }

    @ViewBuilder
    private func contextMenu(for rule: GestureRule) -> some View {
        Button("Rename…") { beginRename(rule) }
        Button("Duplicate") {
            if let newID = store.duplicateRule(rule.id) { selectedRule = newID }
        }
        Divider()
        Button("Delete", role: .destructive) {
            if selectedRule == rule.id { selectedRule = nil }
            store.removeRule(rule.id)
        }
    }

    private func beginRename(_ rule: GestureRule) {
        renameText = rule.name ?? ""
        renameTarget = rule.id
    }

    private var listEmptyState: some View {
        Group {
            if !searchText.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "No Matches",
                          message: "Try a different search or filter.")
            } else if filter == .keyboard {
                EmptyHint(symbol: "keyboard", title: "No Keyboard Shortcuts",
                          message: "Add a global shortcut to run any Glide action from anywhere.")
            } else {
                EmptyHint(symbol: "hand.draw", title: "No Gestures Yet",
                          message: "Click Add Gesture to create your first one.")
            }
        }
    }
}

// MARK: - Rule Row

struct RuleRow: View {
    let rule: GestureRule
    @EnvironmentObject var store: PreferencesStore

    private var modifierSymbol: String? {
        switch rule.modifierFilter {
        case .shiftHeld:   return "⇧"
        case .controlHeld: return "⌃"
        case .optionHeld:  return "⌥"
        case .commandHeld: return "⌘"
        default:           return nil
        }
    }

    /// "⇧ Swipe Up · Fast · Safari" — the whole trigger in one readable line.
    private var triggerLine: String {
        var parts: [String] = []
        if rule.isKeyboardBinding {
            parts.append(rule.triggerShortcut?.displayString ?? "No shortcut set")
        } else {
            parts.append([modifierSymbol, rule.direction.displayName].compactMap { $0 }.joined(separator: " "))
            if rule.direction == .forceClick && rule.zone != .any { parts.append(rule.zone.displayName) }
            if rule.direction.hasSpeed && rule.speed != .any { parts.append(rule.speed.displayName) }
        }
        if rule.appFilter != nil { parts.append(store.appFilterLabel(for: rule.appFilter)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: rule.action.iconName)
                .font(.body.weight(.medium))
                .foregroundStyle(rule.isActive ? Color.accentColor : Color.secondary)
                .frame(width: 28, height: 28)
                .background((rule.isActive ? Color.accentColor : Color.secondary).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(rule.displayName)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    if !rule.isKeyboardBinding {
                        Image(systemName: rule.direction.iconName)
                            .imageScale(.small)
                            .accessibilityHidden(true)
                    }
                    Text(triggerLine)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if store.isRuleShadowed(rule) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("Overridden by another gesture with the same trigger")
                    .accessibilityLabel("Overridden by another gesture")
            } else if rule.isDraft {
                Text("Not set up")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !rule.isEnabled {
                Text("Off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .opacity(rule.isActive ? 1 : 0.6)
    }
}


// MARK: - Rule Editor

struct RuleEditor: View {
    @Binding var rule: GestureRule
    var onDelete: () -> Void = {}
    var onDuplicate: () -> Void = {}
    @EnvironmentObject var store: PreferencesStore
    @State private var showMenuPicker = false
    @State private var showConditions = false

    private var autoName: String {
        var copy = rule
        copy.name = nil
        return copy.displayName
    }

    private var categorizedActions: [(String, [GestureAction])] {
        GestureAction.catalog.map { category, actions in
            (category, actions.filter { !Settings.isAppSwitcherAction($0) })
        }
    }

    private var continuousActions: [(String, [GestureAction])] {
        categorizedActions.compactMap { category, actions in
            let filtered = actions.filter {
                $0 != .openApp && $0 != .customMenuItem
                    && $0 != .runShortcut && $0 != .runShellCommand && $0 != .runAppleScript
            }
            return filtered.isEmpty ? nil : (category, filtered)
        }
    }

    private var supportsContinuousGestures: Bool {
        rule.direction == .swipeLeftRight || rule.direction == .swipeUpDown
    }

    private var reservedBanner: String? {
        guard store.appSwitcher.enabled else { return nil }
        return String(localized: "3-finger left/right swipes belong to App Switcher. Hold a modifier key to use them here.")
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Header toolbar ──
            HStack(spacing: 12) {
                Image(systemName: rule.action.iconName)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    TextField(autoName, text: Binding(
                        get: { rule.name ?? "" },
                        set: { newValue in
                            let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                            rule.name = trimmed.isEmpty ? nil : newValue
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.headline)

                    Text(rule.name == nil ? "Type to name this gesture" : autoName)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if store.isRuleShadowed(rule) {
                    Label("Overridden", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle(rule.isEnabled ? "Enabled" : "Disabled", isOn: $rule.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(rule.isEnabled ? "Disable gesture" : "Enable gesture")

                Button { onDuplicate() } label: {
                    Image(systemName: "square.on.square")
                }
                .buttonStyle(.borderless)
                .help("Duplicate gesture")
                .accessibilityLabel("Duplicate gesture")

                Button(role: .destructive) { onDelete() } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete gesture")
                .accessibilityLabel("Delete gesture")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // ── Reserved banner ──
            if let banner = reservedBanner,
               store.isDirectionReservedByAppSwitcher(fingers: rule.fingers, direction: rule.direction,
                                                      modifierFilter: rule.modifierFilter) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "rectangle.2.swap")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(banner).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.08))
                Divider()
            }

            // ── Trackpad gesture animation preview ──
            if !rule.isKeyboardBinding {
                VStack(spacing: 0) {
                    GestureAnimationView(rule: rule)
                        .padding(.vertical, 12)
                }
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.03))
                Divider()
            }

            // ── Main form ──
            Form {

                // WHEN
                Section {
                    if rule.isKeyboardBinding {
                        LabeledContent("Shortcut") {
                            VStack(alignment: .leading, spacing: 5) {
                                ShortcutRecorderView(shortcut: $rule.triggerShortcut)
                                if rule.triggerShortcut != nil && !rule.triggerIsRegisterable {
                                    Text("Include at least one modifier key (⌘ ⌥ ⌃ ⇧).")
                                        .font(.caption).foregroundStyle(.orange)
                                } else {
                                    Text("Captured globally — avoid combos other apps rely on.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onChange(of: rule.triggerShortcut) { _ in
                            if rule.triggerIsRegisterable && rule.action != .doNothing {
                                store.markRuleConfigured(rule.id)
                            }
                        }
                    } else {
                        let availableDirections = GestureDirection.allCases.filter {
                            !store.isDirectionReservedByAppSwitcher(fingers: rule.fingers, direction: $0,
                                                                    modifierFilter: rule.modifierFilter)
                        }

                        Picker("Fingers", selection: $rule.fingers) {
                            ForEach(3...5, id: \.self) { f in Text("\(f)").tag(f) }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: rule.fingers) { _ in
                            if store.isDirectionReservedByAppSwitcher(fingers: rule.fingers, direction: rule.direction,
                                                                      modifierFilter: rule.modifierFilter),
                               let fallback = availableDirections.first { rule.direction = fallback }
                        }

                        Picker("Gesture", selection: $rule.direction) {
                            ForEach(availableDirections, id: \.self) { dir in
                                Label(dir.displayName, systemImage: dir.iconName).tag(dir)
                            }
                        }
                        .onChange(of: rule.modifierFilter) { _ in
                            if store.isDirectionReservedByAppSwitcher(fingers: rule.fingers, direction: rule.direction,
                                                                      modifierFilter: rule.modifierFilter),
                               let fallback = availableDirections.first { rule.direction = fallback }
                        }
                        .onChange(of: rule.direction) { _ in
                            if !supportsContinuousGestures { rule.continuous = false }
                        }

                        Picker("Modifier", selection: $rule.modifierFilter) {
                            ForEach(ModifierFilter.allCases, id: \.self) { m in
                                Text(m.displayName).tag(m)
                            }
                        }

                        if rule.direction.hasSpeed {
                            Picker("Speed", selection: $rule.speed) {
                                ForEach(GestureSpeed.allCases, id: \.self) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        if rule.direction == .forceClick {
                            Picker("Trackpad Zone", selection: $rule.zone) {
                                ForEach(TrackpadZone.allCases, id: \.self) { z in
                                    Text(z.displayName).tag(z)
                                }
                            }
                        }
                    }
                } header: {
                    Text("When")
                }

                // DO
                Section {
                    if rule.continuous && supportsContinuousGestures {
                        LabeledContent("Action") {
                            Text("See Continuous Gestures below").foregroundStyle(.secondary)
                        }
                    } else {
                        primaryActionRows
                    }

                    HapticRow(
                        title: "Haptic",
                        info: "Overrides this gesture's haptic from Tuning › Haptics.",
                        automaticLabel: "From Tuning",
                        pattern: $rule.hapticPattern,
                        level: Binding(get: { Haptic.levelForRule(rule) },
                                       set: { rule.hapticIntensity = $0 }),
                        resolved: { Haptic.patternForRule(rule) })
                    if rule.hapticIntensity != nil {
                        HStack {
                            Spacer()
                            Button("Use Tuning intensity") { rule.hapticIntensity = nil }
                                .controlSize(.small)
                        }
                    }

                    if supportsContinuousGestures {
                        Toggle("Continuous Gestures", isOn: $rule.continuous)
                            .onChange(of: rule.continuous) { enabled in
                                if enabled { rule.reciprocalEnabled = false; rule.reciprocalAction = nil }
                            }
                    }
                } header: {
                    Text("Do")
                }

                // CONTINUOUS detail (only when toggled on)
                if rule.continuous && supportsContinuousGestures {
                    Section {
                        primaryActionRows

                        phaseActionRow(label: "Swiping Forward",
                                       action: $rule.continuousPositiveAction,
                                       shortcut: $rule.continuousPositiveShortcut,
                                       keyboard: $rule.continuousPositiveKeyboard)

                        phaseActionRow(label: "Swiping Back",
                                       action: $rule.continuousNegativeAction,
                                       shortcut: $rule.continuousNegativeShortcut,
                                       keyboard: $rule.continuousNegativeKeyboard)

                        phaseActionRow(label: "On Release",
                                       action: $rule.continuousEndAction,
                                       shortcut: $rule.continuousEndShortcut,
                                       keyboard: $rule.continuousEndKeyboard)
                    } header: {
                        Text("Continuous Gestures")
                    }
                }

                // CONDITIONS (collapsed by default)
                Section {
                    DisclosureGroup("Conditions", isExpanded: $showConditions) {
                        Picker("App", selection: $rule.appFilter) {
                            Text("Any App").tag(String?.none)
                            Divider()
                            ForEach(store.runningApps()) { app in
                                Text(app.name).tag(String?.some(app.bundleID))
                            }
                        }

                        Picker("Window State", selection: $rule.windowStateFilter) {
                            ForEach(WindowStateFilter.allCases, id: \.self) { w in
                                Text(w.displayName).tag(w)
                            }
                        }

                        if rule.direction.hasSpeed && !rule.continuous {
                            Toggle("Reverse Gesture Undoes Action", isOn: $rule.reciprocalEnabled)

                            if rule.reciprocalEnabled {
                                Picker("Reverse Action", selection: Binding<GestureAction>(
                                    get: { rule.reciprocalAction ?? rule.action.inverseAction ?? .doNothing },
                                    set: { rule.reciprocalAction = $0 }
                                )) {
                                    ForEach(categorizedActions, id: \.0) { cat, actions in
                                        Section(L(cat)) {
                                            ForEach(actions, id: \.self) { action in
                                                Label(action.displayName, systemImage: action.iconName).tag(action)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

            }
            .formStyle(.grouped)
        }
    }

    // MARK: - Action sub-editors

    @ViewBuilder
    private var primaryActionRows: some View {
        Picker("Action", selection: $rule.action) {
            ForEach(categorizedActions, id: \.0) { cat, actions in
                Section(L(cat)) {
                    ForEach(actions, id: \.self) { action in
                        Label(action.displayName, systemImage: action.iconName).tag(action)
                    }
                }
            }
        }
        .onChange(of: rule.action) { newValue in
            if newValue == .customMenuItem  { rule.menuItemPath = nil }
            if newValue == .customShortcut  { rule.customShortcut = nil }
            if newValue == .advancedKeyboard { rule.advancedKeyboard = [] }
            if newValue == .runShortcut     { rule.shortcutName = nil }
            if newValue == .runShellCommand || newValue == .runAppleScript { rule.script = nil }
            if rule.isDraft && newValue != .doNothing
                && newValue != .customMenuItem && newValue != .customShortcut
                && newValue != .advancedKeyboard && newValue != .runShortcut
                && newValue != .runShellCommand && newValue != .runAppleScript {
                store.markRuleConfigured(rule.id)
            }
        }

        if rule.action == .customMenuItem {
            Picker("Target App", selection: Binding<String?>(
                get: { rule.appFilter }, set: { rule.appFilter = $0 }
            )) {
                Text("Frontmost App").tag(String?.none)
                Divider()
                ForEach(store.runningApps()) { app in
                    Text(app.name).tag(String?.some(app.bundleID))
                }
            }

            LabeledContent("Menu Item") {
                HStack {
                    Text(rule.menuItemLabel ?? "Not selected")
                        .foregroundStyle(rule.menuItemPath == nil ? .secondary : .primary)
                    Button("Choose…") { showMenuPicker = true }
                        .buttonStyle(.link)
                }
            }
            .sheet(isPresented: $showMenuPicker) {
                MenuItemPickerSheet(
                    bundleID: rule.appFilter,
                    targetLabel: store.menuItemTargetLabel(bundleID: rule.appFilter),
                    selectedPath: $rule.menuItemPath
                )
                .onDisappear { if rule.menuItemPath != nil { store.markRuleConfigured(rule.id) } }
            }
        }

        if rule.action == .openApp {
            LabeledContent("App") {
                HStack {
                    Text(store.appLabel(for: rule.appPath))
                        .foregroundStyle(rule.appPath == nil ? .secondary : .primary)
                    Button("Choose…") { store.chooseApp(for: rule.id) }
                        .buttonStyle(.link)
                }
            }
        }

        if rule.action == .customShortcut {
            LabeledContent("Shortcut") {
                VStack(alignment: .leading, spacing: 5) {
                    ShortcutRecorderView(shortcut: $rule.customShortcut)
                    Text("Records the key combination Glide sends when this gesture fires.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: rule.customShortcut) { _ in
                if rule.customShortcut?.isValid == true { store.markRuleConfigured(rule.id) }
            }
        }

        if rule.action == .advancedKeyboard {
            LabeledContent("Keyboard Steps") {
                KeyboardSequenceEditor(steps: $rule.advancedKeyboard)
            }
        }

        if rule.action == .runShortcut {
            LabeledContent("Shortcut Name") {
                VStack(alignment: .leading, spacing: 5) {
                    TextField("Exact name from Shortcuts.app", text: Binding(
                        get: { rule.shortcutName ?? "" },
                        set: { rule.shortcutName = $0.isEmpty ? nil : $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if rule.shortcutName != nil { store.markRuleConfigured(rule.id) } }
                    Text("Runs the shortcut via Shortcuts.app when the gesture fires.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: rule.shortcutName) { _ in
                if !(rule.shortcutName ?? "").isEmpty { store.markRuleConfigured(rule.id) }
            }
        }

        if rule.action == .runShellCommand || rule.action == .runAppleScript {
            LabeledContent(rule.action == .runShellCommand ? "Command" : "Script") {
                VStack(alignment: .leading, spacing: 5) {
                    TextEditor(text: Binding(
                        get: { rule.script ?? "" },
                        set: { rule.script = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 60, maxHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    Text(rule.action == .runShellCommand
                         ? "Runs with /bin/zsh -c in the background."
                         : "Runs with osascript in the background.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: rule.script) { _ in
                if !(rule.script ?? "").isEmpty { store.markRuleConfigured(rule.id) }
            }
        }
    }

    @ViewBuilder
    private func phaseActionRow(
        label: String,
        action: Binding<GestureAction>,
        shortcut: Binding<KeyboardShortcut?>,
        keyboard: Binding<[KeyboardInputStep]>
    ) -> some View {
        Picker(label, selection: action) {
            ForEach(continuousActions, id: \.0) { cat, actions in
                Section(L(cat)) {
                    ForEach(actions, id: \.self) { a in
                        Label(a.displayName, systemImage: a.iconName).tag(a)
                    }
                }
            }
        }
        if action.wrappedValue == .customShortcut {
            LabeledContent("\(label) Shortcut") {
                ShortcutRecorderView(shortcut: shortcut)
            }
        }
        if action.wrappedValue == .advancedKeyboard {
            LabeledContent("\(label) Keys") {
                KeyboardSequenceEditor(steps: keyboard)
            }
        }
    }
}

// MARK: - Keyboard Sequence Editor

struct KeyboardSequenceEditor: View {
    @Binding var steps: [KeyboardInputStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if steps.isEmpty {
                Text("No keyboard input")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach($steps) { $step in
                    KeyboardStepRow(step: $step) {
                        steps.removeAll { $0.id == step.id }
                    }
                }
            }

            Button {
                steps.append(KeyboardInputStep())
            } label: {
                Label("Add Keyboard Step", systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

struct KeyboardStepRow: View {
    @Binding var step: KeyboardInputStep
    let onDelete: () -> Void

    private var shortcutBinding: Binding<KeyboardShortcut?> {
        Binding(
            get: {
                KeyboardShortcut(
                    keyCode: step.keyCode,
                    command: step.event == .tap && step.command,
                    shift: step.event == .tap && step.shift,
                    control: step.event == .tap && step.control,
                    option: step.event == .tap && step.option
                )
            },
            set: { shortcut in
                guard let shortcut else { return }
                step.keyCode = shortcut.keyCode
                if step.event == .tap {
                    step.command = shortcut.command
                    step.shift = shortcut.shift
                    step.control = shortcut.control
                    step.option = shortcut.option
                } else {
                    step.command = false
                    step.shift = false
                    step.control = false
                    step.option = false
                }
            }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $step.event) {
                ForEach(KeyboardInputEvent.allCases, id: \.self) { event in
                    Text(event.label).tag(event)
                }
            }
            .frame(width: 92)

            ShortcutRecorderView(shortcut: shortcutBinding)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .font(.caption)
    }
}

// MARK: - Menu Item Picker

struct MenuItemPickerSheet: View {
    let bundleID: String?
    let targetLabel: String
    @Binding var selectedPath: [String]?
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var options: [MenuItemOption] = []
    @State private var failureReason: String?
    @State private var didLoad = false

    private var filtered: [MenuItemOption] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return options }
        return options.filter { $0.displayTitle.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose Menu Item")
                .font(.headline)

            Text(String(format: String(localized: "Target: %@"), targetLabel))
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Search", text: $searchText)
                .textFieldStyle(.roundedBorder)

            if !didLoad {
                ProgressView("Loading menus…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if options.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No Menu Items Found")
                        .font(.headline)
                    Text(failureReason ?? "Open \(targetLabel) and try again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filtered) { option in
                    Button {
                        selectedPath = option.path
                        dismiss()
                    } label: {
                        Text(option.displayTitle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button("Refresh") { reload() }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(width: 520, height: 440)
        .onAppear { reload() }
    }

    private func reload() {
        didLoad = false
        failureReason = nil
        let bundle = bundleID
        Task {
            let result = await MenuItemCatalog.scanAsync(bundleID: bundle)
            options = result.options
            failureReason = result.failureReason
            didLoad = true
        }
    }
}


// Add an extension for icon names based on GestureAction.
extension GestureAction {
    var iconName: String {
        switch self {
        // App control
        case .quitApp:            return "power"
        case .forceQuitApp:       return "xmark.octagon"
        case .quitFrontmost:      return "stop.circle"
        case .hideApp:            return "eye.slash"
        case .hideOthers:         return "eye.slash.fill"
        case .openApp:            return "app"
        case .appSwitcherNext:    return "arrow.right.square"
        case .appSwitcherPrev:    return "arrow.left.square"
        case .switchAppNext:      return "chevron.right.circle"
        case .switchAppPrev:      return "chevron.left.circle"
        case .customMenuItem:     return "list.bullet.rectangle"
        case .customShortcut:     return "keyboard"
        case .advancedKeyboard:   return "keyboard.badge.ellipsis"
        case .runShortcut:        return "square.2.layers.3d"
        case .runShellCommand:    return "terminal"
        case .runAppleScript:     return "applescript"
        // Window management
        case .minimizeWindow:     return "minus.square"
        case .minimizeAllApps:    return "minus.square.fill"
        case .restoreMinimizedApps: return "square.stack"
        case .maximizeWindow:     return "plus.square"
        case .restoreWindow:      return "arrow.down.right.and.arrow.up.left"
        case .closeWindow:        return "xmark.square"
        case .enterFullscreen:    return "arrow.up.backward.and.arrow.down.forward"
        case .exitFullscreen:     return "arrow.down.right.and.arrow.up.left.square"
        case .toggleFullscreen:   return "arrow.up.left.and.arrow.down.right"
        case .cycleWindows:       return "rectangle.on.rectangle"
        case .snapLeft:           return "rectangle.lefthalf.inset.filled"
        case .snapRight:          return "rectangle.righthalf.inset.filled"
        case .snapTopLeft:        return "rectangle.leadingthird.inset.filled"
        case .snapTopRight:       return "rectangle.trailingthird.inset.filled"
        case .snapBottomLeft:     return "square.bottomthird.inset.filled"
        case .snapBottomRight:    return "square.leadingthird.inset.filled"
        case .centerWindow:       return "square.center.inset.filled"
        case .moveNextDisplay:    return "display.2"
        // Mission Control
        case .missionControl:     return "rectangle.3.group"
        case .appExpose:          return "uiwindow.split.2x1"
        case .showDesktop:        return "macwindow"
        case .launchpad:          return "square.grid.3x3"
        // Screenshots
        case .screenshotArea:           return "viewfinder"
        case .screenshotFull:           return "camera"
        case .screenshotAreaClipboard:  return "viewfinder.circle"
        case .screenshotFullClipboard:  return "camera.fill"
        case .screenshotToolbar:        return "camera.viewfinder"
        // Media & display
        case .playPause:      return "playpause"
        case .nextTrack:      return "forward.end"
        case .previousTrack:  return "backward.end"
        case .volumeUp:       return "speaker.wave.3"
        case .volumeDown:     return "speaker.wave.1"
        case .muteToggle:     return "speaker.slash"
        case .brightnessUp:   return "sun.max"
        case .brightnessDown: return "sun.min"
        // System
        case .spotlight:    return "magnifyingglass.circle"
        case .notifCenter:  return "bell"
        case .lockScreen:   return "lock"
        case .sleep:        return "moon"
        case .emptyTrash:   return "trash"
        case .openFinder:   return "folder"
        case .openDownloads: return "arrow.down.circle"
        // Other
        case .doNothing:    return "slash.circle"
        }
    }
}
extension GestureDirection {
    var iconName: String {
        switch self {
        case .click: return "hand.point.up.left"
        case .forceClick: return "hand.point.up.left.fill"
        case .tapHold: return "hand.tap.fill"
        case .swipeLeftRight: return "arrow.left.and.right"
        case .swipeUpDown: return "arrow.up.and.down"
        case .swipeLeft: return "arrow.left"
        case .swipeRight: return "arrow.right"
        case .swipeUp: return "arrow.up"
        case .swipeDown: return "arrow.down"
        }
    }
}

