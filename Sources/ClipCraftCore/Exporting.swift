import Foundation

/// Where an **Export** writes its .txt file.
public enum ExportLocation: Equatable, Sendable {
    case exportFolder
    case temporaryDirectory
}

public enum ExportClipError: Error, Equatable, Sendable {
    case clipNotFound
    case nonPlainTextClip
    case exportFolderUnresolved
    case exportFolderUnavailable(folderURL: URL)
    case writeFailed(folderURL: URL)
}

public struct SendAsFileOutcome: Equatable, Sendable {
    public let fileURL: URL
    public let didFallBackToCopyOnly: Bool

    public init(fileURL: URL, didFallBackToCopyOnly: Bool) {
        self.fileURL = fileURL
        self.didFallBackToCopyOnly = didFallBackToCopyOnly
    }
}

enum ExportFileNaming {
    private static let promptTokens: Set<Character> = ["$", "%", "❯", "#", ">"]
    private static let illegalCharacters = CharacterSet(charactersIn: "*?\"<>|")
    private static let slugGraphemeLimit = 30

    /// Derives the filename slug from the first non-empty line of the exported text.
    static func slug(for text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let firstLine = lines.first(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            return ""
        }

        var line = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = line.first, promptTokens.contains(first) {
            let remainder = line.dropFirst()
            if remainder.isEmpty {
                line = ""
            } else if remainder.first == " " {
                line = String(remainder).trimmingCharacters(in: .whitespaces)
            }
        }

        // Path and URL separators become separators, never deletion ($HOME/bin/run -> $HOME-bin-run).
        line = line
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")

        var slug = line.filter { character in
            !character.unicodeScalars.contains { scalar in
                scalar.properties.generalCategory == .control || illegalCharacters.contains(scalar)
            }
        }
        slug = slug.replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        // A whitespace run beside a separator (docker run --rm -it) must not leave a double dash.
        slug = slug.replacingOccurrences(of: "-{2,}", with: "-", options: .regularExpression)
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))

        var truncated = String(slug.prefix(slugGraphemeLimit))
        // A cut that lands on a separator must not leave a dangling - or . before .txt.
        while let last = truncated.last, last == "-" || last == "." {
            truncated.removeLast()
        }
        return truncated
    }

    /// Builds the timestamped base name (ClipCraft-yyyy-MM-dd-HHmmss-<slug>) in the local time zone.
    static func baseName(for text: String, date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"

        let stamp = formatter.string(from: date)
        let slug = slug(for: text)
        return slug.isEmpty ? "ClipCraft-\(stamp)" : "ClipCraft-\(stamp)-\(slug)"
    }

    /// Finds a free .txt name, appending -2, -3, … instead of overwriting.
    static func availableURL(in folder: URL, baseName: String) -> URL {
        var candidate = folder.appendingPathComponent("\(baseName).txt")
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            suffix += 1
            candidate = folder.appendingPathComponent("\(baseName)-\(suffix).txt")
        }
        return candidate
    }
}
