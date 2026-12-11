import SwiftUI
import AppKit

enum PrefsTab: String, CaseIterable, Identifiable {
    case gestures      = "Gestures"
    case appSwitcher   = "App Switcher"
    case edgeControls  = "Edge Controls"
    case trackPoint    = "TrackPoint"
    case surfaceFeel   = "Surface Feel"
    case tuning        = "Tuning"
    case general       = "General"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .gestures:      return "hand.draw"
        case .appSwitcher:   return "rectangle.2.swap"
        case .edgeControls:  return "rectangle.inset.filled"
        case .trackPoint:    return "dot.circle.and.hand.point.up.left.fill"
        case .surfaceFeel:   return "waveform"
        case .tuning:        return "slider.horizontal.3"
        case .general:       return "gearshape"
        }
    }

    /// Sidebar grouping: what Glide does, how the trackpad feels, Glide itself.
    /// `.surfaceFeel` is deliberately absent: the feature is fully built and
    /// defaults to off, but its tab stays hidden until it ships — adding it
    /// back to the Trackpad group is the whole release switch.
    static let groups: [(title: String?, tabs: [PrefsTab])] = [
        ("Actions",  [.gestures, .appSwitcher]),
        ("Trackpad", [.edgeControls, .trackPoint, .tuning]),
        (nil,        [.general]),
    ]
}

/// Lets other parts of the app decide which tab the Preferences window opens on.
///
/// Held outside the view so callers can set it *before* the window exists —
/// posting a notification at a window that hasn't been created yet would land
/// on nothing.
@MainActor
final class PreferencesNavigator: ObservableObject {
    static let shared = PreferencesNavigator()
    private init() {}

    @Published var tab: PrefsTab = .gestures
}

struct PreferencesWindow: View {
    @ObservedObject private var navigator = PreferencesNavigator.shared
    @EnvironmentObject var preferencesStore: PreferencesStore
    @EnvironmentObject var engineBridge: EngineBridge

    private var selectedTab: PrefsTab { navigator.tab }

    var body: some View {
        NavigationSplitView {
            List(selection: $navigator.tab) {
                ForEach(PrefsTab.groups, id: \.tabs) { group in
                    Section {
                        ForEach(group.tabs) { tab in
                            sidebarRow(tab).tag(tab)
                        }
                    } header: {
                        if let title = group.title { Text(title) }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
            .safeAreaInset(edge: .bottom) { sidebarStatus }
        } detail: {
            Group {
                switch selectedTab {
                case .gestures:      GesturesTab()
                case .appSwitcher:   AppSwitcherTab()
                case .edgeControls:  EdgeControlsTab()
                case .trackPoint:    TrackPointTab()
                case .surfaceFeel:   FeelTab()
                case .tuning:        TuningTab()
                case .general:       GeneralTab()
                }
            }
            .navigationTitle(L(selectedTab.rawValue))
        }
        // ponytail: bounded so sliders never stretch across a full-screen window
        .frame(minWidth: 860, idealWidth: 980, maxWidth: 1240,
               minHeight: 560, idealHeight: 700)
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        .onDisappear {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func sidebarRow(_ tab: PrefsTab) -> some View {
        HStack {
            Label(L(tab.rawValue), systemImage: tab.systemImage)
            Spacer()
            if let on = isFeatureOn(tab) {
                Circle()
                    .fill(on ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 6, height: 6)
                    .accessibilityLabel(on ? "On" : "Off")
                    .help(Text(String(format: on
                                      ? String(localized: "%@ is on")
                                      : String(localized: "%@ is off"),
                                      L(tab.rawValue))))
            }
        }
    }

    /// Features with their own master switch show it in the sidebar.
    private func isFeatureOn(_ tab: PrefsTab) -> Bool? {
        switch tab {
        case .appSwitcher:  return preferencesStore.appSwitcher.enabled
        case .edgeControls: return preferencesStore.edgeControls.enabled
        case .trackPoint:   return preferencesStore.trackPoint.enabled
        case .surfaceFeel:  return preferencesStore.surfaceFeel.enabled
        default:            return nil
        }
    }

    /// Engine status pinned under the sidebar — visible from every tab.
    private var sidebarStatus: some View {
        let ready = engineBridge.isEnabled && preferencesStore.accessibilityGranted
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack(spacing: 8) {
                Image(systemName: ready ? "hand.draw.fill" : (engineBridge.isEnabled ? "exclamationmark.triangle.fill" : "pause.circle.fill"))
                    .foregroundStyle(ready ? Color.accentColor : (engineBridge.isEnabled ? Color.orange : Color.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(engineBridge.isEnabled
                         ? (preferencesStore.accessibilityGranted ? "Glide is on" : "Needs permission")
                         : "Glide is paused")
                        .font(.callout.weight(.medium))
                    Text(String(format: String(localized: "%lld gestures active"),
                                preferencesStore.rules.filter(\.isActive).count))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer()
                Toggle("Enable Gestures", isOn: $engineBridge.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

/// SwiftUI keeps a closed `Window` scene's view tree alive for the rest of the
/// session — ~14 MB of live objects for Preferences, still observing the store,
/// in a menu bar app that runs all day. Renders the content only while open.
struct ReleasedWhenClosed<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var isOpen = false

    var body: some View {
        // ZStack, not Group: Group would attach the handlers to each branch,
        // and the outgoing branch's onDisappear would flip `isOpen` straight back.
        ZStack {
            if isOpen { content() } else { Color.clear }
        }
        .onAppear { isOpen = true }
        .onDisappear { isOpen = false }
    }
}
