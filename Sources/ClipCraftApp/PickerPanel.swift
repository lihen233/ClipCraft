import AppKit
import ClipCraftCore
import SwiftUI

enum PickerPositioner {
    static func frame(
        panelSize: NSSize,
        mouseLocation: NSPoint,
        visibleScreenFrame: NSRect,
        margin: CGFloat = PanelLayoutSupport.defaultScreenMargin
    ) -> NSRect {
        let desiredOrigin = NSPoint(
            x: mouseLocation.x - 24,
            y: mouseLocation.y - 12 - panelSize.height
        )
        return PanelLayoutSupport.clampedFrame(
            desiredOrigin: desiredOrigin,
            size: panelSize,
            within: visibleScreenFrame,
            margin: margin
        )
    }
}

final class PickerPanel: NSPanel {
    var onCancelRequested: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        PanelLayoutSupport.configureFloatingPanel(self)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancelRequested?()
    }
}

@MainActor
final class PickerPanelController: NSObject, NSWindowDelegate {
    private static let panelWidth: CGFloat = 388
    private static let panelHeight: CGFloat = 432

    private let panel: PickerPanel
    private let viewModel: PickerViewModel
    private let hostingView: NSHostingView<PickerView>
    private let actions: PickerActions

    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private var isYieldingForPaste: Bool = false
    private var lastPresentedFrame: NSRect?

    var isVisible: Bool {
        panel.isVisible
    }

    var currentAnchorFrame: NSRect? {
        panel.isVisible ? panel.frame : lastPresentedFrame
    }

    init(
        viewModel: PickerViewModel,
        actions: PickerActions
    ) {
        let initialRect = NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.panelHeight)
        self.panel = PickerPanel(contentRect: initialRect)
        self.viewModel = viewModel
        self.actions = actions

        var dismissAction: (() -> Void)?
        var focusSearchAction: (() -> Void)?
        let pickerView = PickerView(
            viewModel: viewModel,
            actions: actions,
            onFocusSearch: { focusSearchAction?() },
            onDismiss: { dismissAction?() }
        )
        self.hostingView = NSHostingView(rootView: pickerView)
        super.init()

        dismissAction = { [weak self] in
            self?.dismiss()
        }
        focusSearchAction = { [weak self] in
            self?.focusSearchField()
        }

