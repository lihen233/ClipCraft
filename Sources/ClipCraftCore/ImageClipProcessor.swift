import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ProcessedImage {
    let pngData: Data
    let thumbnailData: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let byteSize: Int
    let contentHash: String
}

enum ImageProcessingResult {
    case captured(ProcessedImage)
    case skippedOversized
    case invalid
}

enum ImageClipProcessor {
    static let maxThumbnailPixelSize = 160

    static func process(
        pngData: Data?,
        tiffData: Data?,
        maxByteSize: Int
    ) -> ImageProcessingResult {
        let candidate: Data
        let isPNGCandidate: Bool

        if let pngData {
            candidate = pngData
            isPNGCandidate = true
        } else if let tiffData {
            candidate = tiffData
            isPNGCandidate = false
        } else {
            return .invalid
        }

        if candidate.count > maxByteSize {
            return .skippedOversized
        }
        guard !candidate.isEmpty else {
            return .invalid
        }

        guard let source = CGImageSourceCreateWithData(candidate as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return .invalid
        }

        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else {
            return .invalid
        }

        let sourceType = CGImageSourceGetType(source) as String?
        let normalizedPNG: Data
        if isPNGCandidate && sourceType == UTType.png.identifier {
            normalizedPNG = candidate
        } else if let encoded = encode(cgImage: cgImage, type: .png) {
            normalizedPNG = encoded
        } else {
            return .invalid
        }

        if normalizedPNG.count > maxByteSize {
            return .skippedOversized
        }

        let thumbnailData = makeThumbnailPNG(from: source, fallbackImage: cgImage) ?? normalizedPNG
        let contentHash = sha256Hex(of: normalizedPNG)

        return .captured(
            ProcessedImage(
                pngData: normalizedPNG,
                thumbnailData: thumbnailData,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                byteSize: normalizedPNG.count,
                contentHash: contentHash
            )
        )
    }

    static func makeTIFFData(fromPNG pngData: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return encode(cgImage: cgImage, type: .tiff)
    }

    private static func makeThumbnailPNG(from source: CGImageSource, fallbackImage: CGImage) -> Data? {
        let maxDimension = min(max(fallbackImage.width, fallbackImage.height), maxThumbnailPixelSize)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxDimension),
            kCGImageSourceShouldCacheImmediately: true
        ]
        let thumbImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? fallbackImage
        return encode(cgImage: thumbImage, type: .png)
    }

    private static func encode(cgImage: CGImage, type: UTType) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            type.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return output as Data
    }

    private static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
