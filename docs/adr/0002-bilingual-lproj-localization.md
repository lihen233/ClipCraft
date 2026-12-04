---
status: accepted
---

# Default Bilingual Localization (`en` + `zh-Hans`) via `.lproj` Resources

ClipCraft ships in both English (`en`, baseline and fallback) and Simplified Chinese (`zh-Hans`). Because the package builds with pure SwiftPM and no `Xcode.app` (see ADR-0001), translations live in standard `en.lproj/Localizable.strings` and `zh-Hans.lproj/Localizable.strings` resources loaded through a typed key wrapper. The app declares `CFBundleLocalizations` (`en`, `zh-Hans`) and exposes a Settings language control (`Follow System` / `简体中文` / `English`, defaulting to follow system, with any `zh*` system preference resolving to `zh-Hans` and all others falling back to `en`) that refreshes in-app UI immediately.

## Considered Options

- **Xcode String Catalogs (`.xcstrings`)**: Rejected because compilation relies on Xcode tooling unavailable in a pure Command Line Tools environment.
- **Pure Swift hardcoded bilingual dictionary**: Rejected as the sole mechanism because macOS AppKit system UI and per-app system language discovery still rely on standard `.lproj` bundles and `CFBundleLocalizations`.
- **System-language-only without an in-app switcher**: Rejected because bilingual development and mixed-locale macOS setups benefit from immediate in-app language switching without relaunching or altering OS settings.

## Consequences

- The typed localization lookup lives in the testable core target, so `swift test` can enforce 100% key parity, non-empty values, and matching format specifiers between `en` and `zh-Hans`.
- The `.app` bundling script copies SwiftPM's resource bundle and `en.lproj` / `zh-Hans.lproj` into `Contents/Resources/` and declares `CFBundleLocalizations` in `Info.plist`.
- Date, relative-time, and byte-size formatters bind explicitly to the active app `Locale` (`en` or `zh-Hans`) so in-app overrides never produce mixed-language UI.
- Native AppKit system menus (such as text-view context menus) remain governed by macOS locale resolution until relaunch and are not forcibly overridden.
