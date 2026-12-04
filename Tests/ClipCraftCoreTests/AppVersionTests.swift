import Foundation
import Testing
import ClipCraftCore

struct AppVersionTests {
    @Test("AppVersion formats the marketing version and build number as the Settings footer line")
    func formatsMarketingVersionAndBuildNumber() {
        let version = AppVersion(marketingVersion: "1.0.0", buildNumber: "1")
        #expect(version.displayString() == "ClipCraft 1.0.0 (1)")
    }

    @Test("AppVersion degrades cleanly when only one bundle value is available")
    func degradesWithPartialBundleMetadata() {
        let marketingOnly = AppVersion(marketingVersion: "1.0.0", buildNumber: nil)
        #expect(marketingOnly.displayString() == "ClipCraft 1.0.0")

        let buildOnly = AppVersion(marketingVersion: nil, buildNumber: "1")
        #expect(buildOnly.displayString() == "ClipCraft (1)")
    }

    @Test("AppVersion omits the footer outside a .app bundle or with blank and non-string metadata")
    func omitsFooterWithoutUsableMetadata() {
        #expect(AppVersion(marketingVersion: nil, buildNumber: nil).displayString() == nil)
        #expect(AppVersion(marketingVersion: "  ", buildNumber: "\n").displayString() == nil)
        #expect(AppVersion.from(infoDictionary: nil) == nil)
        #expect(AppVersion.from(infoDictionary: [:]) == nil)
        #expect(AppVersion.from(infoDictionary: ["CFBundleShortVersionString": 1]) == nil)
        #expect(AppVersion.from(infoDictionary: ["CFBundleVersion": NSNumber(value: 1)]) == nil)
    }

    @Test("AppVersion reads the bundle Info.plist keys and trims surrounding whitespace")
    func readsInfoPlistMetadata() {
        let infoDictionary: [String: Any] = [
            "CFBundleShortVersionString": " 1.0.0 ",
            "CFBundleVersion": "1\n",
        ]
        let version = AppVersion.from(infoDictionary: infoDictionary)

        #expect(version?.marketingVersion == "1.0.0")
        #expect(version?.buildNumber == "1")
        #expect(version?.displayString() == "ClipCraft 1.0.0 (1)")
    }
}
