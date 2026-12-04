import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ClipCraftCore

struct ImageClipEngineTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftImageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeImageData(
        width: Int,
        height: Int,
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        type: UTType
    ) throws -> Data {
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
                throw TestImageError.failedToCreateCGImage
            }
            return image
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            type.identifier as CFString,
            1,
            nil
        ) else {
            throw TestImageError.failedToEncode
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw TestImageError.failedToEncode
        }
        return output as Data
    }

    private func decodeImageDimensions(from url: URL) throws -> (width: Int, height: Int, typeIdentifier: String?) {
        let data = try Data(contentsOf: url)
        return try decodeImageDimensions(from: data)
    }

    private func decodeImageDimensions(from data: Data) throws -> (width: Int, height: Int, typeIdentifier: String?) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw TestImageError.failedToDecode
        }
        let typeIdentifier = CGImageSourceGetType(source) as String?
        return (cgImage.width, cgImage.height, typeIdentifier)
    }

    @Test("Copying a PNG or TIFF bitmap captures an image Clip with persisted PNG, thumbnail, and pixel dimensions")
    func capturesPNGAndTIFFBitmapsWithPersistedFilesAndDimensions() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        // 1. Copy PNG screenshot
        let pngData = try makeImageData(width: 640, height: 360, red: 30, green: 120, blue: 220, type: .png)
        adapter.simulateCopy(pngData: pngData)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 1)

        let pngClip = try #require(engine.history.first)
        #expect(pngClip.plainText == nil)
        #expect(pngClip.capturedAt == currentTime)
        let pngMeta = try #require(pngClip.image)
        #expect(pngMeta.pixelWidth == 640)
        #expect(pngMeta.pixelHeight == 360)
        #expect(pngMeta.dimensionsLabel == "640×360")
        #expect(pngMeta.byteSize == pngData.count)
        #expect(pngMeta.contentHash.count == 64)

        let originalURL = try #require(engine.imageURL(for: pngClip))
        let thumbnailURL = try #require(engine.thumbnailURL(for: pngClip))
        #expect(originalURL.path.contains("/images/"))
        #expect(thumbnailURL.path.contains("/images/"))
        #expect(FileManager.default.fileExists(atPath: originalURL.path))
        #expect(FileManager.default.fileExists(atPath: thumbnailURL.path))

        let decodedOriginal = try decodeImageDimensions(from: originalURL)
        #expect(decodedOriginal.width == 640)
        #expect(decodedOriginal.height == 360)
        #expect(decodedOriginal.typeIdentifier == UTType.png.identifier)

        let decodedThumb = try decodeImageDimensions(from: thumbnailURL)
        #expect(decodedThumb.width > 0 && decodedThumb.height > 0)
        #expect(max(decodedThumb.width, decodedThumb.height) <= 160)
        #expect(decodedThumb.typeIdentifier == UTType.png.identifier)

        // 2. Copy TIFF-only bitmap -> normalized to PNG on disk + thumbnail
        currentTime = Date(timeIntervalSince1970: 1_700_000_060)
        let tiffData = try makeImageData(width: 320, height: 200, red: 210, green: 60, blue: 40, type: .tiff)
        adapter.simulateCopy(tiffData: tiffData)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 2)

        let tiffClip = try #require(engine.history.first)
        let tiffMeta = try #require(tiffClip.image)
        #expect(tiffMeta.pixelWidth == 320)
        #expect(tiffMeta.pixelHeight == 200)
        #expect(tiffMeta.dimensionsLabel == "320×200")
        #expect(tiffMeta.byteSize > 0)

        let normalizedOriginalURL = try #require(engine.imageURL(for: tiffClip))
        let normalizedOriginal = try decodeImageDimensions(from: normalizedOriginalURL)
        #expect(normalizedOriginal.width == 320)
        #expect(normalizedOriginal.height == 200)
        #expect(normalizedOriginal.typeIdentifier == UTType.png.identifier)
    }

    @Test("Browser Copy Image carrying both bitmap data and a URL/text prioritizes capturing the image Clip")
    func prioritizesImageOverTextWhenBothPresent() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        let browserImage = try makeImageData(width: 480, height: 270, red: 50, green: 180, blue: 90, type: .png)
        adapter.simulateCopy(
            plainText: "https://example.com/assets/diagram.png",
            htmlData: Data("<img src=\"https://example.com/assets/diagram.png\">".utf8),
            pngData: browserImage
        )

        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 1)
        let clip = try #require(engine.history.first)
        #expect(clip.plainText == nil)
        let image = try #require(clip.image)
        #expect(image.pixelWidth == 480)
        #expect(image.pixelHeight == 270)
    }

    @Test("Finder file or folder copy carrying a fileURL and icon bitmap is ignored completely")
    func ignoresFinderFileAndFolderCopiesEvenWithIconBitmapAndFilename() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        let finderIconTIFF = try makeImageData(width: 64, height: 64, red: 120, green: 160, blue: 240, type: .tiff)
        adapter.simulateCopy(
            plainText: "QuarterlyReport.pdf",
            tiffData: finderIconTIFF,
            hasFileURL: true
        )

        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.isEmpty)

        // Concealed image copy is also ignored and leaves no files on disk
        adapter.simulateCopy(
            pngData: try makeImageData(width: 32, height: 32, red: 10, green: 10, blue: 10, type: .png),
            markers: [.concealed]
        )
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: storageDir, includingPropertiesForKeys: nil)
        #expect(files.isEmpty)
    }

    @Test("Images exceeding 20 MB are skipped cleanly without polluting History or disk")
    func skipsImagesExceeding20MBCap() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        // Create a payload exceeding 20 MiB (20 * 1024 * 1024 + 1 bytes)
        let smallPNG = try makeImageData(width: 16, height: 16, red: 1, green: 2, blue: 3, type: .png)
        var oversizedPNG = smallPNG
        oversizedPNG.append(Data(count: (20 * 1024 * 1024 + 1) - smallPNG.count))

        // Oversized PNG alongside a URL string must be skipped cleanly without falling back to text
        adapter.simulateCopy(
            plainText: "https://example.com/massive-image.png",
            pngData: oversizedPNG
        )
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.isEmpty)

        // Oversized TIFF alone must also be skipped cleanly
        let oversizedTIFF = Data(count: 20 * 1024 * 1024 + 1)
        adapter.simulateCopy(tiffData: oversizedTIFF)
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(at: storageDir, includingPropertiesForKeys: nil)
        #expect(files.isEmpty)

        // When pasteboard has both a valid <= 20 MB PNG and a huge > 20 MB TIFF (e.g. macOS Retina screenshot),
        // ClipCraft prefers the PNG and captures cleanly.
        adapter.simulateCopy(pngData: smallPNG, tiffData: oversizedTIFF)
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 1)
        #expect(engine.history.first?.image?.pixelWidth == 16)
    }

    @Test("Copying an identical image moves the existing image Clip to the top without duplicating disk files")
    func deduplicatesIdenticalImagesBySHA256WithoutDuplicatingDiskFiles() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        let imageA = try makeImageData(width: 120, height: 80, red: 200, green: 30, blue: 30, type: .png)
        let imageB = try makeImageData(width: 120, height: 80, red: 30, green: 30, blue: 200, type: .png)

        adapter.simulateCopy(pngData: imageA)
        #expect(engine.pollPasteboard() == true)
        let originalClipA = try #require(engine.history.first)

        currentTime = Date(timeIntervalSince1970: 1_700_000_010)
        adapter.simulateCopy(plainText: "between")
        #expect(engine.pollPasteboard() == true)

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(pngData: imageB)
        #expect(engine.pollPasteboard() == true)
        let clipB = try #require(engine.history.first)

        let imagesDir = storageDir.appendingPathComponent("images", isDirectory: true)
        let filesBeforeRecopy = Set(
            try FileManager.default.contentsOfDirectory(atPath: imagesDir.path)
        )
        #expect(filesBeforeRecopy.count == 4)

        // Re-copy identical image A
        let recopyTime = Date(timeIntervalSince1970: 1_700_000_100)
        currentTime = recopyTime
        adapter.simulateCopy(pngData: imageA)
        #expect(engine.pollPasteboard() == true)

        #expect(engine.history.count == 3)
        #expect(engine.history[0].id == originalClipA.id)
        #expect(engine.history[0].capturedAt == recopyTime)
        #expect(engine.history[0].image == originalClipA.image)
        #expect(engine.history[1].id == clipB.id)
        #expect(engine.history[2].plainText == "between")

        let filesAfterRecopy = Set(
            try FileManager.default.contentsOfDirectory(atPath: imagesDir.path)
        )
        #expect(filesAfterRecopy == filesBeforeRecopy)
    }

    @Test("Evicting image Clips deletes original and thumbnail files from disk, and restart reload restores surviving image Clips")
    func evictionDeletesImageFilesAndRestartReloadRestoresSurvivingImageClips() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var tick = 0
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(historyLimit: 2),
            now: {
                tick += 1
                return Date(timeIntervalSince1970: 1_700_000_000 + Double(tick))
            }
        )

        let image1 = try makeImageData(width: 200, height: 100, red: 255, green: 0, blue: 0, type: .png)
        let image2 = try makeImageData(width: 400, height: 300, red: 0, green: 255, blue: 0, type: .png)

        adapter.simulateCopy(pngData: image1)
        #expect(engine.pollPasteboard() == true)
        let clip1 = try #require(engine.history.first)
        let clip1OriginalURL = try #require(engine.imageURL(for: clip1))
        let clip1ThumbURL = try #require(engine.thumbnailURL(for: clip1))
        #expect(FileManager.default.fileExists(atPath: clip1OriginalURL.path))
        #expect(FileManager.default.fileExists(atPath: clip1ThumbURL.path))

        adapter.simulateCopy(pngData: image2)
        #expect(engine.pollPasteboard() == true)
        let clip2 = try #require(engine.history.first)
        let clip2OriginalURL = try #require(engine.imageURL(for: clip2))
        let clip2ThumbURL = try #require(engine.thumbnailURL(for: clip2))

        // Third copy pushes clip1 past historyLimit (2) -> clip1 files MUST be deleted from disk
        adapter.simulateCopy(plainText: "newest text clip")
        #expect(engine.pollPasteboard() == true)

        #expect(engine.history.count == 2)
        #expect(engine.history[0].plainText == "newest text clip")
        #expect(engine.history[1].id == clip2.id)

        #expect(!FileManager.default.fileExists(atPath: clip1OriginalURL.path))
        #expect(!FileManager.default.fileExists(atPath: clip1ThumbURL.path))
        #expect(FileManager.default.fileExists(atPath: clip2OriginalURL.path))
        #expect(FileManager.default.fileExists(atPath: clip2ThumbURL.path))

        // Restart reload restores surviving image Clip, pixel dimensions, and existing files on disk
        let reloaded = ClipCraftEngine(
            systemAdapter: FakeSystemAdapter(),
            storageDirectory: storageDir,
            settings: ClipCraftSettings(historyLimit: 2)
        )
        #expect(reloaded.history == engine.history)

        let reloadedImageClip = try #require(reloaded.history.last)
        #expect(reloadedImageClip.image?.dimensionsLabel == "400×300")
        let reloadedOrigURL = try #require(reloaded.imageURL(for: reloadedImageClip))
        let reloadedThumbURL = try #require(reloaded.thumbnailURL(for: reloadedImageClip))
        #expect(FileManager.default.fileExists(atPath: reloadedOrigURL.path))
        #expect(FileManager.default.fileExists(atPath: reloadedThumbURL.path))
    }

    @Test("Direct Paste on an image Clip writes PNG and TIFF data, synthesizes Cmd+V, promotes Clip, and suppresses echo")
    func directPasteOnImageClipWritesPNGAndTIFFAndSuppressesEcho() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            now: { currentTime }
        )

        let sourcePNG = try makeImageData(width: 240, height: 160, red: 40, green: 140, blue: 220, type: .png)
        adapter.simulateCopy(pngData: sourcePNG)
        #expect(engine.pollPasteboard() == true)
        let imageClipID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_020)
        adapter.simulateCopy(plainText: "newer text")
        #expect(engine.pollPasteboard() == true)
        #expect(engine.history.count == 2)

        engine.preparePickerPresentation()

        let pasteTime = Date(timeIntervalSince1970: 1_700_000_090)
        currentTime = pasteTime
        let outcome = engine.directPaste(
            clipID: imageClipID,
            yieldPickerFocus: { adapter.recordEvent(.custom("yieldPicker")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restorePicker")) }
        )

        let promoted = try #require(engine.history.first)
        #expect(promoted.id == imageClipID)
        #expect(promoted.capturedAt == pasteTime)
        #expect(outcome == .directPasted(clip: promoted, shouldDismissPicker: true))

        let snapshot = adapter.readPasteboardSnapshot()
        let writtenPNG = try #require(snapshot.pngData)
        let writtenTIFF = try #require(snapshot.tiffData)
        #expect(writtenPNG == sourcePNG)

        let decodedPNG = try decodeImageDimensions(from: writtenPNG)
        #expect(decodedPNG.width == 240)
        #expect(decodedPNG.height == 160)
        #expect(decodedPNG.typeIdentifier == UTType.png.identifier)

        let decodedTIFF = try decodeImageDimensions(from: writtenTIFF)
        #expect(decodedTIFF.width == 240)
        #expect(decodedTIFF.height == 160)
        #expect(decodedTIFF.typeIdentifier == UTType.tiff.identifier)

        #expect(adapter.events == [
            .captureFrontmostApplication,
            .writeImage(pngData: writtenPNG, tiffData: writtenTIFF),
            .custom("yieldPicker"),
            .activatePreviousApplication,
            .synthesizePaste
        ])

        // Next poll must suppress self-write echo
        currentTime = Date(timeIntervalSince1970: 1_700_000_150)
        #expect(engine.pollPasteboard() == false)
        #expect(engine.history.count == 2)
        #expect(engine.history[0].capturedAt == pasteTime)
    }

    @Test("Copy Only on an image Clip writes PNG and TIFF without synthesizing Cmd+V and suppresses echo")
    func copyOnlyOnImageClipWritesPNGAndTIFFWithoutSynthesizingPaste() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        var currentTime = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = ClipCraftEngine(
            systemAdapter: adapter,
            storageDirectory: storageDir,
            settings: ClipCraftSettings(closePickerAfterPaste: false),
            now: { currentTime }
        )

        let sourcePNG = try makeImageData(width: 180, height: 90, red: 200, green: 120, blue: 10, type: .png)
        adapter.simulateCopy(pngData: sourcePNG)
        #expect(engine.pollPasteboard() == true)
        let imageClipID = try #require(engine.history.first?.id)

        currentTime = Date(timeIntervalSince1970: 1_700_000_030)
        adapter.simulateCopy(plainText: "later text")
        #expect(engine.pollPasteboard() == true)

        let copyTime = Date(timeIntervalSince1970: 1_700_000_080)
        currentTime = copyTime
        let outcome = engine.copyOnly(clipID: imageClipID)

        let promoted = try #require(engine.history.first)
        #expect(promoted.id == imageClipID)
        #expect(promoted.capturedAt == copyTime)
        #expect(outcome == .copiedOnly(clip: promoted, shouldDismissPicker: false))

        let snapshot = adapter.readPasteboardSnapshot()
        let writtenPNG = try #require(snapshot.pngData)
        let writtenTIFF = try #require(snapshot.tiffData)
        #expect(writtenPNG == sourcePNG)
        #expect(try decodeImageDimensions(from: writtenTIFF).typeIdentifier == UTType.tiff.identifier)
        #expect(adapter.events == [.writeImage(pngData: writtenPNG, tiffData: writtenTIFF)])

        // Self-write echo is suppressed
        #expect(engine.pollPasteboard() == false)

        // Accessibility fallback on image Clip also writes PNG + TIFF and falls back cleanly
        adapter.clearEvents()
        adapter.accessibilityTrusted = false
        let fallbackOutcome = engine.directPaste(clipID: imageClipID)
        let afterFallback = try #require(engine.history.first)
        #expect(fallbackOutcome == .fellBackToCopyOnlyMissingAccessibility(clip: afterFallback, shouldDismissPicker: false))
        #expect(adapter.events.count == 1)
        if case .writeImage(let png, let tiff) = adapter.events[0] {
            #expect(png == sourcePNG)
            #expect(tiff != nil)
        } else {
            Issue.record("Expected writeImage event during Accessibility fallback")
        }
        #expect(engine.pollPasteboard() == false)
    }
}

private enum TestImageError: Error {
    case failedToCreateCGImage
    case failedToEncode
    case failedToDecode
}
