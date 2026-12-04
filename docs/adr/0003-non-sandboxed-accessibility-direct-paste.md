---
status: accepted
---

# Non-Sandboxed Distribution and Accessibility-Based Direct Paste

**Direct Paste** requires writing the selected **Clip** to the system pasteboard, returning focus to the previously active application, and synthesizing `⌘V` into its active input field. Because the Mac App Store App Sandbox prohibits posting synthetic keyboard events to other applications, `ClipCraft` targets non-sandboxed distribution (local use / direct `.app` or DMG) and uses macOS Accessibility permission to post `⌘V`.

## Considered Options

- **Mac App Store sandboxed app**: Rejected because it cannot synthesize `⌘V` into other apps, breaking the core click-to-paste requirement.
- **Copy-only without Accessibility**: Rejected as the primary mode because it forces an extra manual `⌘V` every time; kept as the graceful fallback when Accessibility permission has not yet been granted.

## Consequences

- `ClipCraft` cannot be distributed on the Mac App Store.
- On first **Direct Paste** without Accessibility permission, the app must fall back to **Copy Only**, notify the user lightly, and offer a one-click jump to System Settings → Privacy & Security → Accessibility.
- Because the **Picker** accepts keyboard input for search and inline editing, it must capture the previously frontmost application before appearing and re-activate it before posting `⌘V`.
