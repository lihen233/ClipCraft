import AppKit
import ClipCraftCore
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var openPickerMenuItem: NSMenuItem?
    private var accessibilityMenuItem: NSMenuItem?
    private var settingsMenuItem: NSMenuItem?
    private var clearHistoryMenuItem: NSMenuItem?
    private var quitMenuItem: NSMenuItem?
    private var pollTimer: Timer?
    private var inlineNoticeDismissWorkItem: DispatchWorkItem?
    private lazy var strings = ClipCraftStrings(preference: engine.settings.language)

    private let systemAdapter = LiveSystemAdapter()
    private lazy var engine = ClipCraftEngine(
        systemAdapter: systemAdapter,
        storageDirectory: ClipCraftEngine.defaultStorageDirectory()
    )
    private let hotkeyManager = GlobalHotkeyManager()
    private let noticePanelController = NoticePanelController()
    private lazy var settingsWindowController = SettingsWindowController(
        engine: engine,
        onRecordingShortcutChanged: { [weak self] isRecording in
            if isRecording {
                self?.hotkeyManager.suspend()
            } else {
                self?.hotkeyManager.resume()
            }
        }
    )
    private lazy var pickerViewModel = PickerViewModel(
        history: engine.history,
        strings: strings,
        filterProvider: { [weak self] query in
            self?.engine.filteredHistory(matching: query) ?? []
        },
        thumbnailURLProvider: { [weak self] clip in
            self?.engine.thumbnailURL(for: clip)
        },
        imageURLProvider: { [weak self] clip in
            self?.engine.imageURL(for: clip)
        }
    )
    private lazy var pickerController = PickerPanelController(
        viewModel: pickerViewModel,
        actions: PickerActions(
            onDirectPaste: { [weak self] clip in
                self?.handleDirectPaste(clip: clip)
            },
            onCopyOnly: { [weak self] clip in
                self?.handleCopyOnly(clip: clip)
            },
            onDelete: { [weak self] clip in
                self?.handleDeleteClip(clip: clip)
            },
            onSaveEdit: { [weak self] clipID, newText in
                self?.handleSaveEdit(clipID: clipID, newText: newText)
            },
            onSaveEditAndDirectPaste: { [weak self] clipID, newText in
                self?.handleSaveEditAndDirectPaste(clipID: clipID, newText: newText)
            },
            onExport: { [weak self] clip in
                self?.handleExport(clip: clip)
            },
            onSendAsFile: { [weak self] clip in
                self?.handleSendAsFile(clip: clip)
            },
            onOpenAccessibilitySettings: { [weak self] in
                self?.clearInlineNotice()
                self?.engine.openAccessibilitySettings()
            },
            onDismissNotice: { [weak self] in
                self?.clearInlineNotice()
            }
        )
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        engine.onHistoryChanged = { [weak self] updatedHistory in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pickerViewModel.updateHistory(updatedHistory)
                self.clearHistoryMenuItem?.isEnabled = !updatedHistory.isEmpty
            }
        }

        engine.onSettingsChanged = { [weak self] updatedSettings in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let updatedStrings = ClipCraftStrings(preference: updatedSettings.language)
                self.strings = updatedStrings
                self.pickerViewModel.strings = updatedStrings
                self.noticePanelController.updateStrings(updatedStrings)
                self.hotkeyManager.rebind(shortcut: updatedSettings.hotkey)
                self.syncOpenPickerMenuShortcut(updatedSettings.hotkey)
                self.refreshStatusMenuState()
                self.settingsWindowController.syncSettings(updatedSettings)
            }
        }

        setupStatusItem()
        registerGlobalHotkey()
        startPasteboardPolling()
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        inlineNoticeDismissWorkItem?.cancel()
        noticePanelController.dismiss()
        settingsWindowController.dismiss()
        hotkeyManager.unregister()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: "ClipCraft"
            )
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        let openItem = NSMenuItem(
            title: "",
            action: #selector(openPickerAction),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let accessibilityItem = NSMenuItem(
            title: "",
            action: #selector(openAccessibilitySettingsAction),
            keyEquivalent: ""
        )
        accessibilityItem.target = self
        if let symbol = NSImage(
            systemSymbolName: "exclamationmark.triangle",
            accessibilityDescription: strings.string(.menuAccessibilityNeededDescription)
        ) {
            symbol.isTemplate = true
            accessibilityItem.image = symbol
        }
        menu.addItem(accessibilityItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "",
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let clearHistoryItem = NSMenuItem(
            title: "",
            action: #selector(clearHistoryAction),
            keyEquivalent: ""
        )
        clearHistoryItem.target = self
        clearHistoryItem.isEnabled = !engine.history.isEmpty
        menu.addItem(clearHistoryItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu

        self.statusItem = item
        self.statusMenu = menu
        self.openPickerMenuItem = openItem
        self.accessibilityMenuItem = accessibilityItem
        self.settingsMenuItem = settingsItem
        self.clearHistoryMenuItem = clearHistoryItem
        self.quitMenuItem = quitItem
        refreshStatusMenuState()
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === statusMenu {
            engine.preparePickerPresentation()
            refreshStatusMenuState()
        }
    }

    private func refreshStatusMenuState() {
        let isTrusted = engine.isAccessibilityTrusted
        openPickerMenuItem?.title = strings.string(.menuOpenPicker)
        accessibilityMenuItem?.title = strings.string(.menuAccessibilityNeeded)
        accessibilityMenuItem?.image?.accessibilityDescription = strings.string(.menuAccessibilityNeededDescription)
        settingsMenuItem?.title = strings.string(.menuSettings)
        clearHistoryMenuItem?.title = strings.string(.menuClearHistory)
        quitMenuItem?.title = strings.string(.menuQuit)

        syncOpenPickerMenuShortcut(engine.settings.hotkey)
        accessibilityMenuItem?.isHidden = isTrusted
        clearHistoryMenuItem?.isEnabled = !engine.history.isEmpty
        statusItem?.button?.toolTip = isTrusted
            ? "ClipCraft"
            : strings.string(.statusTooltipAccessibilityNeeded)
    }

    private func syncOpenPickerMenuShortcut(_ shortcut: HotkeyShortcut) {
        guard let openPickerMenuItem else { return }
        openPickerMenuItem.keyEquivalent = shortcut.menuKeyEquivalent
        openPickerMenuItem.keyEquivalentModifierMask = shortcut.menuKeyEquivalent.isEmpty
            ? []
            : shortcut.eventModifierFlags
    }

    private func registerGlobalHotkey() {
        hotkeyManager.register(shortcut: engine.settings.hotkey) { [weak self] in
            self?.togglePicker()
        }
    }

    private func togglePicker() {
        if pickerController.isVisible {
            pickerController.dismiss()
        } else {
            presentPicker()
        }
    }

    private func presentPicker() {
        engine.preparePickerPresentation()
        engine.pollPasteboard()
        noticePanelController.dismiss()
        clearInlineNotice()
        pickerViewModel.cancelEditing()
        pickerViewModel.resetSearch()
        pickerController.showNearMouse()
    }

    private func makePasteFocusHandoff(
        closeAfterPaste: Bool,
        beforeYield: (() -> Void)? = nil,
        onRestored: (@MainActor () -> Void)? = nil
    ) -> (yield: () -> Void, restore: @Sendable () -> Void) {
        let yield: () -> Void = { [weak self] in
            guard let self else { return }
            beforeYield?()
            if closeAfterPaste {
                self.pickerController.dismiss()
            } else {
                self.pickerController.yieldForPasteRestore()
            }
        }
        let restore: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pickerController.restoreAfterPaste()
                onRestored?()
            }
        }
        return (yield, restore)
    }

    private func handleSaveEdit(clipID: UUID, newText: String) {
        switch engine.editClip(clipID: clipID, newText: newText) {
        case .success(let outcome):
            pickerViewModel.cancelEditing()
            pickerViewModel.selectedIndex = 0
            pickerController.focusSearchField()
            if outcome.mergedDuplicateClipID != nil {
                showInlineNotice(
                    PickerNotice(
                        messageKey: .noticeMergedDuplicate,
                        actionTitleKey: nil,
                        isAccessibilityFallback: false
                    ),
                    duration: 2.0
                )
            }
        case .failure(.emptyText):
            break
        case .failure(.clipNotFound), .failure(.nonPlainTextClip):
            pickerViewModel.cancelEditing()
            pickerController.focusSearchField()
        }
    }

    private func handleSaveEditAndDirectPaste(clipID: UUID, newText: String) {
        let anchorFrame = pickerController.currentAnchorFrame
        let handoff = makePasteFocusHandoff(
            closeAfterPaste: engine.settings.closePickerAfterPaste,
            beforeYield: { [weak self] in
                self?.pickerViewModel.cancelEditing()
            }
        )

        let result = engine.editClipAndDirectPaste(
            clipID: clipID,
            newText: newText,
            yieldPickerFocus: handoff.yield,
            restorePickerFocus: handoff.restore
        )

        switch result {
        case .success(let outcome):
            pickerViewModel.cancelEditing()
            handleDirectPasteOutcome(outcome, anchorFrame: anchorFrame)
            if pickerController.isVisible {
                pickerController.focusSearchField()
            }
        case .failure(.emptyText):
            break
        case .failure(.clipNotFound), .failure(.nonPlainTextClip):
            pickerViewModel.cancelEditing()
            pickerController.focusSearchField()
        }
    }

    private func handleDirectPaste(clip: Clip) {
        let anchorFrame = pickerController.currentAnchorFrame
        let handoff = makePasteFocusHandoff(
            closeAfterPaste: engine.settings.closePickerAfterPaste
        )

        let outcome = engine.directPaste(
            clipID: clip.id,
            yieldPickerFocus: handoff.yield,
            restorePickerFocus: handoff.restore
        )

        guard let outcome else { return }
        handleDirectPasteOutcome(outcome, anchorFrame: anchorFrame)
    }

    private func handleDirectPasteOutcome(_ outcome: PasteActionOutcome, anchorFrame: NSRect?) {
        switch outcome {
        case .directPasted(_, let shouldDismissPicker):
            if !shouldDismissPicker {
                pickerViewModel.selectedIndex = 0
            }

        case .fellBackToCopyOnlyMissingAccessibility(_, let shouldDismissPicker):
            let notice = PickerNotice(
                messageKey: .noticeCopiedMissingAccessibility,
                actionTitleKey: .noticeOpenSettingsAction,
                isAccessibilityFallback: true
            )
            if shouldDismissPicker {
                pickerController.dismiss()
                noticePanelController.show(
                    notice: notice,
                    strings: strings,
                    anchorFrame: anchorFrame,
                    duration: 6.0,
                    onAction: { [weak self] in
                        self?.engine.openAccessibilitySettings()
                    }
                )
            } else {
                pickerViewModel.selectedIndex = 0
                showInlineNotice(notice, duration: 6.0)
            }

        case .copiedOnly(_, let shouldDismissPicker):
            handleCopyOnlyPresentation(shouldDismissPicker: shouldDismissPicker)
        }
    }

    private func handleCopyOnly(clip: Clip) {
        guard let outcome = engine.copyOnly(clipID: clip.id) else { return }
        if case .copiedOnly(_, let shouldDismissPicker) = outcome {
            handleCopyOnlyPresentation(shouldDismissPicker: shouldDismissPicker)
        }
    }

    private func handleDeleteClip(clip: Clip) {
        pickerViewModel.didDeleteClip(id: clip.id)
        ThumbnailImageCache.shared.removeImages(at: [
            engine.thumbnailURL(for: clip),
            engine.imageURL(for: clip)
        ])
        engine.deleteClip(id: clip.id)
        pickerController.focusSearchField()
    }

    private func handleExport(clip: Clip) {
        switch engine.saveClipAsTXT(clipID: clip.id) {
        case .success(let fileURL):
            showInlineNotice(
                PickerNotice(message: .savedFile(fileName: fileURL.lastPathComponent)),
                duration: 2.5
            )
        case .failure(let error):
            showInlineNotice(
                PickerNotice(message: .exportFailure(error), isError: true),
                duration: 4.0
            )
        }
        pickerController.focusSearchField()
    }

    private func handleSendAsFile(clip: Clip) {
        let closeAfterPaste = engine.settings.closePickerAfterPaste
        let handoff = makePasteFocusHandoff(
            closeAfterPaste: closeAfterPaste,
            onRestored: { [weak self] in
                self?.showInlineNotice(
                    PickerNotice(messageKey: .noticeSentAsFile),
                    duration: 2.5
                )
            }
        )

        switch engine.sendClipAsFile(
            clipID: clip.id,
            yieldPickerFocus: handoff.yield,
            restorePickerFocus: closeAfterPaste ? nil : handoff.restore
        ) {
        case .success(let outcome):
            if outcome.didFallBackToCopyOnly {
                pickerController.focusSearchField()
                showInlineNotice(
                    PickerNotice(
                        messageKey: .noticeFileReadyMissingAccessibility,
                        actionTitleKey: .noticeOpenSettingsAction,
                        isAccessibilityFallback: true
                    ),
                    duration: 6.0
                )
            }
        case .failure(let error):
            pickerController.focusSearchField()
            showInlineNotice(
                PickerNotice(message: .exportFailure(error), isError: true),
                duration: 4.0
            )
        }
    }

    private func handleCopyOnlyPresentation(shouldDismissPicker: Bool) {
        if shouldDismissPicker {
            pickerController.dismiss()
        } else {
            pickerViewModel.selectedIndex = 0
            showInlineNotice(
                PickerNotice(
                    messageKey: .noticeCopied,
                    actionTitleKey: nil,
                    isAccessibilityFallback: false
                ),
                duration: 2.0
            )
        }
    }

    private func showInlineNotice(_ notice: PickerNotice, duration: TimeInterval) {
        inlineNoticeDismissWorkItem?.cancel()
        pickerViewModel.notice = notice

        let noticeID = notice.id
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.pickerViewModel.notice?.id == noticeID else { return }
            self.pickerViewModel.notice = nil
        }
        inlineNoticeDismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
    }

    private func clearInlineNotice() {
        inlineNoticeDismissWorkItem?.cancel()
        inlineNoticeDismissWorkItem = nil
        pickerViewModel.notice = nil
    }

    private func startPasteboardPolling() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.engine.pollPasteboard()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.pollTimer = timer
    }

    @objc private func openPickerAction() {
        presentPicker()
    }

    @objc private func clearHistoryAction() {
        pickerViewModel.cancelEditing()
        engine.clearHistory()
        ThumbnailImageCache.shared.removeAll()
        pickerViewModel.resetSearch()
    }

    @objc private func openSettingsAction() {
        pickerController.dismiss()
        noticePanelController.dismiss()
        settingsWindowController.show()
    }

    @objc private func openAccessibilitySettingsAction() {
        engine.openAccessibilitySettings()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
