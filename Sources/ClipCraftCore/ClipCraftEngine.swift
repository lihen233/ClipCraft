import AppKit
import Foundation

public final class ClipCraftEngine {
    public private(set) var history: [Clip]
    public private(set) var settings: ClipCraftSettings
    public var onHistoryChanged: (([Clip]) -> Void)?
    public var onSettingsChanged: ((ClipCraftSettings) -> Void)?

    private let systemAdapter: SystemAdapter
    private let historyStore: HistoryStore
    private let now: () -> Date
    private var lastObservedChangeCount: Int

    public init(
        systemAdapter: SystemAdapter,
        storageDirectory: URL,
        settings: ClipCraftSettings? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.systemAdapter = systemAdapter
        self.historyStore = HistoryStore(storageDirectory: storageDirectory)
        let resolvedSettings = settings ?? historyStore.loadSettings() ?? ClipCraftSettings()
        self.settings = resolvedSettings
        self.now = now
        self.lastObservedChangeCount = systemAdapter.pasteboardChangeCount()

        let loaded = historyStore.loadHistory()
        let limit = max(1, resolvedSettings.historyLimit)
        if loaded.count > limit {
            self.history = Array(loaded.prefix(limit))
            let evicted = Array(loaded[limit...])
            deleteUnreferencedImageFiles(for: evicted)
            historyStore.saveHistory(self.history)
        } else {
            self.history = loaded
        }
    }

