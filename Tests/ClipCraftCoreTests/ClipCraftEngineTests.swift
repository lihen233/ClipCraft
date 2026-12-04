import Foundation
import Testing
import ClipCraftCore

struct ClipCraftEngineTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Copying plain text captures a plain-text Clip at the top of History")
    func capturesPlainTextAtTopOfHistory() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        #expect(engine.history.isEmpty)
        #expect(engine.pollPasteboard() == false)

        adapter.simulateCopy(plainText: "first clip")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 1)
        let first = try #require(engine.history.first)
        #expect(first.content == .plainText("first clip"))
        #expect(first.capturedAt == currentTime)

        // Polling again without a new copy is a no-op
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.count == 1)

        // Subsequent copy appears at the top of History
        currentTime = Date(timeIntervalSince1970: 1_700_000_060)
        adapter.simulateCopy(plainText: "second clip")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.map(\.plainText) == ["second clip", "first clip"])

        // Empty or whitespace-only copy is ignored
        adapter.simulateCopy(plainText: "   \n\t ")
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.map(\.plainText) == ["second clip", "first clip"])
    }

    @Test("Copying rich text normalizes and stores only plain-text content")
    func normalizesRichTextToPlainText() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        // Case 1: RTF alongside plain text -> stores plain text
        let rtfWithPlain = Data("{\\rtf1\\ansi {\\b Styled} text}".utf8)
        adapter.simulateCopy(plainText: "Styled text", rtfData: rtfWithPlain)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.first?.content == .plainText("Styled text"))

        // Case 2: RTF only (no plain-text representation on pasteboard)
        let rtfOnly = Data("{\\rtf1\\ansi {\\b Hello} {\\i RTF}}".utf8)
        adapter.simulateCopy(plainText: nil, rtfData: rtfOnly)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.first?.content == .plainText("Hello RTF"))

        // Case 3: HTML only (no plain-text or RTF representation on pasteboard)
        let htmlOnly = Data("<p><strong>Hello</strong> &amp; <em>HTML</em><br>Line 2</p>".utf8)
        adapter.simulateCopy(plainText: nil, htmlData: htmlOnly)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.first?.content == .plainText("Hello & HTML\nLine 2"))
    }

    @Test("Copying duplicate text moves existing Clip to top with updated timestamp")
    func deduplicatesExistingClipByMovingToTop() throws {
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
        let originalAlphaID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_010)
        adapter.simulateCopy(plainText: "beta")
        engine.pollPasteboard()

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(plainText: "gamma")
        engine.pollPasteboard()

        // Re-copying "alpha" should move it to index 0 with the new timestamp and same ID
        let recopyTime = Date(timeIntervalSince1970: 1_700_000_100)
        currentTime = recopyTime
        adapter.simulateCopy(plainText: "alpha")
        #expect(engine.pollPasteboard() == true)

        #expect(engine.history.count == 3)
        #expect(engine.history.map(\.plainText) == ["alpha", "gamma", "beta"])
        #expect(engine.history[0].id == originalAlphaID)
        #expect(engine.history[0].capturedAt == recopyTime)
    }

    @Test("Concealed Copy marked as concealed, transient, or auto-generated is ignored and never persisted")
    func ignoresConcealedCopies() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        adapter.simulateCopy(plainText: "secret-1password", markers: [.concealed])
        #expect(engine.pollPasteboard() == false)

        adapter.simulateCopy(plainText: "temp-transient", markers: [.transient])
        #expect(engine.pollPasteboard() == false)

        adapter.simulateCopy(plainText: "auto-generated-val", markers: [.autoGenerated])
        #expect(engine.pollPasteboard() == false)

        #expect(engine.history.isEmpty)

        // Ensure nothing was written to storageDirectory containing any secret
        let files = try FileManager.default.contentsOfDirectory(at: storageDir, includingPropertiesForKeys: nil)
        #expect(files.isEmpty)
    }

    @Test("History persists across application restarts when reloading from the same storage directory")
    func persistsHistoryAcrossEngineRestarts() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter1 = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine1 = ClipCraftEngine(
            systemAdapter: adapter1,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter1.simulateCopy(plainText: "persisted-one")
        engine1.pollPasteboard()

        currentTime = Date(timeIntervalSince1970: 1_700_000_030)
        adapter1.simulateCopy(plainText: "persisted-two")
        engine1.pollPasteboard()

        // Concealed copy after normal clips must not alter disk state
        adapter1.simulateCopy(plainText: "top-secret-password", markers: [.concealed])
        engine1.pollPasteboard()

        let expectedHistory = engine1.history
        #expect(expectedHistory.count == 2)

        // Simulate app restart with a fresh engine pointing at the same storage directory
        let adapter2 = FakeSystemAdapter()
        let engine2 = ClipCraftEngine(systemAdapter: adapter2, storageDirectory: storageDir)

        #expect(engine2.history == expectedHistory)

        // Verify concealed copy text never landed in any persisted file
        let persistedFiles = try FileManager.default.contentsOfDirectory(at: storageDir, includingPropertiesForKeys: nil)
        for fileURL in persistedFiles {
            if let raw = try? String(contentsOf: fileURL, encoding: .utf8) {
                #expect(!raw.contains("top-secret-password"))
            }
        }
    }

    @Test("History enforces the default 100-Clip limit by evicting the oldest Clips")
    func enforcesDefault100ClipLimitByEvictingOldest() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var tick = 0
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: {
                tick += 1
                return Date(timeIntervalSince1970: 1_700_000_000 + Double(tick))
            }
        )

        #expect(engine.settings.historyLimit == 100)

        for i in 1...105 {
            adapter.simulateCopy(plainText: "clip-\(i)")
            #expect(engine.pollPasteboard() == true)
        }

        #expect(engine.history.count == 100)
        #expect(engine.history.first?.plainText == "clip-105")
        #expect(engine.history.last?.plainText == "clip-6")
        #expect(!engine.history.contains { $0.plainText == "clip-1" })
        #expect(!engine.history.contains { $0.plainText == "clip-5" })

        // Verify persisted state on disk also reflects the 100-Clip bound
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)
    }

    @Test("Direct Paste writes Clip, yields focus, reactivates previous app, synthesizes Cmd+V, moves Clip to top, and suppresses echo")
    func directPasteSequencesAndSuppressesEcho() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        adapter.simulateCopy(plainText: "older clip")
        #expect(engine.pollPasteboard() == true)
        let olderID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_030)
        adapter.simulateCopy(plainText: "newer clip")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.map(\.plainText) == ["newer clip", "older clip"])

        // Opening Picker records the previously frontmost application
        engine.preparePickerPresentation()

        // Perform Direct Paste on the older Clip
        let pasteTime = Date(timeIntervalSince1970: 1_700_000_120)
        currentTime = pasteTime
        let outcome = engine.directPaste(
            clipID: olderID,
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        )

        let expectedClip = try #require(engine.history.first)
        #expect(outcome == .directPasted(clip: expectedClip, shouldDismissPicker: true))

        // Exact sequencing: capture frontmost app -> write pasteboard -> yield focus -> reactivate previous app -> synthesize Cmd+V
        #expect(adapter.events == [
            .captureFrontmostApplication,
            .writePlainText("older clip"),
            .custom("yieldPicker"),
            .activatePreviousApplication,
            .synthesizePaste
        ])

        // Selected Clip moved to top with updated timestamp and persisted to disk
        #expect(engine.history.map(\.plainText) == ["older clip", "newer clip"])
        #expect(engine.history[0].id == olderID)
        #expect(engine.history[0].capturedAt == pasteTime)
        #expect(adapter.readPasteboardSnapshot().plainText == "older clip")

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.history == engine.history)

        // Next pasteboard poll must suppress self-write echo (no recapture, no timestamp mutation)
        currentTime = Date(timeIntervalSince1970: 1_700_000_200)
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history[0].capturedAt == pasteTime)

        // Subsequent real copy from another app still captures normally
        adapter.simulateCopy(plainText: "fresh external copy")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.map(\.plainText) == ["fresh external copy", "older clip", "newer clip"])
    }

    @Test("Direct Paste yields focus for Cmd+V and restores Picker when closePickerAfterPaste is disabled")
    func directPasteRestoresPickerWhenCloseAfterPasteIsDisabled() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: false)
        )

        adapter.simulateCopy(plainText: "snippet A")
        #expect(engine.pollPasteboard() == true)
        let clipID = try #require(engine.history.first?.id)

        engine.preparePickerPresentation()
        let outcome = engine.directPaste(
            clipID: clipID,
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        )

        let updated = try #require(engine.history.first)
        #expect(outcome == .directPasted(clip: updated, shouldDismissPicker: false))
        #expect(adapter.events == [
            .captureFrontmostApplication,
            .writePlainText("snippet A"),
            .custom("yieldPicker"),
            .activatePreviousApplication,
            .synthesizePaste,
            .custom("restorePicker")
        ])
    }

    @Test("Copy Only writes Clip to pasteboard, suppresses echo, obeys closePickerAfterPaste, and does not synthesize Cmd+V")
    func copyOnlyWritesWithoutSynthesizingPaste() throws {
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

        adapter.simulateCopy(plainText: "first")
        engine.pollPasteboard()
        let firstID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_010)
        adapter.simulateCopy(plainText: "second")
        engine.pollPasteboard()

        let copyTime = Date(timeIntervalSince1970: 1_700_000_050)
        currentTime = copyTime
        let outcome = engine.copyOnly(clipID: firstID)

        let topClip = try #require(engine.history.first)
        #expect(outcome == .copiedOnly(clip: topClip, shouldDismissPicker: true))
        #expect(adapter.events == [.writePlainText("first")])
        #expect(adapter.readPasteboardSnapshot().plainText == "first")
        #expect(engine.history.map(\.plainText) == ["first", "second"])
        #expect(engine.history[0].capturedAt == copyTime)
        #expect(engine.pollPasteboard() == false)

        // When closePickerAfterPaste is disabled, Copy Only keeps the Picker open
        let adapterKeepOpen = FakeSystemAdapter()
        let keepOpenEngine = ClipCraftEngine(
            systemAdapter: adapterKeepOpen,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: false),
            now: { currentTime }
        )
        let secondID = try #require(keepOpenEngine.history.last?.id)
        let keepOpenOutcome = keepOpenEngine.copyOnly(clipID: secondID)

        let promotedSecond = try #require(keepOpenEngine.history.first)
        #expect(keepOpenOutcome == .copiedOnly(clip: promotedSecond, shouldDismissPicker: false))
        #expect(adapterKeepOpen.events == [.writePlainText("second")])
        #expect(keepOpenEngine.pollPasteboard() == false)
    }

    @Test("Direct Paste falls back to Copy Only with permission signal when Accessibility is not granted")
    func directPasteFallsBackToCopyOnlyWhenAccessibilityIsMissing() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        adapter.accessibilityTrusted = false
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        #expect(engine.isAccessibilityTrusted == false)

        adapter.simulateCopy(plainText: "needs accessibility")
        engine.pollPasteboard()
        let clipID = try #require(engine.history.first?.id)

        let outcome = engine.directPaste(
            clipID: clipID,
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        )

        let promoted = try #require(engine.history.first)
        #expect(outcome == .fellBackToCopyOnlyMissingAccessibility(clip: promoted, shouldDismissPicker: true))
        #expect(adapter.events == [.writePlainText("needs accessibility")])
        #expect(adapter.readPasteboardSnapshot().plainText == "needs accessibility")
        #expect(engine.pollPasteboard() == false)

        // Clicking the one-click permission action delegates to System Settings -> Accessibility
        engine.openAccessibilitySettings()
        #expect(adapter.events == [
            .writePlainText("needs accessibility"),
            .openAccessibilitySettings
        ])

        // Accessibility fallback also obeys closePickerAfterPaste = false
        let keepOpenAdapter = FakeSystemAdapter()
        keepOpenAdapter.accessibilityTrusted = false
        let keepOpenEngine = ClipCraftEngine(
            systemAdapter: keepOpenAdapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: false)
        )
        let persistedID = try #require(keepOpenEngine.history.first?.id)
        let keepOpenOutcome = keepOpenEngine.directPaste(clipID: persistedID)
        let keptClip = try #require(keepOpenEngine.history.first)
        #expect(keepOpenOutcome == .fellBackToCopyOnlyMissingAccessibility(clip: keptClip, shouldDismissPicker: false))
        #expect(keepOpenAdapter.events == [.writePlainText("needs accessibility")])
    }

    @Test("Direct Paste and Copy Only return nil with no side effects for an unknown Clip ID")
    func unknownClipIDIsANoOp() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        adapter.simulateCopy(plainText: "known")
        engine.pollPasteboard()

        #expect(engine.directPaste(clipID: UUID()) == nil)
        #expect(engine.copyOnly(clipID: UUID()) == nil)
        #expect(adapter.events.isEmpty)
        #expect(engine.history.map(\.plainText) == ["known"])
    }
}
