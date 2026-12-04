---
status: accepted
---

# Pure SwiftPM Package Layout (No Xcode)

ClipCraft targets macOS 14.0+, builds with `swift build` / `swift test` from the Command Line Tools, and installs no Xcode. The package is plain SwiftPM (AppKit + SwiftUI) and ships as a standalone `.app` bundle assembled by `scripts/bundle-app.sh`.

## Considered Options

- **Xcode project (`.xcodeproj`)**: Rejected because `Xcode.app` is not assumed and pure CLI builds/tests are simpler to automate.
- **Electron / Tauri**: Rejected because a web runtime contradicts the lightweight footprint goal.

## Consequences

- Avoid Xcode-only features (such as `.xcassets` compilation requiring `actool` or Storyboards) and generate the `.app` bundle (`Info.plist`, binary, icon) with a lightweight script.
- Tests run through SwiftPM (`swift test`) and are part of the normal check loop.