    public static func defaultStorageDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("ClipCraft", isDirectory: true)
    }

    public static let maxImageByteSize = 20 * 1024 * 1024

    private static let asciiImageSearchKeywords = ["image", "img", "png", "screenshot", "photo", "picture"]
    private static let cjkImageSearchKeywords = ["图片", "截图"]

    public func filteredHistory(matching query: String) -> [Clip] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return history
        }

        return history.filter { clip in
            switch clip.content {
            case .plainText(let text):
                return text.localizedCaseInsensitiveContains(trimmed)
            case .image(let imageData):
                return imageMatches(imageData, query: trimmed)
            }
        }
    }

    private func imageMatches(_ image: ImageClipData, query: String) -> Bool {
        let asciiDimensions = "\(image.pixelWidth)x\(image.pixelHeight)"
        let unicodeDimensions = image.dimensionsLabel
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return true }

        return tokens.allSatisfy { token in
            let tokenString = String(token)
            if Self.cjkImageSearchKeywords.contains(where: { $0.hasPrefix(tokenString) }) {
                return true
            }
            if tokenString.count >= 2,
               Self.asciiImageSearchKeywords.contains(where: { $0.hasPrefix(tokenString) }) {
                return true
            }
            if tokenString.contains(where: \.isNumber) {
                return asciiDimensions.contains(tokenString) || unicodeDimensions.contains(tokenString)
            }
            return false
        }
    }

    @discardableResult
    public func deleteClip(id clipID: UUID) -> Bool {
        guard let index = history.firstIndex(where: { $0.id == clipID }) else {
            return false
        }

        let removed = history.remove(at: index)
        deleteUnreferencedImageFiles(for: [removed])
        historyStore.saveHistory(history)
        onHistoryChanged?(history)
        return true
    }

    public func clearHistory() {
        history.removeAll()
        historyStore.deleteAllImageFiles()
        historyStore.saveHistory(history)
        onHistoryChanged?(history)
    }

    public func imageURL(for clip: Clip) -> URL? {
        guard let image = clip.image else { return nil }
        return historyStore.imagesDirectoryURL.appendingPathComponent(image.imageFileName)
    }

    public func thumbnailURL(for clip: Clip) -> URL? {
        guard let image = clip.image else { return nil }
        return historyStore.imagesDirectoryURL.appendingPathComponent(image.thumbnailFileName)
    }

    @discardableResult
    public func pollPasteboard() -> Bool {
        let currentChangeCount = systemAdapter.pasteboardChangeCount()
        guard currentChangeCount != lastObservedChangeCount else {
            return false
        }
        lastObservedChangeCount = currentChangeCount

        let snapshot = systemAdapter.readPasteboardSnapshot()
        guard snapshot.markers.isEmpty else {
            return false
        }
        guard !snapshot.hasFileURL else {
            return false
        }

        if snapshot.pngData != nil || snapshot.tiffData != nil {
            switch ImageClipProcessor.process(
                pngData: snapshot.pngData,
                tiffData: snapshot.tiffData,
                maxByteSize: Self.maxImageByteSize
            ) {
            case .captured(let processed):
                return captureImage(processed)
            case .skippedOversized:
                return false
            case .invalid:
                break
            }
        }

        guard let text = extractNormalizedPlainText(from: snapshot) else {
            return false
        }

        let timestamp = now()
        if let existingIndex = history.firstIndex(where: { $0.content == .plainText(text) }) {
            var existing = history.remove(at: existingIndex)
            existing.capturedAt = timestamp
            history.insert(existing, at: 0)
        } else {
            let clip = Clip(content: .plainText(text), capturedAt: timestamp)
            history.insert(clip, at: 0)
        }

        enforceHistoryLimit()
        historyStore.saveHistory(history)
        onHistoryChanged?(history)
        return true
    }

    public var isAccessibilityTrusted: Bool {
        systemAdapter.isAccessibilityTrusted()
    }

    public func openAccessibilitySettings() {
        systemAdapter.openAccessibilitySettings()
    }

    public var isLaunchAtLoginEnabled: Bool {
        systemAdapter.isLaunchAtLoginEnabled()
    }

    @discardableResult
    public func setLaunchAtLoginEnabled(_ enabled: Bool) throws -> Bool {
        try systemAdapter.setLaunchAtLoginEnabled(enabled)
        return systemAdapter.isLaunchAtLoginEnabled()
    }

    public func setClosePickerAfterPaste(_ enabled: Bool) {
        settings.closePickerAfterPaste = enabled
        historyStore.saveSettings(settings)
        onSettingsChanged?(settings)
    }

    /// The resolved **Export folder**: the persisted path, or the system Downloads folder.
    /// Returns nil only when the system cannot resolve Downloads at all.
    public var exportFolderURL: URL? {
        if let path = settings.exportFolderPath, !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return Self.defaultExportFolderURL()
    }

    public var exportFolderDisplayPath: String {
        exportFolderURL.map { ClipCraftStrings.displayPath($0) } ?? ""
    }

    public var isUsingDefaultExportFolder: Bool {
        settings.exportFolderPath?.isEmpty ?? true
    }

    public static func defaultExportFolderURL() -> URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    private func updateSettings(_ mutate: (inout ClipCraftSettings) -> Void) {
        mutate(&settings)
        historyStore.saveSettings(settings)
        onSettingsChanged?(settings)
    }

    public func setExportFolder(_ path: String?) {
        let normalized = (path?.isEmpty ?? true) ? nil : path
        updateSettings { $0.exportFolderPath = normalized }
    }

    public func setKeepCopyWhenSending(_ enabled: Bool) {
        updateSettings { $0.keepCopyWhenSending = enabled }
    }

    public func setRevealInFinderAfterExport(_ enabled: Bool) {
        updateSettings { $0.revealInFinderAfterExport = enabled }
    }

    public func updateLanguage(_ language: AppLanguage) {
        settings.language = language
        historyStore.saveSettings(settings)
        onSettingsChanged?(settings)
    }

    @discardableResult
    public func updateHotkey(_ shortcut: HotkeyShortcut) -> Bool {
        guard shortcut.isValid else {
            return false
        }
        settings.hotkey = shortcut
        historyStore.saveSettings(settings)
        onSettingsChanged?(settings)
        return true
    }

    public func updateHistoryLimit(_ limit: Int) {
        let clamped = max(1, limit)
        settings.historyLimit = clamped
        historyStore.saveSettings(settings)

        if enforceHistoryLimit() {
            historyStore.saveHistory(history)
            onHistoryChanged?(history)
        }
        onSettingsChanged?(settings)
    }

    public func preparePickerPresentation() {
        systemAdapter.captureFrontmostApplication()
    }

    /// Writes the Clip's unmodified text into a UTF-8 .txt file at the requested location.
    @discardableResult
    public func exportClipAsTextFile(
        clipID: UUID,
        location: ExportLocation = .exportFolder
    ) -> Result<URL, ExportClipError> {
        guard let clip = history.first(where: { $0.id == clipID }) else {
            return .failure(.clipNotFound)
        }
        guard case .plainText(let text) = clip.content else {
            return .failure(.nonPlainTextClip)
        }

        let folder: URL
        switch location {
        case .exportFolder:
            guard let exportFolder = exportFolderURL else {
                return .failure(.exportFolderUnresolved)
            }
            folder = exportFolder
        case .temporaryDirectory:
            folder = FileManager.default.temporaryDirectory
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(.exportFolderUnavailable(folderURL: folder))
        }

        guard let data = text.data(using: .utf8) else {
            return .failure(.writeFailed(folderURL: folder))
        }

        let baseName = ExportFileNaming.baseName(for: text, date: now(), timeZone: .current)
        let fileURL = ExportFileNaming.availableURL(in: folder, baseName: baseName)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return .failure(.writeFailed(folderURL: folder))
        }
        return .success(fileURL)
    }

    /// Save as TXT: Export into the Export folder and reveal it when that preference is on.
    @discardableResult
    public func saveClipAsTXT(clipID: UUID) -> Result<URL, ExportClipError> {
        let result = exportClipAsTextFile(clipID: clipID, location: .exportFolder)
        if case .success(let fileURL) = result, settings.revealInFinderAfterExport {
            systemAdapter.revealInFinder(fileURL)
        }
        return result
    }

    /// Send as File: Export, put only the file URL on the pasteboard, then paste through the Direct Paste handoff.
    @discardableResult
    public func sendClipAsFile(
        clipID: UUID,
        yieldPickerFocus: (() -> Void)? = nil,
        restorePickerFocus: (@Sendable () -> Void)? = nil
    ) -> Result<SendAsFileOutcome, ExportClipError> {
        let location: ExportLocation = settings.keepCopyWhenSending ? .exportFolder : .temporaryDirectory
        let exportedURL: URL
        switch exportClipAsTextFile(clipID: clipID, location: location) {
        case .success(let fileURL):
            exportedURL = fileURL
        case .failure(let error):
            return .failure(error)
        }

        systemAdapter.writeFileURLToPasteboard(exportedURL)
        lastObservedChangeCount = systemAdapter.pasteboardChangeCount()

        let delivered = deliverSyntheticPaste(
            yieldPickerFocus: yieldPickerFocus,
            completion: restorePickerFocus
        )
        return .success(
            SendAsFileOutcome(
                fileURL: exportedURL,
                didFallBackToCopyOnly: !delivered
            )
        )
    }

    @discardableResult
    public func directPaste(
        clipID: UUID,
        yieldPickerFocus: (() -> Void)? = nil,
        restorePickerFocus: (@Sendable () -> Void)? = nil
    ) -> PasteActionOutcome? {
        guard let promoted = promoteAndWriteClipToPasteboard(clipID: clipID) else {
            return nil
        }

        return performDirectPasteDelivery(
            clip: promoted,
            yieldPickerFocus: yieldPickerFocus,
            restorePickerFocus: restorePickerFocus
        )
    }

    @discardableResult
    public func copyOnly(clipID: UUID) -> PasteActionOutcome? {
        guard let promoted = promoteAndWriteClipToPasteboard(clipID: clipID) else {
            return nil
        }
        return .copiedOnly(clip: promoted, shouldDismissPicker: settings.closePickerAfterPaste)
    }

    public static func isValidEditedPlainText(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func canEditClip(clipID: UUID) -> Bool {
        guard let clip = history.first(where: { $0.id == clipID }) else {
            return false
        }
        return clip.isEditable
    }

    @discardableResult
    public func editClip(clipID: UUID, newText: String) -> Result<EditClipOutcome, EditClipError> {
        switch applyPlainTextEdit(clipID: clipID, newText: newText) {
        case .failure(let error):
            return .failure(error)
        case .success(let outcome):
            historyStore.saveHistory(history)
            onHistoryChanged?(history)
            return .success(outcome)
        }
    }

    @discardableResult
    public func editClipAndDirectPaste(
        clipID: UUID,
        newText: String,
        yieldPickerFocus: (() -> Void)? = nil,
        restorePickerFocus: (@Sendable () -> Void)? = nil
    ) -> Result<PasteActionOutcome, EditClipError> {
        let outcome: EditClipOutcome
        switch applyPlainTextEdit(clipID: clipID, newText: newText) {
        case .failure(let error):
            return .failure(error)
        case .success(let editOutcome):
            outcome = editOutcome
        }

        systemAdapter.writePlainTextToPasteboard(newText)
        lastObservedChangeCount = systemAdapter.pasteboardChangeCount()
        historyStore.saveHistory(history)
        onHistoryChanged?(history)

        return .success(
            performDirectPasteDelivery(
                clip: outcome.clip,
                yieldPickerFocus: yieldPickerFocus,
                restorePickerFocus: restorePickerFocus
            )
        )
    }

    private func applyPlainTextEdit(clipID: UUID, newText: String) -> Result<EditClipOutcome, EditClipError> {
        guard let index = history.firstIndex(where: { $0.id == clipID }) else {
            return .failure(.clipNotFound)
        }
        guard history[index].isEditable else {
            return .failure(.nonPlainTextClip)
        }
        guard Self.isValidEditedPlainText(newText) else {
            return .failure(.emptyText)
        }

        var edited = history.remove(at: index)
        var mergedDuplicateID: UUID?
        if let duplicateIndex = history.firstIndex(where: { $0.content == .plainText(newText) }) {
            mergedDuplicateID = history.remove(at: duplicateIndex).id
        }
        edited.content = .plainText(newText)
        edited.capturedAt = now()
        history.insert(edited, at: 0)

        return .success(EditClipOutcome(clip: edited, mergedDuplicateClipID: mergedDuplicateID))
    }

    private func performDirectPasteDelivery(
        clip: Clip,
        yieldPickerFocus: (() -> Void)?,
        restorePickerFocus: (@Sendable () -> Void)?
    ) -> PasteActionOutcome {
        let shouldDismissPicker = settings.closePickerAfterPaste
        let delivered = deliverSyntheticPaste(
            yieldPickerFocus: yieldPickerFocus,
            completion: shouldDismissPicker ? nil : restorePickerFocus
        )
        guard delivered else {
            return .fellBackToCopyOnlyMissingAccessibility(
                clip: clip,
                shouldDismissPicker: shouldDismissPicker
            )
        }
        return .directPasted(clip: clip, shouldDismissPicker: shouldDismissPicker)
    }

    @discardableResult
    private func deliverSyntheticPaste(
        yieldPickerFocus: (() -> Void)?,
        completion: (@Sendable () -> Void)?
    ) -> Bool {
        guard systemAdapter.isAccessibilityTrusted() else {
            return false
        }
        yieldPickerFocus?()
        systemAdapter.activatePreviousApplication()
        systemAdapter.performSyntheticPaste(completion: completion)
        return true
    }

    private func promoteAndWriteClipToPasteboard(clipID: UUID) -> Clip? {
        guard let index = history.firstIndex(where: { $0.id == clipID }) else {
            return nil
        }

        let targetClip = history[index]
        switch targetClip.content {
        case .plainText(let text):
            systemAdapter.writePlainTextToPasteboard(text)
        case .image(let imageData):
            guard let pngData = historyStore.loadImageData(fileName: imageData.imageFileName) else {
                return nil
            }
            let tiffData = ImageClipProcessor.makeTIFFData(fromPNG: pngData)
            systemAdapter.writeImageToPasteboard(pngData: pngData, tiffData: tiffData)
        }

        lastObservedChangeCount = systemAdapter.pasteboardChangeCount()

        var clip = history.remove(at: index)
        clip.capturedAt = now()
        history.insert(clip, at: 0)

        historyStore.saveHistory(history)
        onHistoryChanged?(history)
        return clip
    }

    private func captureImage(_ processed: ProcessedImage) -> Bool {
        let timestamp = now()

        if let existingIndex = history.firstIndex(where: { $0.image?.contentHash == processed.contentHash }) {
            var existing = history.remove(at: existingIndex)
            existing.capturedAt = timestamp
            history.insert(existing, at: 0)
            historyStore.saveHistory(history)
            onHistoryChanged?(history)
            return true
        }

        let clipID = UUID()
        let baseName = clipID.uuidString.lowercased()
        let imageFileName = "\(baseName).png"
        let thumbnailFileName = "\(baseName)-thumb.png"

        do {
            try historyStore.saveImageFiles(
                pngData: processed.pngData,
                thumbnailData: processed.thumbnailData,
                imageFileName: imageFileName,
                thumbnailFileName: thumbnailFileName
            )
        } catch {
            return false
        }

        let imageData = ImageClipData(
            imageFileName: imageFileName,
            thumbnailFileName: thumbnailFileName,
            pixelWidth: processed.pixelWidth,
            pixelHeight: processed.pixelHeight,
            byteSize: processed.byteSize,
            contentHash: processed.contentHash
        )
        let clip = Clip(id: clipID, content: .image(imageData), capturedAt: timestamp)
        history.insert(clip, at: 0)

        enforceHistoryLimit()
        historyStore.saveHistory(history)
        onHistoryChanged?(history)
        return true
    }

    @discardableResult
    private func enforceHistoryLimit() -> Bool {
        let limit = max(1, settings.historyLimit)
        guard history.count > limit else {
            return false
        }
        let evicted = Array(history[limit..<history.count])
        history.removeSubrange(limit..<history.count)
        deleteUnreferencedImageFiles(for: evicted)
        return true
    }

    private func deleteUnreferencedImageFiles(for clips: [Clip]) {
        let referencedImageFiles = Set(history.compactMap { $0.image?.imageFileName })
        for clip in clips {
            guard let image = clip.image,
                  !referencedImageFiles.contains(image.imageFileName) else {
                continue
            }
            historyStore.deleteImageFiles(for: image)
        }
    }

    private func extractNormalizedPlainText(from snapshot: PasteboardSnapshot) -> String? {
        if let plain = snapshot.plainText,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return plain
        }

        if let rtfData = snapshot.rtfData,
           let attributed = try? NSAttributedString(
               data: rtfData,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ) {
            let extracted = attributed.string
            if !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return extracted
            }
        }

        if let htmlData = snapshot.htmlData,
           let html = String(data: htmlData, encoding: .utf8) ?? String(data: htmlData, encoding: .utf16) {
            let extracted = stripHTMLToPlainText(html)
            if !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return extracted
            }
        }

        return nil
    }

    private func stripHTMLToPlainText(_ html: String) -> String {
        var working = html
        working = working.replacingOccurrences(
            of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#,
            with: "",
            options: .regularExpression
        )
        working = working.replacingOccurrences(
            of: #"(?i)<br\s*/?>"#,
            with: "\n",
            options: .regularExpression
        )
        working = working.replacingOccurrences(
            of: #"(?i)</(p|div|li|tr|h[1-6])>"#,
            with: "\n",
            options: .regularExpression
        )
        working = working.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        )
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in entities {
            working = working.replacingOccurrences(of: entity, with: replacement)
        }
        return working.trimmingCharacters(in: .newlines)
    }
}
