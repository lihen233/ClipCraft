import AppKit
import ClipCraftCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let windowWidth: CGFloat = 420

    private let engine: ClipCraftEngine
    private let viewModel: SettingsViewModel
    private let onRecordingShortcutChanged: (Bool) -> Void

    private var window: NSWindow?
    private var hostingView: NSHostingView<SettingsView>?
    private var liveStatusTimer: Timer?

    init(
        engine: ClipCraftEngine,
        onRecordingShortcutChanged: @escaping (Bool) -> Void
    ) {
        self.engine = engine
        self.viewModel = SettingsViewModel(
            settings: engine.settings,
            exportFolderDisplayPath: engine.exportFolderDisplayPath,
            isLaunchAtLoginEnabled: engine.isLaunchAtLoginEnabled,
            isAccessibilityTrusted: engine.isAccessibilityTrusted
        )
        self.onRecordingShortcutChanged = onRecordingShortcutChanged
        super.init()
    }

    func show() {
        viewModel.syncSettings(engine.settings, exportFolderDisplayPath: engine.exportFolderDisplayPath)
        viewModel.hasLaunchAtLoginError = false
        refreshLiveStatus()

        let window = ensureWindow()
        window.title = viewModel.strings.string(.settingsWindowTitle)
        resizeWindowToFitContent(window)

        if !window.isVisible {
            centerWindowOnActiveScreen(window)
        }

        startLiveStatusTimer()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func syncSettings(_ settings: ClipCraftSettings) {
        viewModel.syncSettings(settings, exportFolderDisplayPath: engine.exportFolderDisplayPath)
        if let window {
            window.title = viewModel.strings.string(.settingsWindowTitle)
            resizeWindowToFitContent(window)
        }
    }

    func dismiss() {
        cancelShortcutRecordingIfNeeded()
        stopLiveStatusTimer()
        window?.orderOut(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshLiveStatus()
    }

    func windowDidResignKey(_ notification: Notification) {
        commitPendingDrafts()
        cancelShortcutRecordingIfNeeded()
    }

    func windowWillClose(_ notification: Notification) {
        commitPendingDrafts()
        cancelShortcutRecordingIfNeeded()
        stopLiveStatusTimer()
    }

    private func ensureWindow() -> NSWindow {
        if let existing = window {
            return existing
        }

        let settingsView = SettingsView(
            viewModel: viewModel,
            onToggleLaunchAtLogin: { [weak self] enabled in
                self?.handleToggleLaunchAtLogin(enabled)
            },
            onUpdateLanguage: { [weak self] language in
                self?.engine.updateLanguage(language)
            },
            onUpdateHistoryLimit: { [weak self] limit in
                guard let self else { return }
                self.engine.updateHistoryLimit(limit)
            },
            onToggleClosePickerAfterPaste: { [weak self] enabled in
                guard let self else { return }
                self.engine.setClosePickerAfterPaste(enabled)
            },
            onChooseExportFolder: { [weak self] in
                self?.chooseExportFolder()
            },
            onResetExportFolder: { [weak self] in
                self?.engine.setExportFolder(nil)
            },
            onToggleKeepCopyWhenSending: { [weak self] enabled in
                self?.engine.setKeepCopyWhenSending(enabled)
            },
            onToggleRevealInFinderAfterExport: { [weak self] enabled in
                self?.engine.setRevealInFinderAfterExport(enabled)
            },
            onOpenAccessibilitySettings: { [weak self] in
                self?.engine.openAccessibilitySettings()
            }
        )

        viewModel.shortcutRecorderState.configure(
            onChange: { [weak self] shortcut in
                self?.engine.updateHotkey(shortcut)
            },
            onRecordingStateChanged: { [weak self] isRecording in
                self?.onRecordingShortcutChanged(isRecording)
            }
        )

        let hostingView = NSHostingView(rootView: settingsView)
        let fittingSize = hostingView.fittingSize
        let contentRect = NSRect(
            x: 0,
            y: 0,
            width: Self.windowWidth,
            height: max(280, fittingSize.height)
        )

        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = viewModel.strings.string(.settingsWindowTitle)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.delegate = self

        self.hostingView = hostingView
        self.window = window
        return window
    }

    private func chooseExportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = engine.exportFolderURL

        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.engine.setExportFolder(url.path)
        }
    }

    private func handleToggleLaunchAtLogin(_ enabled: Bool) {
        do {
            let actualState = try engine.setLaunchAtLoginEnabled(enabled)
            viewModel.isLaunchAtLoginEnabled = actualState
            viewModel.hasLaunchAtLoginError = false
        } catch {
            viewModel.isLaunchAtLoginEnabled = engine.isLaunchAtLoginEnabled
            viewModel.hasLaunchAtLoginError = true
            if let window {
                resizeWindowToFitContent(window)
            }
        }
    }

    private func refreshLiveStatus() {
        let wasTrusted = viewModel.isAccessibilityTrusted
        viewModel.refreshLiveStatus(
            isLaunchAtLoginEnabled: engine.isLaunchAtLoginEnabled,
            isAccessibilityTrusted: engine.isAccessibilityTrusted
        )
        if wasTrusted != viewModel.isAccessibilityTrusted, let window {
            resizeWindowToFitContent(window)
        }
    }

    private func resizeWindowToFitContent(_ window: NSWindow) {
        guard let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let targetHeight = max(280, ceil(hostingView.fittingSize.height))
        var frame = window.frame
        let targetContentSize = NSSize(width: Self.windowWidth, height: targetHeight)
        let targetWindowSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize)).size
        let heightDelta = targetWindowSize.height - frame.height
        frame.origin.y -= heightDelta
        frame.size = targetWindowSize
        window.setFrame(frame, display: true, animate: false)
    }

    private func centerWindowOnActiveScreen(_ window: NSWindow) {
        guard let visibleFrame = PanelLayoutSupport.screen()?.visibleFrame else {
            window.center()
            return
        }

        let originX = visibleFrame.midX - window.frame.width / 2
        let originY = visibleFrame.midY - window.frame.height / 2
        window.setFrameOrigin(NSPoint(x: round(originX), y: round(originY)))
    }

    private func commitPendingDrafts() {
        viewModel.commitHistoryLimitDraft { [weak self] limit in
            self?.engine.updateHistoryLimit(limit)
        }
    }

    private func cancelShortcutRecordingIfNeeded() {
        viewModel.shortcutRecorderState.stopRecording()
    }

    private func startLiveStatusTimer() {
        stopLiveStatusTimer()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshLiveStatus()
            }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        liveStatusTimer = timer
    }

    private func stopLiveStatusTimer() {
        liveStatusTimer?.invalidate()
        liveStatusTimer = nil
    }
}
