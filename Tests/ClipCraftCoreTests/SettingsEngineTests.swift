import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ClipCraftCore

struct SettingsEngineTests {
    private enum TestImageError: Error {
        case failedToCreateCGImage
        case failedToEncode
    }

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCraftSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makePNGData(width: Int = 16, height: Int = 16, red: UInt8, green: UInt8, blue: UInt8) throws -> Data {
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
            UTType.png.identifier as CFString,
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

    @Test("Toggling closePickerAfterPaste persists across restarts and immediately governs Direct Paste and Copy Only")
    func closePickerAfterPastePersistsAndAppliesImmediately() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        // Default is On (true)
        #expect(engine.settings.closePickerAfterPaste == true)

        adapter.simulateCopy(plainText: "first")
        engine.pollPasteboard()
        let clipID = try #require(engine.history.first?.id)

        var notifiedSettings: [ClipCraftSettings] = []
        engine.onSettingsChanged = { updated in
            notifiedSettings.append(updated)
        }

        // Turn Off -> Direct Paste and Copy Only should keep/restore Picker
        engine.setClosePickerAfterPaste(false)
        #expect(engine.settings.closePickerAfterPaste == false)
        #expect(notifiedSettings.last?.closePickerAfterPaste == false)

        let directOutcome = engine.directPaste(
            clipID: clipID,
            yieldPickerFocus: { adapter.recordEvent(.custom("yield")) },
            restorePickerFocus: { adapter.recordEvent(.custom("restore")) }
        )
        let promoted = try #require(engine.history.first)
        #expect(directOutcome == .directPasted(clip: promoted, shouldDismissPicker: false))
        #expect(adapter.events.contains(.custom("restore")))

        let copyOutcome = engine.copyOnly(clipID: clipID)
        let promotedAfterCopy = try #require(engine.history.first)
        #expect(copyOutcome == .copiedOnly(clip: promotedAfterCopy, shouldDismissPicker: false))

        // Reload fresh engine from the same directory -> preference persists as false
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.settings.closePickerAfterPaste == false)

