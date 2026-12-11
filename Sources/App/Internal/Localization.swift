import Foundation

// ─────────────────────────────────────────────
// MARK: - Localization
// ─────────────────────────────────────────────
//
// The app follows the macOS system language. English is the source language:
// every user-facing string is a key in Localization/en.lproj/Localizable.strings,
// and a string with no translation falls back to its English key — a missing
// or half-finished table degrades to English, never to a raw key or nothing.
//
// Three ways a string gets localized, by where it lives:
//
//   1. SwiftUI literals — Text("..."), Label, Button, Toggle, Section, Picker,
//      TextField, .help — resolve automatically from the bundled .strings
//      files. No code involvement; the literal IS the key.
//   2. Code-built strings — model display names, catalog categories, native
//      alerts — use the helpers below.
//   3. Interpolated sentences — rebuild as format templates:
//      String(format: String(localized: "%lld active gestures"), count).
//
// Language-neutral values (numbers, "%", version strings, symbol glyphs) are
// deliberately NOT localized — they render as-is under every language.
//
// Adding a language: copy en.lproj/Localizable.strings into <lang>.lproj/,
// translate the values, keep the keys byte-identical. build.sh bundles every
// *.lproj under Localization/. Workflow + contribution guide:
// docs/13-localization.md.

/// Localize a runtime string key against the app's strings table.
/// Falls back to the key itself (English source) when no translation exists.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}
