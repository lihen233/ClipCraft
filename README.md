# ClipCraft

A minimalist, native macOS clipboard history utility. ClipCraft keeps recent text and image copies in a local history and pastes any chosen item straight into the focused app with one keystroke — no cloud, no account, no Electron.

## Features

- Menu-bar resident with no Dock icon (`LSUIElement`).
- Captures every plain-text copy as a **Clip**; rich text is stored as clean plain text.
- Captures images and screenshots; Finder file copies and oversized images are skipped.
- Floating **Picker** near the cursor, opened with a global shortcut (default `⌘⇧V`) or the menu-bar icon.
- Instant search, keyboard-first selection, and inline editing for text clips.
- **Direct Paste**: writes the clip to the pasteboard, returns focus to the previous app, and synthesizes `⌘V`. Falls back to **Copy Only** until Accessibility permission is granted.
- **Export** a text clip as a UTF-8 `.txt` file, or **Send as File** by pasting the file URL.
- Skips **Concealed Copy** items flagged by password managers and transient pasteboard items, so secrets are never written to history.
- Bilingual UI (English / 简体中文) with an in-app language switch.
- Configurable history limit, launch-at-login, and a single-user local store.

## Requirements

- macOS 14.0 or later (Apple silicon).
- Swift 6 toolchain from the Command Line Tools. Xcode is not required.

## Build and test

```sh
./scripts/check.sh            # lint .strings, scan for hardcoded UI copy, run swift test
./scripts/check.sh --bundle   # also assemble ClipCraft.app and verify icon, version, signature
swift test                    # tests only
```

## Package a release

```sh
./scripts/package-release.sh  # writes dist/ClipCraft.app, .zip, and .dmg
```

Signing defaults to ad-hoc. Set `CODESIGN_IDENTITY` to sign with a local certificate so the Accessibility (TCC) trust survives rebuilds.

## Install

Download `ClipCraft-<version>.dmg` from [GitHub Releases](../../releases), open it, and drag `ClipCraft.app` into `/Applications` (or build from source with `./scripts/check.sh --bundle`).

> **First launch (unnotarized build):** Releases are ad-hoc signed without an Apple Developer ID certificate, so macOS Gatekeeper will block the first launch. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
> ```sh
> xattr -cr /Applications/ClipCraft.app
> ```

On first run, grant Accessibility permission when prompted (**System Settings → Privacy & Security → Accessibility**); without it, **Direct Paste** falls back to **Copy Only**. When upgrading over an older ad-hoc build, you may need to re-grant Accessibility permission.

## Privacy

Everything stays on your Mac. History, settings, and image files live in `~/Library/Application Support/ClipCraft`. The app makes no network requests, has no telemetry, and never syncs. Pasteboard items marked concealed or transient by password managers are ignored, and file copies from Finder are skipped.

## Documentation

- [`docs/GLOSSARY.md`](docs/GLOSSARY.md) — domain vocabulary used by the code and UI.
- [`docs/DESIGN.md`](docs/DESIGN.md) — visual and interaction language for the Picker and Settings.
- [`docs/adr/`](docs/adr/) — architecture decision records.

## License

ClipCraft is free software licensed under the **GNU General Public License v3.0 or later** (GPL-3.0-or-later). See [LICENSE](LICENSE) for the full text.

Copyright (C) 2026 lihen233.
