import SwiftUI
import AppKit

// ─────────────────────────────────────────────
// MARK: - PreferencesKit
//
// The one vocabulary every Preferences page is built from. A page is:
//
//   PageHeader      — what the feature is, and its master switch
//   Sections        — native grouped Form rows (FriendlySlider, SliderRow, …)
//   FineTuneSection — everything technical, folded away
//   ResetSection    — back to defaults
//
// Words stay short. Anything longer than a line lives behind an ⓘ popover,
// so the page reads as controls, not paragraphs.
// ─────────────────────────────────────────────

// MARK: - Page

/// A Preferences page: header card, then the feature's sections when it's on.
struct PreferencesPage<Content: View>: View {
    let symbol: String
    let title: String
    let summary: String
    var isOn: Binding<Bool>? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form {
            Section {
                PageHeader(symbol: symbol, title: title, summary: summary, isOn: isOn)
            }
            if isOn?.wrappedValue ?? true {
                content()
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
    }
}

struct PageHeader: View {
    let symbol: String
    let title: String
    let summary: String
    var isOn: Binding<Bool>? = nil

    private var active: Bool { isOn?.wrappedValue ?? true }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                .frame(width: 44, height: 44)
                .background((active ? Color.accentColor : Color.secondary).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.title3.weight(.semibold))
                Text(L(summary))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            if let isOn {
                Toggle(String(format: String(localized: "Enable %@"), title), isOn: isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Secondary explanatory text inside a section.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(L(text))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// ⓘ that opens the longer explanation on click (and as a tooltip).
struct InfoButton: View {
    let text: String
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(Text(L(text)))
        .accessibilityLabel("More info")
        .accessibilityHint(Text(L(text)))
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            Text(L(text))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(14)
        }
    }
}

/// A row title, an optional one-line caption, and an optional ⓘ for the rest.
struct RowLabel: View {
    let title: String
    var caption: String? = nil
    var info: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(L(title))
                if let info { InfoButton(text: info) }
            }
            if let caption {
                Text(L(caption))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// Everything technical, folded away by default.
struct FineTuneSection<Content: View>: View {
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    @ViewBuilder
    var body: some View {
        Section {
            Toggle("Show advanced settings", isOn: $isExpanded.animation(.easeOut(duration: 0.2)))
        }
        if isExpanded {
            Section("Advanced") { content() }
        }
    }
}

struct ResetSection: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Section {
            HStack {
                Spacer()
                Button(L(title)) { withAnimation(.easeOut(duration: 0.2)) { action() } }
            }
        }
    }
}

// MARK: - Rows

/// Plain-language 0–1 slider: a title, one sentence of context, and words
/// instead of numbers at the ends.
struct FriendlySlider: View {
    let title: String
    var info: String? = nil
    var leftLabel: String = ""
    var rightLabel: String = ""
    /// Plain-units readout beside the title ("0.5 s", "30%"); nil for feel-only sliders.
    var valueText: String? = nil
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                RowLabel(title: title, info: info)
                Spacer()
                if let valueText {
                    Text(valueText)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            // ponytail: labelsHidden, or a grouped Form gives the slider a label column
            Slider(value: $value, in: 0...1) { Text(L(title)) }
                .labelsHidden()
                .padding(.top, 2)
                .accessibilityValue(valueText ?? "")
            if !leftLabel.isEmpty || !rightLabel.isEmpty {
                HStack {
                    Text(L(leftLabel))
                    Spacer()
                    Text(L(rightLabel))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Exact-value slider with its number shown.
struct SliderRow<T: BinaryFloatingPoint>: View {
    let label: String
    @Binding var value: T
    let range: ClosedRange<T>
    let format: String
    var info: String? = nil

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { Double(value) }, set: { value = T($0) }),
                       in: Double(range.lowerBound)...Double(range.upperBound)) { Text(L(label)) }
                    .labelsHidden()
                    .frame(minWidth: 140, maxWidth: 240)
                Text(String(format: format, Double(value)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 56, alignment: .trailing)
            }
        } label: {
            RowLabel(title: label, info: info)
        }
    }
}

struct StepperRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var info: String? = nil

    var body: some View {
        LabeledContent {
            Stepper(value: $value, in: range) {
                Text("\(value)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } label: {
            RowLabel(title: label, info: info)
        }
    }
}

/// Status line: icon + text in a semantic color, never color alone.
struct StatusLabel: View {
    enum Kind { case ok, warning, info }
    let text: String
    let kind: Kind

    var body: some View {
        Label {
            // L() localizes both the literal call sites (English source text)
            // and passes already-translated runtime strings through unchanged.
            Text(L(text)).foregroundStyle(kind == .info ? .secondary : .primary)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .font(.callout)
    }

    private var icon: String {
        switch kind {
        case .ok:      return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info:    return "info.circle"
        }
    }

    private var color: Color {
        switch kind {
        case .ok:      return .green
        case .warning: return .orange
        case .info:    return .secondary
        }
    }
}

/// Empty state that says what to do next.
struct EmptyHint: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(L(title))
                .font(.headline)
            Text(L(message))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Trackpad drawing

/// The one trackpad look every diagram shares.
struct PadSurface: View {
    var cornerRadius: CGFloat = 14

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
    }
}

// ─────────────────────────────────────────────
// MARK: - HapticRow
// ─────────────────────────────────────────────

/// One haptic setting: a pattern menu plus an intensity slider. Changing
/// either plays the haptic so the user feels the result.
struct HapticRow: View {
    let title: String
    var info: String? = nil
    /// Non-nil adds a first menu entry meaning "no choice here" (pattern = nil).
    var automaticLabel: String? = nil
    @Binding var pattern: HapticPattern?
    @Binding var level: Double
    /// What actually plays for the current choice (resolves Automatic).
    var resolved: () -> HapticPattern

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(selection: Binding(get: { pattern }, set: { pattern = $0; preview() })) {
                if let automaticLabel {
                    Text(L(automaticLabel)).tag(HapticPattern?.none)
                    Divider()
                }
                ForEach(HapticPattern.allCases, id: \.self) {
                    Text($0.displayName).tag(HapticPattern?.some($0))
                }
            } label: {
                RowLabel(title: title, info: info)
            }
            HStack(spacing: 8) {
                Image(systemName: "waveform.path").foregroundStyle(.secondary).imageScale(.small)
                Slider(value: $level, in: 0...1) { editing in if !editing { preview() } }
                    .accessibilityLabel(Text(String(format: String(localized: "%@ intensity"), title)))
                Text("\(Int((level * 100).rounded()))%")
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
            .disabled(resolved() == .none)
        }
    }

    private func preview() { HapticEngine.shared.play(resolved(), level: level) }
}
