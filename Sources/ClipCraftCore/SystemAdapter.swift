import Foundation

/// Single OS-interaction seam injected into `ClipCraftEngine`.
public protocol SystemAdapter: AnyObject {
    func pasteboardChangeCount() -> Int
    func readPasteboardSnapshot() -> PasteboardSnapshot
    func writePlainTextToPasteboard(_ text: String)
    func writeImageToPasteboard(pngData: Data, tiffData: Data?)
    func writeFileURLToPasteboard(_ url: URL)
    func revealInFinder(_ url: URL)

    func isAccessibilityTrusted() -> Bool
    func openAccessibilitySettings()

    func captureFrontmostApplication()
    func activatePreviousApplication()
    func performSyntheticPaste(completion: (@Sendable () -> Void)?)

    func isLaunchAtLoginEnabled() -> Bool
    func setLaunchAtLoginEnabled(_ enabled: Bool) throws
}
