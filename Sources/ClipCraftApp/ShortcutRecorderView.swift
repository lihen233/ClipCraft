import AppKit
import ClipCraftCore
import Observation
import SwiftUI

@MainActor
@Observable
final class ShortcutRecorderState {
    var isRecording: Bool = false
    var heldModifierPreview: String = ""
    var showValidationHint: Bool = false

    private var eventMonitor: Any?
    private var onChange: ((HotkeyShortcut) -> Void)?
    private var onRecordingStateChanged: ((Bool) -> Void)?

    func configure(
        onChange: @escaping (HotkeyShortcut) -> Void,
        onRecordingStateChanged: @escaping (Bool) -> Void
    ) {
        self.onChange = onChange
        self.onRecordingStateChanged = onRecordingStateChanged
    }

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        stopRecording()
        isRecording = true
        heldModifierPreview = ""
        showValidationHint = false
        onRecordingStateChanged?(true)

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handleEvent(event)
        }
    }

    func stopRecording() {
        let wasRecording = isRecording
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        isRecording = false
        heldModifierPreview = ""
        showValidationHint = false
        if wasRecording {
            onRecordingStateChanged?(false)
        }
    }

    private func handleEvent(_ event: NSEvent) -> NSEvent? {
        guard isRecording else { return event }

        if event.type == .flagsChanged {
            heldModifierPreview = formatModifierPreview(event.modifierFlags)
            if !heldModifierPreview.isEmpty {
                showValidationHint = false
            }
            return event
        }

        // Escape without modifiers cancels recording
        let significantModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == KeyCode.escape && significantModifiers.isEmpty {
            stopRecording()
            return nil
        }

        let carbonModifiers = HotkeyShortcut.carbonModifiers(from: significantModifiers)
        let candidate = HotkeyShortcut(keyCode: UInt32(event.keyCode), modifiers: carbonModifiers)

        guard candidate.isValid else {
            NSSound.beep()
            showValidationHint = true
            return nil
        }

        onChange?(candidate)
        stopRecording()
        return nil
    }

    private func formatModifierPreview(_ flags: NSEvent.ModifierFlags) -> String {
        var preview = ""
        if flags.contains(.control) { preview.append("⌃") }
        if flags.contains(.option) { preview.append("⌥") }
        if flags.contains(.command) { preview.append("⌘") }
        if flags.contains(.shift) { preview.append("⇧") }
        return preview
    }
}

struct ShortcutRecorderView: View {
    let shortcut: HotkeyShortcut
    let strings: ClipCraftStrings
    @Bindable var recorderState: ShortcutRecorderState

    var body: some View {
        Button(action: { recorderState.toggleRecording() }) {
            HStack(spacing: 5) {
                Text(buttonLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(recorderState.isRecording ? Color.accentColor : Color.primary)
                    .monospacedDigit()

                if recorderState.isRecording {
                    KeycapBadge(label: "Esc")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minWidth: 100)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(recorderState.isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        recorderState.isRecording ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.16),
                        lineWidth: recorderState.isRecording ? 1.25 : 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .help(
            recorderState.isRecording
                ? strings.string(.shortcutRecordingHelp)
                : strings.string(.shortcutIdleHelp)
        )
        .onDisappear {
            recorderState.stopRecording()
        }
    }

    private var buttonLabel: String {
        if recorderState.isRecording {
            if recorderState.showValidationHint {
                return strings.string(.shortcutValidationHint)
            }
            return recorderState.heldModifierPreview.isEmpty
                ? strings.string(.shortcutTypePrompt)
                : "\(recorderState.heldModifierPreview)…"
        }
        return shortcut.displayString
    }
}