        // Turn back On -> persists as true
        reloaded.setClosePickerAfterPaste(true)
        let reloadedAgain = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedAgain.settings.closePickerAfterPaste == true)
    }

    @Test("Updating global shortcut validates modifiers, notifies listeners, formats display string, and persists across restarts")
    func globalShortcutValidatesPersistsAndFormats() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        // Default shortcut is ⌘⇧V
        #expect(engine.settings.hotkey == .defaultShortcut)
        #expect(engine.settings.hotkey.displayString == "⌘⇧V")
        #expect(engine.settings.hotkey.isValid == true)

        var notifiedHotkeys: [HotkeyShortcut] = []
        engine.onSettingsChanged = { updated in
            notifiedHotkeys.append(updated.hotkey)
        }

        // Invalid shortcuts (bare key or Shift-only) are rejected without mutating state
        let bareKey = HotkeyShortcut(keyCode: 9, modifiers: 0)
        #expect(bareKey.isValid == false)
        #expect(engine.updateHotkey(bareKey) == false)

        let shiftOnly = HotkeyShortcut(keyCode: 9, modifiers: HotkeyShortcut.shiftModifierMask)
        #expect(shiftOnly.isValid == false)
        #expect(engine.updateHotkey(shiftOnly) == false)
        #expect(engine.settings.hotkey == .defaultShortcut)
        #expect(notifiedHotkeys.isEmpty)

        // Valid custom shortcut: ⌃⌥Space (keyCode 49)
        let customShortcut = HotkeyShortcut(
            keyCode: 49,
            modifiers: HotkeyShortcut.controlModifierMask | HotkeyShortcut.optionModifierMask
        )
        #expect(customShortcut.isValid == true)
        #expect(customShortcut.displayString == "⌃⌥Space")
        #expect(engine.updateHotkey(customShortcut) == true)
        #expect(engine.settings.hotkey == customShortcut)
        #expect(notifiedHotkeys == [customShortcut])

        // Persists across engine restarts
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.settings.hotkey == customShortcut)
        #expect(reloaded.settings.hotkey.displayString == "⌃⌥Space")
    }

    @Test("Lowering History capacity limit immediately trims oldest Clips, cleans up evicted image and thumbnail files, and persists across restarts")
    func loweringHistoryLimitTrimsHistoryAndCleansUpEvictedFiles() throws {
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

        // Capture 5 distinct real image Clips (oldest: index 1 ... newest: index 5)
        var capturedClipsInOrder: [Clip] = []
        for index in 1...5 {
            let png = try makePNGData(red: UInt8(index * 40), green: UInt8(255 - index * 30), blue: UInt8(index * 20))
            adapter.simulateCopy(pngData: png)
            #expect(engine.pollPasteboard() == true)
            let clip = try #require(engine.history.first)
            capturedClipsInOrder.append(clip)
        }
        // Newest first: clip 5, 4, 3, 2, 1
        #expect(engine.history.map(\.id) == capturedClipsInOrder.reversed().map(\.id))

        // Confirm real PNG + thumbnail files exist on disk for all 5 image Clips
        for clip in capturedClipsInOrder {
            let imageURL = try #require(engine.imageURL(for: clip))
            let thumbURL = try #require(engine.thumbnailURL(for: clip))
            #expect(FileManager.default.fileExists(atPath: imageURL.path))
            #expect(FileManager.default.fileExists(atPath: thumbURL.path))
        }

        var historyNotifications = 0
        engine.onHistoryChanged = { _ in historyNotifications += 1 }
        var settingsNotifications: [Int] = []
        engine.onSettingsChanged = { settingsNotifications.append($0.historyLimit) }

        // Lower limit from 100 to 2 -> immediately trims oldest 3 image Clips (indices 0, 1, 2)
        engine.updateHistoryLimit(2)

        #expect(engine.settings.historyLimit == 2)
        #expect(engine.history.map(\.id) == [capturedClipsInOrder[4].id, capturedClipsInOrder[3].id])
        #expect(historyNotifications == 1)
        #expect(settingsNotifications == [2])

        // Evicted image Clips' real PNG & thumbnail files must be deleted from disk
        for evictedClip in capturedClipsInOrder[0..<3] {
            let imageURL = try #require(engine.imageURL(for: evictedClip))
            let thumbURL = try #require(engine.thumbnailURL(for: evictedClip))
            #expect(!FileManager.default.fileExists(atPath: imageURL.path))
            #expect(!FileManager.default.fileExists(atPath: thumbURL.path))
        }

        // Retained image Clips' PNG & thumbnail files must remain intact on disk
        for retainedClip in capturedClipsInOrder[3..<5] {
            let imageURL = try #require(engine.imageURL(for: retainedClip))
            let thumbURL = try #require(engine.thumbnailURL(for: retainedClip))
            #expect(FileManager.default.fileExists(atPath: imageURL.path))
            #expect(FileManager.default.fileExists(atPath: thumbURL.path))
        }

        // Capturing a 6th clip evicts clip 4 and removes its real image & thumbnail files as well
        adapter.simulateCopy(plainText: "clip-6")
        #expect(engine.pollPasteboard() == true)
        let clip6 = try #require(engine.history.first)
        #expect(clip6.plainText == "clip-6")
        #expect(engine.history.map(\.id) == [clip6.id, capturedClipsInOrder[4].id])

        let clip4ImageURL = try #require(engine.imageURL(for: capturedClipsInOrder[3]))
        let clip4ThumbURL = try #require(engine.thumbnailURL(for: capturedClipsInOrder[3]))
        #expect(!FileManager.default.fileExists(atPath: clip4ImageURL.path))
        #expect(!FileManager.default.fileExists(atPath: clip4ThumbURL.path))

        // Reloading from disk persists the new capacity limit and trimmed History
        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.settings.historyLimit == 2)
        #expect(reloaded.history.map(\.id) == [clip6.id, capturedClipsInOrder[4].id])

        // Values below 1 clamp safely to 1 and delete the newly evicted image Clip's files
        reloaded.updateHistoryLimit(0)
        #expect(reloaded.settings.historyLimit == 1)
        #expect(reloaded.history.map(\.id) == [clip6.id])

        let clip5ImageURL = try #require(reloaded.imageURL(for: capturedClipsInOrder[4]))
        let clip5ThumbURL = try #require(reloaded.thumbnailURL(for: capturedClipsInOrder[4]))
        #expect(!FileManager.default.fileExists(atPath: clip5ImageURL.path))
        #expect(!FileManager.default.fileExists(atPath: clip5ThumbURL.path))
    }

    @Test("Launch at login and Accessibility permission delegate live state and actions through SystemAdapter")
    func launchAtLoginAndAccessibilityDelegateThroughSystemAdapter() throws {
        struct StubLaunchAtLoginError: Error, Equatable {}

        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let adapter = FakeSystemAdapter()
        adapter.launchAtLoginEnabled = false
        adapter.accessibilityTrusted = false
        let engine = ClipCraftEngine(systemAdapter: adapter, storageDirectory: storageDir)

        // Launch at login reflects live SystemAdapter state and delegates toggles
        #expect(engine.isLaunchAtLoginEnabled == false)
        let enabledResult = try engine.setLaunchAtLoginEnabled(true)
        #expect(enabledResult == true)
        #expect(engine.isLaunchAtLoginEnabled == true)
        #expect(adapter.events.contains(.setLaunchAtLogin(true)))

        // External change in System Settings is reflected live without restarting engine
        adapter.launchAtLoginEnabled = false
        #expect(engine.isLaunchAtLoginEnabled == false)

        // Registration error propagates without corrupting live state
        adapter.launchAtLoginError = StubLaunchAtLoginError()
        #expect(throws: StubLaunchAtLoginError.self) {
            try engine.setLaunchAtLoginEnabled(true)
        }
        #expect(engine.isLaunchAtLoginEnabled == false)
        adapter.launchAtLoginError = nil

        // Turning off delegates cleanly
        adapter.launchAtLoginEnabled = true
        let disabledResult = try engine.setLaunchAtLoginEnabled(false)
        #expect(disabledResult == false)
        #expect(engine.isLaunchAtLoginEnabled == false)
        #expect(adapter.events.contains(.setLaunchAtLogin(false)))

        // Live Accessibility permission status and one-click Settings jump
        #expect(engine.isAccessibilityTrusted == false)
        engine.openAccessibilitySettings()
        #expect(adapter.events.contains(.openAccessibilitySettings))

        // Live permission grant is reflected immediately
        adapter.accessibilityTrusted = true
        #expect(engine.isAccessibilityTrusted == true)
    }

    @Test("All persisted settings reload together across restarts without clobbering one another")
    func allSettingsPersistTogetherAcrossRestarts() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let engine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)

        let customModifiers = HotkeyShortcut.carbonModifiers(from: [.command, .option])
        let customHotkey = HotkeyShortcut(keyCode: 40, modifiers: customModifiers) // ⌥⌘K
        #expect(engine.updateHotkey(customHotkey) == true)
        engine.updateHistoryLimit(42)
        engine.setClosePickerAfterPaste(false)
        engine.updateLanguage(.zhHans)

        let reloaded = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloaded.settings.hotkey == customHotkey)
        #expect(reloaded.settings.hotkey.displayString == "⌥⌘K")
        #expect(reloaded.settings.hotkey.eventModifierFlags == [.command, .option])
        #expect(reloaded.settings.hotkey.menuKeyEquivalent == "k")
        #expect(reloaded.settings.historyLimit == 42)
        #expect(reloaded.settings.closePickerAfterPaste == false)
        #expect(reloaded.settings.language == .zhHans)
    }

    @Test("Language preference defaults to Follow System, notifies listeners, persists across restarts, and decodes legacy settings safely")
    func languagePreferencePersistsAndDecodesLegacySettings() throws {
        let storageDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: storageDir) }

        // Legacy settings.json without a "language" key must decode cleanly as .system
        let legacyJSON = """
        {"closePickerAfterPaste":false,"historyLimit":55,"hotkey":{"keyCode":9,"modifiers":768}}
        """
        let settingsURL = storageDir.appendingPathComponent("settings.json")
        try Data(legacyJSON.utf8).write(to: settingsURL)

        let engine = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(engine.settings.historyLimit == 55)
        #expect(engine.settings.closePickerAfterPaste == false)
        #expect(engine.settings.language == .system)

        var notifiedLanguages: [AppLanguage] = []
        engine.onSettingsChanged = { updated in
            notifiedLanguages.append(updated.language)
        }

        engine.updateLanguage(.zhHans)
        #expect(engine.settings.language == .zhHans)
        #expect(notifiedLanguages == [.zhHans])

        let reloadedZh = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedZh.settings.language == .zhHans)

        reloadedZh.updateLanguage(.en)
        let reloadedEn = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedEn.settings.language == .en)

        reloadedEn.updateLanguage(.system)
        let reloadedSystem = ClipCraftEngine(systemAdapter: FakeSystemAdapter(), storageDirectory: storageDir)
        #expect(reloadedSystem.settings.language == .system)
    }
}
