import Foundation
import ClipCraftCore

final class FakeSystemAdapter: SystemAdapter, @unchecked Sendable {
    enum RecordedEvent: Equatable, Sendable {
        case captureFrontmostApplication
        case writePlainText(String)
        case writeImage(pngData: Data, tiffData: Data?)
        case writeFileURL(URL)
        case revealInFinder(URL)
        case activatePreviousApplication
        case synthesizePaste
        case openAccessibilitySettings
        case setLaunchAtLogin(Bool)
        case custom(String)
    }

    private let lock = NSLock()
    private var changeCount: Int = 0
    private var snapshot: PasteboardSnapshot = PasteboardSnapshot(changeCount: 0)
    private var recordedEvents: [RecordedEvent] = []
    var accessibilityTrusted: Bool = true
    var launchAtLoginEnabled: Bool = false
    var launchAtLoginError: Error?

    var events: [RecordedEvent] {
        lock.withLock { recordedEvents }
    }

    func recordEvent(_ event: RecordedEvent) {
        lock.withLock { recordedEvents.append(event) }
    }

    func clearEvents() {
        lock.withLock { recordedEvents.removeAll() }
    }

    func pasteboardChangeCount() -> Int {
        lock.withLock { changeCount }
    }

    func readPasteboardSnapshot() -> PasteboardSnapshot {
        lock.withLock { snapshot }
    }

    func writePlainTextToPasteboard(_ text: String) {
        lock.withLock {
            changeCount += 1
            snapshot = PasteboardSnapshot(changeCount: changeCount, plainText: text)
            recordedEvents.append(.writePlainText(text))
        }
    }

    func writeImageToPasteboard(pngData: Data, tiffData: Data?) {
        lock.withLock {
            changeCount += 1
            snapshot = PasteboardSnapshot(changeCount: changeCount, pngData: pngData, tiffData: tiffData)
            recordedEvents.append(.writeImage(pngData: pngData, tiffData: tiffData))
        }
    }

    func writeFileURLToPasteboard(_ url: URL) {
        lock.withLock {
            changeCount += 1
            snapshot = PasteboardSnapshot(changeCount: changeCount, hasFileURL: true)
            recordedEvents.append(.writeFileURL(url))
        }
    }

    func revealInFinder(_ url: URL) {
        recordEvent(.revealInFinder(url))
    }

    /// Replaces the pasteboard contents without advancing the change count (test-only hook).
    func replaceSnapshotForTesting(_ snapshot: PasteboardSnapshot) {
        lock.withLock { self.snapshot = snapshot }
    }

    func isAccessibilityTrusted() -> Bool {
        lock.withLock { accessibilityTrusted }
    }

    func openAccessibilitySettings() {
        recordEvent(.openAccessibilitySettings)
    }

    func captureFrontmostApplication() {
        recordEvent(.captureFrontmostApplication)
    }

    func activatePreviousApplication() {
        recordEvent(.activatePreviousApplication)
    }

    func performSyntheticPaste(completion: (@Sendable () -> Void)?) {
        recordEvent(.synthesizePaste)
        completion?()
    }

    func isLaunchAtLoginEnabled() -> Bool {
        lock.withLock { launchAtLoginEnabled }
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) throws {
        try lock.withLock {
            recordedEvents.append(.setLaunchAtLogin(enabled))
            if let error = launchAtLoginError {
                throw error
            }
            launchAtLoginEnabled = enabled
        }
    }

    func simulateCopy(
        plainText: String? = nil,
        rtfData: Data? = nil,
        htmlData: Data? = nil,
        pngData: Data? = nil,
        tiffData: Data? = nil,
        hasFileURL: Bool = false,
        markers: Set<PasteboardMarker> = []
    ) {
        lock.withLock {
            changeCount += 1
            snapshot = PasteboardSnapshot(
                changeCount: changeCount,
                plainText: plainText,
                rtfData: rtfData,
                htmlData: htmlData,
                pngData: pngData,
                tiffData: tiffData,
                hasFileURL: hasFileURL,
                markers: markers
            )
        }
    }
}
