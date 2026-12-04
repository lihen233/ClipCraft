import Foundation

/// The application version shown in the Settings footer.
///
/// Values are read from the application bundle's `Info.plist`
/// (`CFBundleShortVersionString` and `CFBundleVersion`). When ClipCraft runs
/// outside a `.app` bundle — for example under `swift test` or `swift run` —
/// both keys are absent and the footer is omitted instead of showing a
/// placeholder version.
public struct AppVersion: Equatable, Sendable {
    private static let appName = "ClipCraft"
    private static let marketingVersionInfoKey = "CFBundleShortVersionString"
    private static let buildNumberInfoKey = "CFBundleVersion"

    public let marketingVersion: String?
    public let buildNumber: String?

    public init(marketingVersion: String?, buildNumber: String?) {
        self.marketingVersion = Self.normalized(marketingVersion)
        self.buildNumber = Self.normalized(buildNumber)
    }

    /// Formats `ClipCraft 1.0.0 (1)`, degrading to `ClipCraft 1.0.0`,
    /// `ClipCraft (1)`, or `nil` when no usable metadata exists.
    public func displayString() -> String? {
        switch (marketingVersion, buildNumber) {
        case let (marketingVersion?, buildNumber?):
            return "\(Self.appName) \(marketingVersion) (\(buildNumber))"
        case let (marketingVersion?, nil):
            return "\(Self.appName) \(marketingVersion)"
        case let (nil, buildNumber?):
            return "\(Self.appName) (\(buildNumber))"
        case (nil, nil):
            return nil
        }
    }

    public static func from(infoDictionary: [String: Any]?) -> AppVersion? {
        guard let infoDictionary else { return nil }
        let version = AppVersion(
            marketingVersion: infoDictionary[marketingVersionInfoKey] as? String,
            buildNumber: infoDictionary[buildNumberInfoKey] as? String
        )
        return version.isEmpty ? nil : version
    }

    public static func current() -> AppVersion? {
        from(infoDictionary: Bundle.main.infoDictionary)
    }

    private var isEmpty: Bool {
        marketingVersion == nil && buildNumber == nil
    }

    private static func normalized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
