import AppKit
import ApplicationServices
import Carbon
import ClipCraftCore
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

final class LiveSystemAdapter: SystemAdapter {
    private let pasteboard: NSPasteboard
    private let pasteHandoffDelay: TimeInterval
    private let postPasteRestoreDelay: TimeInterval
    private var previousApplication: NSRunningApplication?

    init(
        pasteboard: NSPasteboard = .general,
        pasteHandoffDelay: TimeInterval = 0.08,
        postPasteRestoreDelay: TimeInterval = 0.06
    ) {
        self.pasteboard = pasteboard
        self.pasteHandoffDelay = pasteHandoffDelay
        self.postPasteRestoreDelay = postPasteRestoreDelay
    }

    func pasteboardChangeCount() -> Int {
        pasteboard.changeCount
    }

    func readPasteboardSnapshot() -> PasteboardSnapshot {
        let changeCount = pasteboard.changeCount
        let typeNames = collectPasteboardTypeNames()
        let markers = detectMarkers(in: typeNames)

        // Never read sensitive payload bytes when a Concealed Copy marker is present.
        if !markers.isEmpty {
            return PasteboardSnapshot(changeCount: changeCount, markers: markers)
        }

        // Ignore Finder file/folder copies completely (including any attached file icon bitmap).
        if containsFileURLType(in: typeNames) {
            return PasteboardSnapshot(changeCount: changeCount, hasFileURL: true)
        }

        let pngData = pasteboard.data(forType: .png)
        let tiffData: Data?
        if let pngData, !pngData.isEmpty {
            tiffData = nil
        } else {
            tiffData = pasteboard.data(forType: .tiff) ?? readFallbackImageData(from: typeNames)
        }

        let plainText = pasteboard.string(forType: .string)
        let rtfData = pasteboard.data(forType: .rtf)
        let htmlData = pasteboard.data(forType: .html)

        return PasteboardSnapshot(
            changeCount: changeCount,
            plainText: plainText,
            rtfData: rtfData,
            htmlData: htmlData,
            pngData: pngData,
            tiffData: tiffData,
            hasFileURL: false,
            markers: []
        )
    }

    func writePlainTextToPasteboard(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func writeImageToPasteboard(pngData: Data, tiffData: Data?) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        if let tiffData {
            item.setData(tiffData, forType: .tiff)
        }
        pasteboard.writeObjects([item])
    }

    func writeFileURLToPasteboard(_ url: URL) {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func captureFrontmostApplication() {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else { return }
        if frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApplication = frontmost
        }
    }

    func activatePreviousApplication() {
        guard let app = previousApplication, !app.isTerminated else { return }
        app.activate()
    }

    func performSyntheticPaste(completion: (@Sendable () -> Void)?) {
        let handoffDelay = pasteHandoffDelay
        let restoreDelay = postPasteRestoreDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + handoffDelay) {
            Self.postCommandV()
            guard let completion else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
                completion()
            }
        }
    }

    func isLaunchAtLoginEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    private static func postCommandV() {
        let vKeyCode = CGKeyCode(kVK_ANSI_V)
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func collectPasteboardTypeNames() -> Set<String> {
        var typeNames = Set<String>()
        if let topLevelTypes = pasteboard.types {
            for type in topLevelTypes {
                typeNames.insert(type.rawValue)
            }
        }
        if let items = pasteboard.pasteboardItems {
            for item in items {
                for type in item.types {
                    typeNames.insert(type.rawValue)
                }
            }
        }
        return typeNames
    }

    private func detectMarkers(in typeNames: Set<String>) -> Set<PasteboardMarker> {
        var markers = Set<PasteboardMarker>()
        for marker in PasteboardMarker.allCases where typeNames.contains(marker.rawValue) {
            markers.insert(marker)
        }
        return markers
    }

    private func containsFileURLType(in typeNames: Set<String>) -> Bool {
        typeNames.contains(NSPasteboard.PasteboardType.fileURL.rawValue)
            || typeNames.contains("NSFilenamesPboardType")
    }

    private func readFallbackImageData(from typeNames: Set<String>) -> Data? {
        for rawType in typeNames {
            guard let utType = UTType(rawType),
                  utType.conforms(to: .image),
                  utType != .icns else {
                continue
            }
            if let data = pasteboard.data(forType: NSPasteboard.PasteboardType(rawType)),
               !data.isEmpty {
                return data
            }
        }
        return nil
    }
}
