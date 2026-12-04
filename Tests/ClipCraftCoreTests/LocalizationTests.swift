import Foundation
import Testing
import ClipCraftCore

struct LocalizationTests {
    @Test("AppLanguage resolves Follow System preferences with zh* -> zh-Hans and non-Chinese fallback to en")
    func appLanguageResolution() {
        // Explicit overrides always win regardless of system preferred languages
        #expect(AppLanguage.en.resolved(preferredLanguages: ["zh-Hans-CN"]) == .en)
        #expect(AppLanguage.zhHans.resolved(preferredLanguages: ["en-US"]) == .zhHans)

        // Follow System respects preference priority
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hant-TW", "en-US"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh", "en"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["ja-JP", "zh-Hans-CN"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["en-US", "zh-Hans-CN"]) == .en)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["fr-FR", "de-DE"]) == .en)
        #expect(AppLanguage.system.resolved(preferredLanguages: []) == .en)
    }

    @Test("en.lproj and zh-Hans.lproj have 100% key parity, non-empty values, and matching format specifiers")
    func localizationTablesMaintainFullParity() throws {
        let enTable = ClipCraftStrings.localizedTable(for: .en)
        let zhTable = ClipCraftStrings.localizedTable(for: .zhHans)

        let expectedKeys = Set(ClipCraftStringKey.allCases.map(\.rawValue))
        let enKeys = Set(enTable.keys)
        let zhKeys = Set(zhTable.keys)

        #expect(enKeys == expectedKeys)
        #expect(zhKeys == expectedKeys)

        for key in ClipCraftStringKey.allCases {
            let enValue = try #require(enTable[key.rawValue])
            let zhValue = try #require(zhTable[key.rawValue])

            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!zhValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(extractFormatSpecifiers(from: enValue) == extractFormatSpecifiers(from: zhValue))
        }
    }

    @Test("ClipCraftStrings returns localized copy, fixed native language labels, and locale-bound formatting")
    func localizedStringsAndFormatters() {
        let en = ClipCraftStrings(language: .en)
        let zh = ClipCraftStrings(language: .zhHans)

        // Representative UI copy & glossary alignment
        #expect(en.string(.menuOpenPicker) == "Open Picker")
        #expect(zh.string(.menuOpenPicker) == "打开面板")
        #expect(en.string(.pickerFooterOptionClickKeycap) == "⌥Click")
        #expect(zh.string(.pickerFooterOptionClickKeycap) == "⌥点击")
        #expect(en.string(.settingsWindowTitle) == "ClipCraft Settings")
        #expect(zh.string(.settingsWindowTitle) == "ClipCraft 设置")

        // Language picker option labels: Follow System localized, explicit languages in native script
        #expect(AppLanguage.system.displayName(in: en) == "Follow System")
        #expect(AppLanguage.system.displayName(in: zh) == "跟随系统")
        #expect(AppLanguage.zhHans.displayName(in: en) == "简体中文")
        #expect(AppLanguage.zhHans.displayName(in: zh) == "简体中文")
        #expect(AppLanguage.en.displayName(in: en) == "English")
        #expect(AppLanguage.en.displayName(in: zh) == "English")

        // Count & image title formatting
        #expect(en.clipCount(1) == "1 Clip")
        #expect(en.clipCount(5) == "5 Clips")
        #expect(zh.clipCount(1) == "1 条")
        #expect(zh.clipCount(5) == "5 条")
        #expect(en.imageRowTitle(dimensions: "1200×800") == "Image · 1200×800")
        #expect(zh.imageRowTitle(dimensions: "1200×800") == "图片 · 1200×800")

        // Locale-bound relative timestamps
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(en.relativeTimestamp(for: now.addingTimeInterval(-10), relativeTo: now) == "Just now")
        #expect(zh.relativeTimestamp(for: now.addingTimeInterval(-10), relativeTo: now) == "刚刚")

        let twoMinutesAgo = now.addingTimeInterval(-120)
        let enRelative = en.relativeTimestamp(for: twoMinutesAgo, relativeTo: now)
        let zhRelative = zh.relativeTimestamp(for: twoMinutesAgo, relativeTo: now)
        #expect(enRelative.contains("2"))
        #expect(enRelative.contains("min") || enRelative.contains("m"))
        #expect(zhRelative.contains("2") && zhRelative.contains("分钟"))

        // Locale-bound byte size formatting
        let enBytes = en.formattedByteSize(512)
        let zhBytes = zh.formattedByteSize(512)
        #expect(enBytes.contains("512"))
        #expect(enBytes.lowercased().contains("byte"))
        #expect(zhBytes.contains("512") && zhBytes.contains("字节"))
    }

    private func extractFormatSpecifiers(from template: String) -> [String] {
        let pattern = #"%(?:\d+\$)?[@dDuUxXoOfeEgGcCsSpaAf]|%%"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(template.startIndex..<template.endIndex, in: template)
        return regex.matches(in: template, range: range).compactMap { match in
            guard let swiftRange = Range(match.range, in: template) else { return nil }
            let token = String(template[swiftRange])
            return token == "%%" ? nil : token
        }
    }
}
