import Foundation

private struct PersistedHistory: Codable {
    let version: Int
    let clips: [Clip]
}

final class HistoryStore {
    let storageDirectory: URL
    let historyURL: URL
    let settingsURL: URL
    let imagesDirectoryURL: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(storageDirectory: URL, fileManager: FileManager = .default) {
        self.storageDirectory = storageDirectory
        self.historyURL = storageDirectory.appendingPathComponent("history.json")
        self.settingsURL = storageDirectory.appendingPathComponent("settings.json")
        self.imagesDirectoryURL = storageDirectory.appendingPathComponent("images", isDirectory: true)
        self.fileManager = fileManager

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        self.decoder = decoder
    }

    func loadHistory() -> [Clip] {
        guard fileManager.fileExists(atPath: historyURL.path),
              let data = try? Data(contentsOf: historyURL),
              let persisted = try? decoder.decode(PersistedHistory.self, from: data) else {
            return []
        }
        return persisted.clips
    }

    func saveHistory(_ clips: [Clip]) {
        do {
            try ensureStorageDirectoryExists()
            let payload = PersistedHistory(version: 1, clips: clips)
            let data = try encoder.encode(payload)
            try data.write(to: historyURL, options: .atomic)
        } catch {
            // Persistence failure should not crash the clipboard monitor.
        }
    }

    func loadSettings() -> ClipCraftSettings? {
        guard fileManager.fileExists(atPath: settingsURL.path),
              let data = try? Data(contentsOf: settingsURL),
              let settings = try? decoder.decode(ClipCraftSettings.self, from: data) else {
            return nil
        }
        return settings
    }

    func saveSettings(_ settings: ClipCraftSettings) {
        do {
            try ensureStorageDirectoryExists()
            let data = try encoder.encode(settings)
            try data.write(to: settingsURL, options: .atomic)
        } catch {
            // Persistence failure should not crash the app.
        }
    }

    func saveImageFiles(
        pngData: Data,
        thumbnailData: Data,
        imageFileName: String,
        thumbnailFileName: String
    ) throws {
        try ensureImagesDirectoryExists()
        let imageURL = imagesDirectoryURL.appendingPathComponent(imageFileName)
        let thumbURL = imagesDirectoryURL.appendingPathComponent(thumbnailFileName)
        try pngData.write(to: imageURL, options: .atomic)
        try thumbnailData.write(to: thumbURL, options: .atomic)
    }

    func loadImageData(fileName: String) -> Data? {
        let url = imagesDirectoryURL.appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    func deleteImageFiles(for image: ImageClipData) {
        let imageURL = imagesDirectoryURL.appendingPathComponent(image.imageFileName)
        let thumbURL = imagesDirectoryURL.appendingPathComponent(image.thumbnailFileName)
        try? fileManager.removeItem(at: imageURL)
        try? fileManager.removeItem(at: thumbURL)
    }

    func deleteAllImageFiles() {
        guard fileManager.fileExists(atPath: imagesDirectoryURL.path),
              let contents = try? fileManager.contentsOfDirectory(
                  at: imagesDirectoryURL,
                  includingPropertiesForKeys: nil
              ) else {
            return
        }
        for fileURL in contents {
            try? fileManager.removeItem(at: fileURL)
        }
    }

    private func ensureStorageDirectoryExists() throws {
        if !fileManager.fileExists(atPath: storageDirectory.path) {
            try fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }
    }

    private func ensureImagesDirectoryExists() throws {
        try ensureStorageDirectoryExists()
        if !fileManager.fileExists(atPath: imagesDirectoryURL.path) {
            try fileManager.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
        }
    }
}
