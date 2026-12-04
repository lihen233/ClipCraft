import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ClipCraftCore

struct ExportEngineTests {
    private func makeTempDirectory(prefix: String = "ClipCraftExportTests") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeFixedExportDate() throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 23, minute: 4, second: 8))
        )
    }

    @Test("Export settings default to Downloads, keep-a-copy on, and reveal off, and persist across restarts")
    func exportSettingsDefaultsAndPersistence() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let engine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)

        let downloads = try #require(
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        )
        #expect(engine.settings.exportFolderPath == nil)
        #expect(engine.settings.keepCopyWhenSending == true)
        #expect(engine.settings.revealInFinderAfterExport == false)
        #expect(try #require(engine.exportFolderURL).standardizedFileURL == downloads.standardizedFileURL)
        #expect(engine.isUsingDefaultExportFolder == true)

        let customFolder = try makeTempDirectory(prefix: "ClipCraftCustomExport")
        defer { try? FileManager.default.removeItem(at: customFolder) }

        engine.setExportFolder(customFolder.path)
        engine.setKeepCopyWhenSending(false)
        engine.setRevealInFinderAfterExport(true)
        #expect(engine.settings.exportFolderPath == customFolder.path)
        #expect(try #require(engine.exportFolderURL).standardizedFileURL == customFolder.standardizedFileURL)
        #expect(engine.isUsingDefaultExportFolder == false)

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.settings.exportFolderPath == customFolder.path)
        #expect(reloaded.settings.keepCopyWhenSending == false)
        #expect(reloaded.settings.revealInFinderAfterExport == true)
        #expect(try #require(reloaded.exportFolderURL).standardizedFileURL == customFolder.standardizedFileURL)

        reloaded.setExportFolder(nil)
        let resetEngine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(resetEngine.settings.exportFolderPath == nil)
        #expect(try #require(resetEngine.exportFolderURL).standardizedFileURL == downloads.standardizedFileURL)
        #expect(resetEngine.isUsingDefaultExportFolder == true)
    }

    @Test("A settings.json written before Export settings existed decodes with Downloads, keep-a-copy on, and reveal off")
    func legacySettingsDecodeExportDefaults() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let legacyJSON = """
        {"closePickerAfterPaste":false,"historyLimit":55,"hotkey":{"keyCode":9,"modifiers":768}}
        """
        let settingsURL = storageDir.appendingPathComponent("settings.json")
        try Data(legacyJSON.utf8).write(to: settingsURL)

        let engine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(engine.settings.historyLimit == 55)
        #expect(engine.settings.exportFolderPath == nil)
        #expect(engine.settings.keepCopyWhenSending == true)
        #expect(engine.settings.revealInFinderAfterExport == false)
        #expect(engine.isUsingDefaultExportFolder == true)

        let downloads = try #require(
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        )
        #expect(try #require(engine.exportFolderURL).standardizedFileURL == downloads.standardizedFileURL)
    }


    // MARK: - Export file writing

    @Test("Export writes the Clip text byte-for-byte as UTF-8 without BOM, preserving CRLF and trailing newlines")
    func exportWritesVerbatimUTF8() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftVerbatimExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        let multiMegabyteBody = String(repeating: "several megabytes of text\n", count: 150_000)
        let bodies: [String] = [
            "docker ps -a\nkubectl get pods\n",
            "no trailing newline",
            "with trailing newline\n",
            "crlf first\r\ncrlf second\r\n",
            "emoji 👩‍💻 CJK 中文 ✨",
            multiMegabyteBody
        ]

        for body in bodies {
            adapter.simulateCopy(plainText: body)
            #expect(engine.pollPasteboard() == true)
            let clip = try #require(engine.history.first)

            let url = try engine.exportClipAsTextFile(clipID: clip.id).get()
            #expect(url.pathExtension == "txt")

            let data = try Data(contentsOf: url)
            #expect(data == Data(body.utf8))
            #expect(!data.starts(with: [0xEF, 0xBB, 0xBF]))
            #expect(String(data: data, encoding: .utf8) == body)
            #expect(data.count == body.utf8.count)
        }
    }

    @Test("Export filenames use local POSIX time and strip exactly one leading shell prompt token")
    func exportFilenamesStripPromptSlug() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftSlugExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let fixedDate = try makeFixedExportDate()

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { fixedDate }
        )
        engine.setExportFolder(exportDir.path)

        let cases: [(text: String, expectedSlug: String?)] = [
            ("$ docker ps -a", "docker-ps-a"),
            ("❯ terraform plan", "terraform-plan"),
            ("# Deploy steps", "Deploy-steps"),
            ("> quoted line", "quoted-line"),
            ("$", nil),
            ("% make build", "make-build"),
            ("$HOME/bin/run", "$HOME-bin-run"),
            ("docker run --rm -it", "docker-run-rm-it"),
            ("    padded first line   ", "padded-first-line"),
            ("line one\n$ not the first line", "line-one"),
            ("one line without newline", "one-line-without-newline")
        ]

        for (text, expectedSlug) in cases {
            adapter.simulateCopy(plainText: text)
            #expect(engine.pollPasteboard() == true)
            let clip = try #require(engine.history.first)
            let url = try engine.exportClipAsTextFile(clipID: clip.id).get()

            let expectedName = expectedSlug.map { "ClipCraft-2026-12-02-230408-\($0).txt" }
                ?? "ClipCraft-2026-12-02-230408.txt"
            #expect(url.lastPathComponent == expectedName, "unexpected filename for \(text.debugDescription)")
        }
    }

    @Test("Long slugs are truncated to 30 grapheme clusters and illegal filename characters are removed")
    func exportSlugTruncatesAndSanitizes() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftTruncateExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let fixedDate = try makeFixedExportDate()

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { fixedDate }
        )
        engine.setExportFolder(exportDir.path)

        let longAscii = String(repeating: "abcdefghij", count: 5)
        adapter.simulateCopy(plainText: longAscii)
        #expect(engine.pollPasteboard() == true)
        let asciiClip = try #require(engine.history.first)
        let asciiURL = try engine.exportClipAsTextFile(clipID: asciiClip.id).get()
        #expect(asciiURL.lastPathComponent == "ClipCraft-2026-12-02-230408-abcdefghijabcdefghijabcdefghij.txt")

        let illegalText = "a:b*c?d\"e<f>g|h\\i/j"
        adapter.simulateCopy(plainText: illegalText)
        #expect(engine.pollPasteboard() == true)
        let illegalClip = try #require(engine.history.first)
        let illegalURL = try engine.exportClipAsTextFile(clipID: illegalClip.id).get()
        #expect(illegalURL.lastPathComponent == "ClipCraft-2026-12-02-230408-a-bcdefgh-i-j.txt")

        let emojiLine = String(repeating: "👩‍💻", count: 35)
        adapter.simulateCopy(plainText: emojiLine)
        #expect(engine.pollPasteboard() == true)
        let emojiClip = try #require(engine.history.first)
        let emojiURL = try engine.exportClipAsTextFile(clipID: emojiClip.id).get()
        #expect(emojiURL.lastPathComponent == "ClipCraft-2026-12-02-230408-" + String(repeating: "👩‍💻", count: 30) + ".txt")

        // A 30-grapheme cut that lands on a hyphen must be trimmed from the tail.
        let cutOnDash = String(repeating: "a", count: 29) + " b"
        adapter.simulateCopy(plainText: cutOnDash)
        #expect(engine.pollPasteboard() == true)
        let cutOnDashClip = try #require(engine.history.first)
        let cutOnDashURL = try engine.exportClipAsTextFile(clipID: cutOnDashClip.id).get()
        #expect(
            cutOnDashURL.lastPathComponent
                == "ClipCraft-2026-12-02-230408-" + String(repeating: "a", count: 29) + ".txt"
        )

        // A URL first line must not leave a dangling separator before .txt after truncation.
        let curlLine = "curl -sSL https://example.com/api/x.json"
        adapter.simulateCopy(plainText: curlLine)
        #expect(engine.pollPasteboard() == true)
        let curlClip = try #require(engine.history.first)
        let curlURL = try engine.exportClipAsTextFile(clipID: curlClip.id).get()
        #expect(curlURL.lastPathComponent == "ClipCraft-2026-12-02-230408-curl-sSL-https-example.com-api.txt")
        #expect(!curlURL.lastPathComponent.hasSuffix("..txt"))
        #expect(!curlURL.lastPathComponent.hasSuffix("-.txt"))
    }

    @Test("Two exports within the same second produce two distinct files and never overwrite the first")
    func exportCollisionSuffixesWithoutOverwriting() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftCollisionExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let fixedDate = try makeFixedExportDate()

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { fixedDate }
        )
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "collision body")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)

        let firstURL = try engine.exportClipAsTextFile(clipID: clip.id).get()
        let secondURL = try engine.exportClipAsTextFile(clipID: clip.id).get()

        #expect(firstURL != secondURL)
        #expect(firstURL.lastPathComponent == "ClipCraft-2026-12-02-230408-collision-body.txt")
        #expect(secondURL.lastPathComponent == "ClipCraft-2026-12-02-230408-collision-body-2.txt")
        #expect(FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: secondURL.path))
        #expect(try String(contentsOf: firstURL, encoding: .utf8) == "collision body")
        #expect(try String(contentsOf: secondURL, encoding: .utf8) == "collision body")

        let thirdURL = try engine.exportClipAsTextFile(clipID: clip.id).get()
        #expect(thirdURL.lastPathComponent == "ClipCraft-2026-12-02-230408-collision-body-3.txt")
    }

    @Test("Image Clips return the non-plain-text error and unknown Clip IDs return not-found without writing files")
    func exportRejectsImageAndUnknownClips() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftRejectExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(pngData: try makeSamplePNGData())
        #expect(engine.pollPasteboard() == true)
        let imageClip = try #require(engine.history.first)
        #expect(imageClip.isEditable == false)

        #expect(engine.exportClipAsTextFile(clipID: imageClip.id) == .failure(.nonPlainTextClip))
        #expect(engine.exportClipAsTextFile(clipID: UUID()) == .failure(.clipNotFound))
        #expect(try FileManager.default.contentsOfDirectory(atPath: exportDir.path).isEmpty)
    }

    @Test("A missing or non-directory Export folder returns an error carrying the folder path and leaves no partial file")
    func exportFolderFailuresCarryPathAndLeaveNoPartialFile() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        adapter.simulateCopy(plainText: "unwritable body")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)

        let missingFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftMissingExport-\(UUID().uuidString)", isDirectory: true)
        engine.setExportFolder(missingFolder.path)
        let missingResult = engine.exportClipAsTextFile(clipID: clip.id)
        guard case .failure(.exportFolderUnavailable(let missingURL)) = missingResult else {
            Issue.record("expected exportFolderUnavailable, got \(missingResult)")
            return
        }
        #expect(missingURL.path == missingFolder.path)
        #expect(!FileManager.default.fileExists(atPath: missingFolder.path))

        let notADirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftFileAsFolder-\(UUID().uuidString)", isDirectory: false)
        try Data("not a folder".utf8).write(to: notADirectory)
        defer { try? FileManager.default.removeItem(at: notADirectory) }
        engine.setExportFolder(notADirectory.path)
        guard case .failure(.exportFolderUnavailable(let notDirectoryURL)) = engine.exportClipAsTextFile(clipID: clip.id) else {
            Issue.record("expected exportFolderUnavailable for a file path")
            return
        }
        #expect(notDirectoryURL.path == notADirectory.path)
        #expect(try Data(contentsOf: notADirectory) == Data("not a folder".utf8))

        let unwritableFolder = try makeTempDirectory(prefix: "ClipCraftReadOnlyExport")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unwritableFolder.path)
            try? FileManager.default.removeItem(at: unwritableFolder)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: unwritableFolder.path)
        engine.setExportFolder(unwritableFolder.path)
        guard case .failure(.writeFailed(let unwritableURL)) = engine.exportClipAsTextFile(clipID: clip.id) else {
            Issue.record("expected writeFailed for an unwritable folder")
            return
        }
        #expect(unwritableURL.path == unwritableFolder.path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: unwritableFolder.path).isEmpty)
    }

    @Test("Save as TXT writes into the Export folder, never touches the pasteboard, and reveals exactly once when enabled")
    func saveAsTXTDelegatesRevealAndLeavesPasteboardAlone() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftSaveExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "save me")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)
        adapter.clearEvents()

        engine.setRevealInFinderAfterExport(false)
        let noRevealURL = try engine.saveClipAsTXT(clipID: clip.id).get()
        #expect(FileManager.default.fileExists(atPath: noRevealURL.path))
        #expect(adapter.events.isEmpty)

        engine.setRevealInFinderAfterExport(true)
        let revealURL = try engine.saveClipAsTXT(clipID: clip.id).get()
        #expect(revealURL != noRevealURL)
        #expect(adapter.events == [.revealInFinder(revealURL)])
        #expect(adapter.readPasteboardSnapshot().plainText == "save me")
        #expect(adapter.pasteboardChangeCount() == 1)
    }

    @Test("Export never reorders History, creates a Clip, or deletes one")
    func exportDoesNotMutateHistory() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftHistoryExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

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
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "older")
        #expect(engine.pollPasteboard() == true)
        adapter.simulateCopy(plainText: "newer")
        #expect(engine.pollPasteboard() == true)
        let before = engine.history
        #expect(before.count == 2)

        var historyNotifications = 0
        engine.onHistoryChanged = { _ in historyNotifications += 1 }

        let olderClip = try #require(before.last)
        _ = try engine.exportClipAsTextFile(clipID: olderClip.id).get()
        _ = try engine.saveClipAsTXT(clipID: olderClip.id).get()

        #expect(engine.history == before)
        #expect(engine.history.map(\.plainText) == ["newer", "older"])
        #expect(historyNotifications == 0)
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

    // MARK: - Send as File

    @Test("Send as File writes only the file URL, hands focus back once, synthesizes one Cmd+V, and suppresses recapture")
    func sendAsFileSequencesThroughAdapter() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftSendExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "send me to the agent")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)
        engine.preparePickerPresentation()

        let outcome = try engine.sendClipAsFile(
            clipID: clip.id,
            yieldPickerFocus: {
                adapter.recordEvent(.custom("yield"))
            },
            restorePickerFocus: {
                adapter.recordEvent(.custom("restore"))
            }
        ).get()

        #expect(outcome.didFallBackToCopyOnly == false)
        #expect(outcome.fileURL.deletingLastPathComponent().standardizedFileURL == exportDir.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: outcome.fileURL.path))
        #expect(try String(contentsOf: outcome.fileURL, encoding: .utf8) == "send me to the agent")

        #expect(adapter.events.filter { $0 == .custom("yield") }.count == 1)
        #expect(adapter.events.filter { $0 == .custom("restore") }.count == 1)
        #expect(adapter.events == [
            .captureFrontmostApplication,
            .writeFileURL(outcome.fileURL),
            .custom("yield"),
            .activatePreviousApplication,
            .synthesizePaste,
            .custom("restore")
        ])

        let fileURLWrites = adapter.events.filter {
            if case .writeFileURL = $0 { return true }
            return false
        }
        let plainTextWrites = adapter.events.filter {
            if case .writePlainText = $0 { return true }
            return false
        }
        let imageWrites = adapter.events.filter {
            if case .writeImage = $0 { return true }
            return false
        }
        #expect(fileURLWrites.count == 1)
        #expect(plainTextWrites.isEmpty)
        #expect(imageWrites.isEmpty)

        // Only a file URL is on the pasteboard: no plain-text sibling that receivers would paste as a path.
        let snapshot = adapter.readPasteboardSnapshot()
        #expect(snapshot.hasFileURL)
        #expect(snapshot.plainText == nil)
        #expect(snapshot.rtfData == nil)
        #expect(snapshot.htmlData == nil)
        #expect(snapshot.pngData == nil)
        #expect(snapshot.tiffData == nil)

        // The tracked change count swallowed the write so it is not recaptured as a new Clip.
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history == [clip])
        #expect(engine.history.count == 1)

        // The monitor still sees later external copies normally.
        adapter.simulateCopy(plainText: "next copy")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.first?.plainText == "next copy")
    }

    @Test("The keep-a-copy preference chooses the Export folder or the temporary directory for Send as File")
    func sendAsFileLocationFollowsKeepCopyPreference() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftKeepCopyExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "keep a copy body")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)

        engine.setKeepCopyWhenSending(true)
        let kept = try engine.sendClipAsFile(clipID: clip.id).get()
        #expect(kept.fileURL.deletingLastPathComponent().standardizedFileURL == exportDir.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: kept.fileURL.path))

        engine.setKeepCopyWhenSending(false)
        let discarded = try engine.sendClipAsFile(clipID: clip.id).get()
        let temporaryDirectory = FileManager.default.temporaryDirectory.standardizedFileURL
        #expect(discarded.fileURL.deletingLastPathComponent().standardizedFileURL == temporaryDirectory)
        #expect(FileManager.default.fileExists(atPath: discarded.fileURL.path))
        #expect(discarded.fileURL != kept.fileURL)
        #expect(try String(contentsOf: discarded.fileURL, encoding: .utf8) == "keep a copy body")
        #expect(try FileManager.default.contentsOfDirectory(atPath: exportDir.path).count == 1)
        try? FileManager.default.removeItem(at: discarded.fileURL)
    }

    @Test("A failed Send as File aborts before touching the pasteboard or synthesizing Cmd+V")
    func sendAsFileFailureLeavesPasteboardUntouched() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        adapter.simulateCopy(plainText: "cannot be sent")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)
        adapter.clearEvents()
        let changeCountBeforeSend = adapter.pasteboardChangeCount()

        let missingFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftSendMissing-\(UUID().uuidString)", isDirectory: true)
        engine.setExportFolder(missingFolder.path)

        let result = engine.sendClipAsFile(
            clipID: clip.id,
            yieldPickerFocus: { adapter.recordEvent(.custom("yield")) }
        )
        guard case .failure(.exportFolderUnavailable(let folderURL)) = result else {
            Issue.record("expected exportFolderUnavailable, got \(result)")
            return
        }
        #expect(folderURL.path == missingFolder.path)
        #expect(adapter.events.isEmpty)
        #expect(adapter.pasteboardChangeCount() == changeCountBeforeSend)
        #expect(adapter.readPasteboardSnapshot().hasFileURL == false)
        #expect(adapter.readPasteboardSnapshot().plainText == "cannot be sent")
    }

    @Test("Send as File without Accessibility leaves the file URL on the clipboard without synthesizing Cmd+V")
    func sendAsFileFallsBackWhenAccessibilityIsMissing() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftSendNoAXExport")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        adapter.accessibilityTrusted = false
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "send without permission")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)
        adapter.clearEvents()

        let outcome = try engine.sendClipAsFile(clipID: clip.id).get()
        #expect(outcome.didFallBackToCopyOnly == true)
        #expect(adapter.events == [.writeFileURL(outcome.fileURL)])
        #expect(adapter.readPasteboardSnapshot().hasFileURL)
        #expect(adapter.readPasteboardSnapshot().plainText == nil)
        #expect(engine.pollPasteboard() == false)
    }


    @Test("Send as File advances the tracked change count so a same-count snapshot is not recaptured")
    func sendAsFileAdvancesTrackedChangeCount() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let exportDir = try makeTempDirectory(prefix: "ClipCraftSendChangeCount")
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)
        engine.setExportFolder(exportDir.path)

        adapter.simulateCopy(plainText: "change count body")
        #expect(engine.pollPasteboard() == true)
        let clip = try #require(engine.history.first)

        _ = try engine.sendClipAsFile(clipID: clip.id).get()
        let countAfterSend = adapter.pasteboardChangeCount()

        // Same change count, different contents: only an advanced tracked count keeps this out of History.
        adapter.replaceSnapshotForTesting(
            PasteboardSnapshot(changeCount: countAfterSend, plainText: "not a recapture")
        )
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.count == 1)
        #expect(engine.history.first?.plainText == "change count body")
    }
}
