# ClipCraft Design Language

The floating **Picker** and the Settings window follow a quiet, dense, keyboard-first macOS aesthetic: they should feel like a first-party accessory, never like a web app in a window.

## Surface & Material

- **Floating panels (`NSPanel`)**: Translucent system material (`NSVisualEffectView` with `.hudWindow` or `.popover` blending `.behindWindow`, or SwiftUI `.ultraThinMaterial`), `14pt` outer corner radius, crisp `0.5pt`–`1pt` hairline border using `Color.primary.opacity(0.14)`, and system panel shadow.
- **Adaptive light & dark mode**: Use semantic system colors (`Color.primary`, `Color.secondary`, `.quaternary`, `Color.accentColor`, `NSColor.windowBackgroundColor`, `NSColor.controlAccentColor`). Follow the user's macOS Appearance and Accent Color automatically; keep zero hardcoded hex backgrounds for chrome.
- **Subtle elevation**: Separate sections with `0.5pt`–`1pt` system dividers (`Divider()` / `Color.primary.opacity(0.09)`), never nested card-in-card boxes.

## Typography & Icons

- **Text**: System SF Pro (`Font.system(...)`) at compact desktop scale:
  - Primary row content: `13pt` regular (`lineLimit(2)` for multi-line previews)
  - Search input: `13.5pt` regular
  - Metadata / timestamps / pixel dimensions: `11pt` regular, `.secondary`
  - Inline code / multi-line editors: `.system(size: 12, design: .monospaced)`
- **Icons**: Exclusive use of native **SF Symbols** with consistent `.medium` weight and optical sizing (no custom bitmap icons for standard actions; monochrome template images for menu bar `NSStatusItem`).

## Layout, Spacing & Density

- **Grid**: `4pt` base step (`6pt` list inset, `8pt`–`10pt` row padding, `12pt` panel horizontal padding).
- **Compact floating panels**: Target `360`–`400pt` width and max `420`–`460pt` height so the panel stays agile near the cursor without dominating the desktop.
- **List rows**: `8pt` corner radius; `4`–`8pt` vertical breathing room; inline thumbnails at `44×30pt` (`5pt` radius, `0.5pt` border, `.scaledToFill().clipped()`).
- **Selection & hover**:
  - Keyboard-selected row uses `Color.accentColor.opacity(0.20)` fill with a `1pt` `Color.accentColor.opacity(0.45)` stroke.
  - Pointer hover uses `Color.primary.opacity(0.07)`.
  - Secondary row actions (edit, delete) stay hidden until row hover or selection to keep the list visually quiet.

## Keyboard Affordances & Micro-Chrome

- **Shortcut badges (`⌘1`–`⌘9`, `↵`, `Esc`)**: Small rounded keycaps (`4pt` radius, `10pt` medium font, `Color.primary.opacity(0.08)` background, `0.5pt` border, `.secondary` label).
- **Footer bar**: Single compact `28pt` strip at the bottom of floating panels listing only the active primary/secondary key hints and item count in `11pt` `.secondary`.
- **Settings windows**: Native macOS compact `Form` (`.formStyle(.grouped)` or clean aligned label/control rows, `380`–`440pt` wide), no tab bars or sidebar chrome when six or fewer controls exist.

## Motion & Feedback

- **Instant feel**: Opening and dismissing floating panels happen immediately (no bouncy spring entrances that delay typing); micro-state transitions (hover, inline editor reveal, toast banner) stay under `150ms` ease-out and respect `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`.
- **Non-blocking feedback**: Transient states (copy confirmation, missing Accessibility permission fallback) use a slim, auto-dismissing pill banner inside or near the panel rather than modal `NSAlert` dialogs.