        panel.contentView = PanelLayoutSupport.makeFloatingHUDContainer(
            frame: initialRect,
            contentView: hostingView
        )
        panel.delegate = self
        panel.onCancelRequested = { [weak self] in
            guard let self else { return }
            if self.viewModel.isEditing {
                self.viewModel.cancelEditing()
                self.focusSearchField()
            } else {
                self.dismiss()
            }
        }
    }

    func showNearMouse() {
        isYieldingForPaste = false
        let mouseLocation = NSEvent.mouseLocation
        let visibleFrame = PanelLayoutSupport.visibleFrame(containing: mouseLocation)
        let targetFrame = PickerPositioner.frame(
            panelSize: NSSize(width: Self.panelWidth, height: Self.panelHeight),
            mouseLocation: mouseLocation,
            visibleScreenFrame: visibleFrame
        )

        lastPresentedFrame = targetFrame
        panel.setFrame(targetFrame, display: true)
        installDismissMonitors()
        panel.makeKeyAndOrderFront(nil)
        focusSearchField()
    }

    func focusSearchField() {
        guard panel.isVisible else { return }
        hostingView.layoutSubtreeIfNeeded()
        if let searchField = viewModel.searchTextField {
            focusSearchTextField(searchField)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.panel.isVisible, let searchField = self.viewModel.searchTextField else {
                    return
                }
                self.focusSearchTextField(searchField)
            }
        }
    }

    func yieldForPasteRestore() {
        isYieldingForPaste = true
        if panel.isVisible {
            lastPresentedFrame = panel.frame
        }
        removeDismissMonitors()
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func restoreAfterPaste() {
        guard isYieldingForPaste else { return }
        isYieldingForPaste = false
        if let frame = lastPresentedFrame {
            panel.setFrame(frame, display: true)
        }
        installDismissMonitors()
        panel.makeKeyAndOrderFront(nil)
        focusSearchField()
    }

    func dismiss() {
        isYieldingForPaste = false
        viewModel.cancelEditing()
        removeDismissMonitors()
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !isYieldingForPaste else { return }
        dismiss()
    }

    private func focusSearchTextField(_ searchField: NSTextField) {
        panel.makeFirstResponder(searchField)
        if let editor = searchField.currentEditor() {
            let endOffset = (searchField.stringValue as NSString).length
            editor.selectedRange = NSRange(location: endOffset, length: 0)
        }
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyDown(event)
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.panel.isVisible else { return }
                if !self.panel.frame.contains(NSEvent.mouseLocation) {
                    self.dismiss()
                }
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard panel.isVisible, panel.isKeyWindow else {
            return event
        }

        // Preserve active IME composition (e.g., Chinese Pinyin input for "图片")
        if let fieldEditor = panel.firstResponder as? NSTextView, fieldEditor.hasMarkedText() {
            return event
        }

        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isReturnKey = event.keyCode == KeyCode.returnKey || event.keyCode == KeyCode.keypadEnter

        if viewModel.isEditing {
            // Escape cancels inline edit without closing Picker
            if event.keyCode == KeyCode.escape {
                viewModel.cancelEditing()
                focusSearchField()
                return nil
            }

            // ⇧⌘Enter saves and immediately performs Direct Paste
            if isReturnKey && modifiers == [.command, .shift] {
                if let editingID = viewModel.editingClipID, viewModel.canSaveEdit {
                    actions.onSaveEditAndDirectPaste(editingID, viewModel.editDraft)
                }
                return nil
            }

            // ⌘Enter saves in place and exits inline edit
            if isReturnKey && modifiers == [.command] {
                if let editingID = viewModel.editingClipID, viewModel.canSaveEdit {
                    actions.onSaveEdit(editingID, viewModel.editDraft)
                }
                return nil
            }

            return event
        }

        // Escape dismisses Picker
        if event.keyCode == KeyCode.escape {
            dismiss()
            return nil
        }

        // Up / Down arrow navigation and Return to Direct Paste
        if modifiers.isEmpty {
            if event.keyCode == KeyCode.upArrow {
                viewModel.moveSelection(delta: -1)
                return nil
            }
            if event.keyCode == KeyCode.downArrow {
                viewModel.moveSelection(delta: 1)
                return nil
            }
            if isReturnKey {
                if let clip = viewModel.selectedClip {
                    actions.onDirectPaste(clip)
                }
                return nil
            }
        }

        // Command shortcuts: ⌘1–⌘9 (Direct Paste), ⌘C (Copy Only), ⌘E (Inline Edit), ⌘⌫ (Delete), ⌘A (Select All)
        if modifiers == [.command] {
            if let quickIndex = Self.quickSelectIndex(from: event) {
                if let clip = viewModel.clip(atVisibleIndex: quickIndex) {
                    viewModel.selectedIndex = quickIndex
                    actions.onDirectPaste(clip)
                }
                return nil
            }

            if event.charactersIgnoringModifiers?.lowercased() == "c" || event.keyCode == KeyCode.ansiC {
                if let clip = viewModel.selectedClip {
                    actions.onCopyOnly(clip)
                }
                return nil
            }

            if event.charactersIgnoringModifiers?.lowercased() == "e" || event.keyCode == KeyCode.ansiE {
                if let clip = viewModel.selectedClip, clip.isEditable {
                    viewModel.beginEditing(clip: clip)
                }
                return nil
            }

            if event.keyCode == KeyCode.delete || event.keyCode == KeyCode.forwardDelete {
                if let clip = viewModel.selectedClip {
                    actions.onDelete(clip)
                }
                return nil
            }

            if event.charactersIgnoringModifiers?.lowercased() == "a" || event.keyCode == KeyCode.ansiA {
                if let editor = viewModel.searchTextField?.currentEditor() {
                    editor.selectAll(nil)
                    return nil
                }
            }
        }

        // Bare ⌫ and regular typing pass through to the focused search input
        return event
    }

    private static func quickSelectIndex(from event: NSEvent) -> Int? {
        if let chars = event.charactersIgnoringModifiers, chars.count == 1,
           let digit = Int(chars), (1...9).contains(digit) {
            return digit - 1
        }
        // Fallback for non-ASCII keyboard layouts using ANSI keyCodes for 1–9
        switch event.keyCode {
        case KeyCode.ansi1: return 0
        case KeyCode.ansi2: return 1
        case KeyCode.ansi3: return 2
        case KeyCode.ansi4: return 3
        case KeyCode.ansi5: return 4
        case KeyCode.ansi6: return 5
        case KeyCode.ansi7: return 6
        case KeyCode.ansi8: return 7
        case KeyCode.ansi9: return 8
        default: return nil
        }
    }

    private func removeDismissMonitors() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }
}
