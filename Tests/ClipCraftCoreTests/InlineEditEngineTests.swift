import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ClipCraftCore

struct InlineEditEngineTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftInlineEditTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Saving an inline edit overwrites the plain-text Clip in place, moves it to the top, and persists across restarts")
    func editPlainTextClipOverwritesMovesToTopAndPersists() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "older typo text")
        #expect(engine.pollPasteboard() == true)
        let olderID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(plainText: "newest text")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.map(\.plainText) == ["newest text", "older typo text"])

        var observedHistories: [[Clip]] = []
        engine.onHistoryChanged = { observedHistories.append($0) }

        let editTime = Date(timeIntervalSince1970: 1_700_000_100)
        currentTime = editTime
        let editedText = "  fixed multi-line\n  snippet  "
        let result = engine.editClip(clipID: olderID, newText: editedText)

        let outcome = try result.get()
        #expect(outcome.clip.id == olderID)
        #expect(outcome.clip.content == .plainText(editedText))
        #expect(outcome.clip.capturedAt == editTime)
        #expect(outcome.mergedDuplicateClipID == nil)

        #expect(engine.history.count == 2)
        #expect(engine.history.map(\.plainText) == [editedText, "newest text"])
        #expect(engine.history[0] == outcome.clip)
        #expect(observedHistories.count == 1)
        #expect(observedHistories.first == engine.history)

        // Verify persistence across a fresh engine instance pointed at the same directory
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)
    }

    @Test("Empty or whitespace-only edits and unknown Clip IDs are rejected without modifying History")
    func rejectsEmptyWhitespaceAndUnknownClipEdits() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "original text")
        #expect(engine.pollPasteboard() == true)
        let originalClip = try #require(engine.history.first)
        #expect(originalClip.isEditable == true)
        #expect(engine.canEditClip(clipID: originalClip.id) == true)
        #expect(engine.canEditClip(clipID: UUID()) == false)

        #expect(ClipCraftEngine.isValidEditedPlainText("") == false)
        #expect(ClipCraftEngine.isValidEditedPlainText("   \n\t  ") == false)
        #expect(ClipCraftEngine.isValidEditedPlainText(" ok ") == true)

        var historyChangeCount = 0
        engine.onHistoryChanged = { _ in historyChangeCount += 1 }

        currentTime = Date(timeIntervalSince1970: 1_700_000_050)
        #expect(engine.editClip(clipID: originalClip.id, newText: "") == .failure(.emptyText))
        #expect(engine.editClip(clipID: originalClip.id, newText: "   \n\t\r ") == .failure(.emptyText))
        #expect(engine.editClip(clipID: UUID(), newText: "valid text") == .failure(.clipNotFound))

        #expect(engine.history == [originalClip])
        #expect(historyChangeCount == 0)

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == [originalClip])
    }

    @Test("Saving edited text that matches another existing Clip merges into one deduplicated Clip at top")
    func mergesDuplicateWhenEditedTextMatchesAnotherClip() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "alpha")
        engine.pollPasteboard()
        let alphaID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_010)
        adapter.simulateCopy(plainText: "beta")
        engine.pollPasteboard()
        let betaID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(plainText: "gamma")
        engine.pollPasteboard()
        let gammaID = try #require(engine.history.first?.id)

        #expect(engine.history.map(\.plainText) == ["gamma", "beta", "alpha"])

        // Case 1: Edit middle Clip ("beta") to match top Clip ("gamma") -> merges into one Clip at index 0
        let firstMergeTime = Date(timeIntervalSince1970: 1_700_000_100)
        currentTime = firstMergeTime
        let firstMerge = try engine.editClip(clipID: betaID, newText: "gamma").get()

        #expect(firstMerge.clip.id == betaID)
        #expect(firstMerge.clip.plainText == "gamma")
        #expect(firstMerge.clip.capturedAt == firstMergeTime)
        #expect(firstMerge.mergedDuplicateClipID == gammaID)
        #expect(engine.history.count == 2)
        #expect(engine.history.map(\.plainText) == ["gamma", "alpha"])
        #expect(engine.history.map(\.id) == [betaID, alphaID])

        // Case 2: Edit top Clip ("gamma") to match bottom Clip ("alpha") -> merges into one Clip at index 0
        let secondMergeTime = Date(timeIntervalSince1970: 1_700_000_200)
        currentTime = secondMergeTime
        let secondMerge = try engine.editClip(clipID: betaID, newText: "alpha").get()

        #expect(secondMerge.clip.id == betaID)
        #expect(secondMerge.clip.plainText == "alpha")
        #expect(secondMerge.clip.capturedAt == secondMergeTime)
        #expect(secondMerge.mergedDuplicateClipID == alphaID)
        #expect(engine.history.count == 1)
        #expect(engine.history.map(\.plainText) == ["alpha"])

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)
    }

    @Test("Save & Direct Paste edits in place, moves to top, persists, writes pasteboard, suppresses echo, and synthesizes Cmd+V")
    func editAndDirectPasteSequencesAndObeysCloseSetting() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: true),
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "draft v1")
        engine.pollPasteboard()
        let draftID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_010)
        adapter.simulateCopy(plainText: "other clip")
        engine.pollPasteboard()

        engine.preparePickerPresentation()

        var historyNotifications = 0
        engine.onHistoryChanged = { _ in historyNotifications += 1 }

        let editPasteTime = Date(timeIntervalSince1970: 1_700_000_120)
        currentTime = editPasteTime
        let outcome = try engine.editClipAndDirectPaste(
            clipID: draftID,
            newText: "draft v2 final",
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        ).get()

        let expectedClip = try #require(engine.history.first)
        #expect(expectedClip.id == draftID)
        #expect(expectedClip.plainText == "draft v2 final")
        #expect(expectedClip.capturedAt == editPasteTime)
        #expect(outcome == .directPasted(clip: expectedClip, shouldDismissPicker: true))
        #expect(engine.history.map(\.plainText) == ["draft v2 final", "other clip"])
        #expect(historyNotifications == 1)

        #expect(adapter.events == [
            .captureFrontmostApplication,
            .writePlainText("draft v2 final"),
            .custom("yieldPicker"),
            .activatePreviousApplication,
            .synthesizePaste
        ])
        #expect(adapter.readPasteboardSnapshot().plainText == "draft v2 final")

        // Self-write echo is suppressed
        #expect(engine.pollPasteboard() == false)

        // Persisted on disk
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)

        // With closePickerAfterPaste = false and duplicate merge, restores Picker after paste
        let keepOpenAdapter = FakeSystemAdapter()
        let keepOpenEngine = ClipCraftEngine(
            systemAdapter: keepOpenAdapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: false),
            now: { Date(timeIntervalSince1970: 1_700_000_200) }
        )
        let otherID = try #require(keepOpenEngine.history.last?.id)
        keepOpenEngine.preparePickerPresentation()

        let keepOpenOutcome = try keepOpenEngine.editClipAndDirectPaste(
            clipID: otherID,
            newText: "draft v2 final",
            yieldPickerFocus: { keepOpenAdapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { keepOpenAdapter.recordEvent(.custom("restorePicker")) }
        ).get()

        let mergedTop = try #require(keepOpenEngine.history.first)
        #expect(keepOpenEngine.history.count == 1)
        #expect(mergedTop.id == otherID)
        #expect(keepOpenOutcome == .directPasted(clip: mergedTop, shouldDismissPicker: false))
        #expect(keepOpenAdapter.events == [
            .captureFrontmostApplication,
            .writePlainText("draft v2 final"),
            .custom("yieldPicker"),
            .activatePreviousApplication,
            .synthesizePaste,
            .custom("restorePicker")
        ])
    }

    @Test("Save & Direct Paste falls back to Copy Only when Accessibility is missing while still persisting the edit")
    func editAndDirectPasteFallsBackWhenAccessibilityMissing() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        adapter.accessibilityTrusted = false
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "before edit")
        engine.pollPasteboard()
        let clipID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_030)
        adapter.simulateCopy(plainText: "second")
        engine.pollPasteboard()

        let editTime = Date(timeIntervalSince1970: 1_700_000_090)
        currentTime = editTime
        let outcome = try engine.editClipAndDirectPaste(
            clipID: clipID,
            newText: "after edit",
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        ).get()

        let updated = try #require(engine.history.first)
        #expect(updated.id == clipID)
        #expect(updated.plainText == "after edit")
        #expect(updated.capturedAt == editTime)
        #expect(outcome == .fellBackToCopyOnlyMissingAccessibility(clip: updated, shouldDismissPicker: true))
        #expect(adapter.events == [.writePlainText("after edit")])
        #expect(adapter.readPasteboardSnapshot().plainText == "after edit")
        #expect(engine.pollPasteboard() == false)

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)
    }

    @Test("Save & Direct Paste rejects empty text or unknown Clip ID with zero side effects")
    func editAndDirectPasteRejectsInvalidInputsWithNoSideEffects() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let fixedTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { fixedTime }
        )

        adapter.simulateCopy(plainText: "untouched")
        engine.pollPasteboard()
        let original = try #require(engine.history.first)

        let emptyResult = engine.editClipAndDirectPaste(
            clipID: original.id,
            newText: "   \n ",
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) }
        )
        #expect(emptyResult == .failure(.emptyText))

        let unknownResult = engine.editClipAndDirectPaste(
            clipID: UUID(),
            newText: "valid",
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) }
        )
        #expect(unknownResult == .failure(.clipNotFound))

        #expect(engine.history == [original])
        #expect(adapter.events.isEmpty)
    }

    @Test("Saving unchanged text on an older Clip does not self-merge and still promotes it to the top")
    func editWithUnchangedTextPromotesWithoutSelfMerge() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "keep me")
        engine.pollPasteboard()
        let keepMeID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(plainText: "newer")
        engine.pollPasteboard()

        let editTime = Date(timeIntervalSince1970: 1_700_000_060)
        currentTime = editTime
        let outcome = try engine.editClip(clipID: keepMeID, newText: "keep me").get()

        #expect(outcome.clip.id == keepMeID)
        #expect(outcome.clip.capturedAt == editTime)
        #expect(outcome.mergedDuplicateClipID == nil)
        #expect(engine.history.map(\.plainText) == ["keep me", "newer"])
    }

    @Test("Image Clips are not editable and reject editClip and editClipAndDirectPaste with nonPlainTextClip")
    func rejectsImageClipEditsWithoutModifyingHistory() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let fixedTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { fixedTime }
        )

        let pngData = try makeSamplePNGData()
        adapter.simulateCopy(pngData: pngData)
        #expect(engine.pollPasteboard() == true)

        let imageClip = try #require(engine.history.first)
        #expect(imageClip.image != nil)
        #expect(imageClip.isEditable == false)
        #expect(engine.canEditClip(clipID: imageClip.id) == false)

        var historyChangeCount = 0
        engine.onHistoryChanged = { _ in historyChangeCount += 1 }

        let editResult = engine.editClip(clipID: imageClip.id, newText: "cannot edit image")
        #expect(editResult == .failure(.nonPlainTextClip))

        let editAndPasteResult = engine.editClipAndDirectPaste(
            clipID: imageClip.id,
            newText: "cannot edit image",
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) }
        )
        #expect(editAndPasteResult == .failure(.nonPlainTextClip))

        #expect(engine.history == [imageClip])
        #expect(historyChangeCount == 0)
        #expect(adapter.events.isEmpty)

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == [imageClip])
    }

    private func makeSamplePNGData() throws -> Data {
        var pixels: [UInt8] = [40, 120, 220, 255]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let cgImage: CGImage = try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            ))
            return try #require(context.makeImage())
        }

        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination) == true)
        return output as Data
    }
}
