# 13 · Localization

Glide follows the **macOS system language**. There is no in-app language
selector: the app loads the table matching your Mac's language, exactly like
every other Mac app. English is the source language — any string without a
translation falls back to its English source text, so a missing or partial
table degrades gracefully instead of showing raw keys.

Currently shipped: **English (en)** and **Korean (ko)**.

## Where the strings live

```
Localization/
  en.lproj/Localizable.strings   ← English source table (documents every key)
  ko.lproj/Localizable.strings   ← Korean translation
```

A `.strings` file is a list of `"key" = "value";` pairs. The **key is the
English source string**, byte-for-byte. The key never gets translated; only
the value does.

## Three ways a string reaches the table

1. **SwiftUI literals** — `Text("…")`, `Label`, `Button`, `Toggle`, `Section`,
   `Picker`, `.help(…)` and friends resolve from the tables automatically.
   The literal in code *is* the key. No code change needed to localize them.
2. **Strings built in code** — model display names, picker categories, native
   alerts. These go through the helpers in `Sources/App/Internal/Localization.swift`:
   - `String(localized: "literal")` for compile-time literals
   - `L(runtimeString)` for values assembled at runtime
   - `String(format: String(localized: "%lld active gestures"), count)` for
     interpolated sentences — rebuild them as format templates, never as
     `"…\(value)…"`.
3. **Language-neutral values** — numbers, `%`, version strings, symbol glyphs
   (⌘ ⇧ …), product names (Glide, TrackPoint, Launchpad, Finder), and sample
   content inside previews are deliberately **not** translated. They render
   as-is under every language.

## Translating an existing language

1. Edit `Localization/<lang>.lproj/Localizable.strings`.
2. Change **values only**. Keys must stay byte-identical to the English file —
   a changed key silently stops matching and falls back to English.
3. Keep placeholders intact: `%@`, `%lld`, and `\n` escapes must appear in the
   translation exactly as in the key.
4. Match the register of the UI: short labels for controls, full sentences for
   help text, and Apple's platform terms where they exist
   (e.g. 손쉬운 사용 for Accessibility, 미션 컨트롤 for Mission Control).

## Adding a new language

1. Copy `Localization/en.lproj/Localizable.strings` to
   `Localization/<lang>.lproj/Localizable.strings` (lang code per Apple's
   listing, e.g. `fr`, `de`, `ja`).
2. Translate the values; keep the keys.
3. That's it — `build.sh` bundles **every** `*.lproj` under `Localization/`
   into the app. No Xcode project, no code change.

## Verifying a translation

The app ships a self-test that prints how representative strings from every
layer resolve under the process's current language:

```bash
./build.sh
./build/Glide.app/Contents/MacOS/Glide --test-localization -AppleLanguages '(ko)'
./build/Glide.app/Contents/MacOS/Glide --test-localization -AppleLanguages '(en)'
```

The Korean run should print Korean samples; the English run English ones; the
last line proves the English fallback for a key that is in no table. To see
the whole UI in another language, use the same `-AppleLanguages '(xx)'`
argument with the app itself, or change your Mac's language in System
Settings.

## Contributing a translation

Korean is a first-pass translation. Corrections are welcome: open an issue or
pull request touching only the `<lang>.lproj/Localizable.strings` file —
value-side changes can never break the app, because unmatched keys fall back
to English.
