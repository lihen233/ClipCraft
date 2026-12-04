import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ClipCraftCore

struct SearchAndCleanupEngineTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftSearchCleanupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makePNGData(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) throws -> Data {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset] = red
            pixels[offset + 1] = green
            pixels[offset + 2] = blue
            pixels[offset + 3] = 255
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let cgImage: CGImage = try pixels.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo.rawValue
                  ),
                  let image = context.makeImage() else {
                throw TestError.failedToCreateImage
            }
            return image
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw TestError.failedToCreateImage
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw TestError.failedToCreateImage
        }
        return output as Data
    }

    @Test("Real-time search filters plain-text Clips by case-insensitive substring and restores full History when cleared")
    func filtersPlainTextClipsCaseInsensitively() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        adapter.simulateCopy(plainText: "https://developer.apple.com/documentation")
        engine.pollPasteboard()

        adapter.simulateCopy(plainText: "Swift Package Manager build script")
        engine.pollPasteboard()

        adapter.simulateCopy(plainText: "Daily standup notes: review SWIFT PR")
        engine.pollPasteboard()

        // Empty or whitespace-only query returns full History in recency order
        #expect(engine.filteredHistory(matching: "").map(\.plainText) == [
            "Daily standup notes: review SWIFT PR",
            "Swift Package Manager build script",
            "https://developer.apple.com/documentation"
        ])
        #expect(engine.filteredHistory(matching: "   \n\t ").count == 3)

        // Case-insensitive substring matching preserves History order
        let swiftMatches = engine.filteredHistory(matching: "swift")
        #expect(swiftMatches.map(\.plainText) == [
            "Daily standup notes: review SWIFT PR",
            "Swift Package Manager build script"
        ])

        let uppercaseMatches = engine.filteredHistory(matching: "APPLE.COM")
        #expect(uppercaseMatches.map(\.plainText) == [
            "https://developer.apple.com/documentation"
        ])

        // Query with surrounding whitespace still matches
        #expect(engine.filteredHistory(matching: "  standup  ").map(\.plainText) == [
            "Daily standup notes: review SWIFT PR"
        ])

        // Non-matching query returns empty list
        #expect(engine.filteredHistory(matching: "nonexistent-token").isEmpty)

        // Clearing query restores full History
        #expect(engine.filteredHistory(matching: "").count == 3)
    }

    @Test("Real-time search matches image Clips by image keywords and pixel dimensions without false text positives")
    func filtersImageClipsByKeywordsAndDimensions() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        let hdImage = try makePNGData(width: 1920, height: 1080, red: 20, green: 80, blue: 200)
        adapter.simulateCopy(pngData: hdImage)
        engine.pollPasteboard()
        let hdClipID = try #require(engine.history.first?.id)

        adapter.simulateCopy(plainText: "Release message for 1920 build")
        engine.pollPasteboard()
        let textClipID = try #require(engine.history.first?.id)

        let squareImage = try makePNGData(width: 640, height: 480, red: 220, green: 120, blue: 40)
        adapter.simulateCopy(pngData: squareImage)
        engine.pollPasteboard()
        let squareClipID = try #require(engine.history.first?.id)

        // Keyword queries match all image Clips in recency order
        #expect(engine.filteredHistory(matching: "image").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "IMAGE").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "图片").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "截图").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "img").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "png").map(\.id) == [squareClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "screenshot").map(\.id) == [squareClipID, hdClipID])

        // Dimension queries match matching image Clips (plus any text Clip containing those digits)
        #expect(engine.filteredHistory(matching: "1920").map(\.id) == [textClipID, hdClipID])
        #expect(engine.filteredHistory(matching: "1080").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "1920x1080").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "1920×1080").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "640x480").map(\.id) == [squareClipID])

        // Combined keyword + dimension tokens narrow down image Clips
        #expect(engine.filteredHistory(matching: "image 1920").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "图片 640").map(\.id) == [squareClipID])
        #expect(engine.filteredHistory(matching: "image 9999").isEmpty)

        // Plain-text substring that happens to appear inside the word "image" ("age") does not match image Clips
        #expect(engine.filteredHistory(matching: "age").map(\.id) == [textClipID])
    }

    @Test("Single-character ASCII queries and bare dimension separators do not falsely match image Clips")
    func rejectsSingleCharacterFalsePositivesOnImageClips() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        let hdImage = try makePNGData(width: 1920, height: 1080, red: 40, green: 120, blue: 200)
        adapter.simulateCopy(pngData: hdImage)
        engine.pollPasteboard()
        let hdClipID = try #require(engine.history.first?.id)

        adapter.simulateCopy(plainText: "import pixel export")
        engine.pollPasteboard()
        let textClipID = try #require(engine.history.first?.id)

        // Single-character ASCII tokens must not falsely match image Clips
        #expect(engine.filteredHistory(matching: "i").map(\.id) == [textClipID])
        #expect(engine.filteredHistory(matching: "p").map(\.id) == [textClipID])
        #expect(engine.filteredHistory(matching: "x").map(\.id) == [textClipID])
        #expect(engine.filteredHistory(matching: "×").isEmpty)
        #expect(engine.filteredHistory(matching: "s").isEmpty)

        // Multi-character ASCII keywords, CJK image keywords, and numeric dimensions still match image Clips
        #expect(engine.filteredHistory(matching: "img").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "image").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "png").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "图").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "图片").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "截图").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "1920").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "1920x1080").map(\.id) == [hdClipID])
        #expect(engine.filteredHistory(matching: "1920×1080").map(\.id) == [hdClipID])
    }

    @Test("Deleting a single Clip removes it from History, immediately deletes image and thumbnail files from disk, and persists")
    func deletesSingleClipAndRemovesImageFilesFromDisk() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        var historyNotifications: [[UUID]] = []
        engine.onHistoryChanged = { updated in
            historyNotifications.append(updated.map(\.id))
        }

        let firstImageData = try makePNGData(width: 320, height: 240, red: 10, green: 200, blue: 100)
        adapter.simulateCopy(pngData: firstImageData)
        engine.pollPasteboard()
        let firstImageClip = try #require(engine.history.first)
        let firstImageURL = try #require(engine.imageURL(for: firstImageClip))
        let firstThumbURL = try #require(engine.thumbnailURL(for: firstImageClip))

        adapter.simulateCopy(plainText: "keep this text")
        engine.pollPasteboard()
        let textClip = try #require(engine.history.first)

        let secondImageData = try makePNGData(width: 400, height: 300, red: 200, green: 50, blue: 50)
        adapter.simulateCopy(pngData: secondImageData)
        engine.pollPasteboard()
        let secondImageClip = try #require(engine.history.first)
        let secondImageURL = try #require(engine.imageURL(for: secondImageClip))
        let secondThumbURL = try #require(engine.thumbnailURL(for: secondImageClip))

        #expect(FileManager.default.fileExists(atPath: firstImageURL.path))
        #expect(FileManager.default.fileExists(atPath: firstThumbURL.path))
        #expect(FileManager.default.fileExists(atPath: secondImageURL.path))
        #expect(FileManager.default.fileExists(atPath: secondThumbURL.path))

        historyNotifications.removeAll()

        // Unknown Clip ID returns false with no side effects
        #expect(engine.deleteClip(id: UUID()) == false)
        #expect(engine.history.count == 3)
        #expect(historyNotifications.isEmpty)

        // Deleting an image Clip removes it from History and immediately deletes both original and thumbnail on disk
        #expect(engine.deleteClip(id: firstImageClip.id) == true)
        #expect(engine.history.map(\.id) == [secondImageClip.id, textClip.id])
        #expect(historyNotifications == [[secondImageClip.id, textClip.id]])
        #expect(!FileManager.default.fileExists(atPath: firstImageURL.path))
        #expect(!FileManager.default.fileExists(atPath: firstThumbURL.path))

        // Surviving image Clip's files remain intact
        #expect(FileManager.default.fileExists(atPath: secondImageURL.path))
        #expect(FileManager.default.fileExists(atPath: secondThumbURL.path))

        // Deleting a plain-text Clip removes it from History
        #expect(engine.deleteClip(id: textClip.id) == true)
        #expect(engine.history.map(\.id) == [secondImageClip.id])

        // Restart reload preserves the deletions
        let reloadedEngine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedEngine.history.map(\.id) == [secondImageClip.id])
    }

    @Test("Clearing History removes all Clips, deletes all stored image and thumbnail files from disk, and persists empty History")
    func clearsEntireHistoryAndDeletesAllImageFilesFromDisk() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        var historyNotificationCounts: [Int] = []
        engine.onHistoryChanged = { updated in
            historyNotificationCounts.append(updated.count)
        }

        adapter.simulateCopy(plainText: "first text clip")
        engine.pollPasteboard()

        let imageA = try makePNGData(width: 200, height: 150, red: 50, green: 100, blue: 220)
        adapter.simulateCopy(pngData: imageA)
        engine.pollPasteboard()
        let clipA = try #require(engine.history.first)
        let imageAURL = try #require(engine.imageURL(for: clipA))
        let thumbAURL = try #require(engine.thumbnailURL(for: clipA))

        let imageB = try makePNGData(width: 300, height: 200, red: 220, green: 100, blue: 50)
        adapter.simulateCopy(pngData: imageB)
        engine.pollPasteboard()
        let clipB = try #require(engine.history.first)
        let imageBURL = try #require(engine.imageURL(for: clipB))
        let thumbBURL = try #require(engine.thumbnailURL(for: clipB))

        let imagesDir = imageAURL.deletingLastPathComponent()
        let orphanFile = imagesDir.appendingPathComponent("orphan-temp.png")
        try Data([0x01, 0x02]).write(to: orphanFile)

        #expect(engine.history.count == 3)
        #expect(FileManager.default.fileExists(atPath: imageAURL.path))
        #expect(FileManager.default.fileExists(atPath: thumbAURL.path))
        #expect(FileManager.default.fileExists(atPath: imageBURL.path))
        #expect(FileManager.default.fileExists(atPath: thumbBURL.path))
        #expect(FileManager.default.fileExists(atPath: orphanFile.path))

        historyNotificationCounts.removeAll()

        engine.clearHistory()

        #expect(engine.history.isEmpty)
        #expect(engine.filteredHistory(matching: "").isEmpty)
        #expect(historyNotificationCounts == [0])
        #expect(!FileManager.default.fileExists(atPath: imageAURL.path))
        #expect(!FileManager.default.fileExists(atPath: thumbAURL.path))
        #expect(!FileManager.default.fileExists(atPath: imageBURL.path))
        #expect(!FileManager.default.fileExists(atPath: thumbBURL.path))
        #expect(!FileManager.default.fileExists(atPath: orphanFile.path))

        if FileManager.default.fileExists(atPath: imagesDir.path) {
            let remainingFiles = try FileManager.default.contentsOfDirectory(atPath: imagesDir.path)
            #expect(remainingFiles.isEmpty)
        }

        // Restart reload confirms empty History persists
        let reloadedEngine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedEngine.history.isEmpty)

        // New copies after clear continue to work normally
        adapter.simulateCopy(plainText: "fresh clip after clear")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.map(\.plainText) == ["fresh clip after clear"])
    }

    private enum TestError: Error {
        case failedToCreateImage
    }
}
