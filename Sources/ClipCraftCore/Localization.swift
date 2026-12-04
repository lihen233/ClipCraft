import Foundation

public enum ResolvedLanguage: String, CaseIterable, Equatable, Sendable {
    case en = "en"
    case zhHans = "zh-Hans"

    public var lprojName: String { rawValue }

    public var locale: Locale {
        switch self {
        case .en:
            return Locale(identifier: "en")
        case .zhHans:
            return Locale(identifier: "zh_Hans")
        }
    }
}

extension AppLanguage {
    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .en:
            return .en
        case .zhHans:
            return .zhHans
        case .system:
            for identifier in preferredLanguages {
                let normalized = identifier.lowercased()
                if normalized == "zh" || normalized.hasPrefix("zh-") || normalized.hasPrefix("zh_") {
                    return .zhHans
                }
                if normalized == "en" || normalized.hasPrefix("en-") || normalized.hasPrefix("en_") {
                    return .en
                }
            }
            return .en
        }
    }

    public func displayName(in strings: ClipCraftStrings) -> String {
        switch self {
        case .system:
            return strings.string(.settingsLanguageFollowSystem)
        case .zhHans:
            return "简体中文"
        case .en:
            return "English"
        }
    }
}

public enum ClipCraftStringKey: String, CaseIterable, Sendable {
    // Menu bar
    case menuOpenPicker = "menu.open_picker"
    case menuAccessibilityNeeded = "menu.accessibility_needed"
    case menuAccessibilityNeededDescription = "menu.accessibility_needed_description"
    case menuSettings = "menu.settings"
    case menuClearHistory = "menu.clear_history"
    case menuQuit = "menu.quit"
    case statusTooltipAccessibilityNeeded = "status.tooltip.accessibility_needed"

    // Notices
    case noticeMergedDuplicate = "notice.merged_duplicate"
    case noticeCopiedMissingAccessibility = "notice.copied_missing_accessibility"
    case noticeOpenSettingsAction = "notice.open_settings_action"
    case noticeOpenSettingsHelp = "notice.open_settings_help"
    case noticeDismissHelp = "notice.dismiss_help"
    case noticeCopied = "notice.copied"

    // Picker
    case pickerSearchPlaceholder = "picker.search_placeholder"
    case pickerClearSearchHelp = "picker.clear_search_help"
    case pickerCancelEditHelp = "picker.cancel_edit_help"
    case pickerDismissHelp = "picker.dismiss_help"
    case pickerContextDirectPaste = "picker.context.direct_paste"
    case pickerContextCopyOnly = "picker.context.copy_only"
    case pickerContextEdit = "picker.context.edit"
    case pickerContextDelete = "picker.context.delete"
    case pickerEmptySearchTitle = "picker.empty_search.title"
    case pickerEmptySearchAction = "picker.empty_search.action"
    case pickerEmptyHistoryTitle = "picker.empty_history.title"
    case pickerEmptyHistorySubtitle = "picker.empty_history.subtitle"
    case pickerFooterCancel = "picker.footer.cancel"
    case pickerFooterSave = "picker.footer.save"
    case pickerFooterSaveAndPaste = "picker.footer.save_and_paste"
    case pickerFooterPaste = "picker.footer.paste"
    case pickerFooterCopy = "picker.footer.copy"
    case pickerFooterOptionClickKeycap = "picker.footer.option_click_keycap"
    case pickerFooterEdit = "picker.footer.edit"
    case pickerFooterDelete = "picker.footer.delete"
    case pickerClipCountSingular = "picker.clip_count.singular"
    case pickerClipCountPlural = "picker.clip_count.plural"

    // Clip Row & Inline Editor
    case rowActivateHelp = "row.activate_help"
    case rowEditHelp = "row.edit_help"
    case rowDeleteHelp = "row.delete_help"
    case rowImageTitleFormat = "row.image_title_format"
    case rowTimestampJustNow = "row.timestamp.just_now"
    case editorCancel = "editor.cancel"
    case editorCancelHelp = "editor.cancel_help"
    case editorSave = "editor.save"
    case editorSaveHelp = "editor.save_help"
    case editorSaveAndPaste = "editor.save_and_paste"
    case editorSaveAndPasteHelp = "editor.save_and_paste_help"

    // Settings
    case settingsWindowTitle = "settings.window_title"
    case settingsGlobalShortcut = "settings.global_shortcut"
    case settingsLaunchAtLogin = "settings.launch_at_login"
    case settingsLaunchAtLoginError = "settings.launch_at_login_error"
    case settingsLanguage = "settings.language"
    case settingsLanguageFollowSystem = "settings.language.follow_system"
    case settingsHistoryLimit = "settings.history_limit"
    case settingsHistoryLimitUnit = "settings.history_limit_unit"
    case settingsClosePickerAfterPaste = "settings.close_picker_after_paste"
    case settingsClosePickerAfterPasteDescription = "settings.close_picker_after_paste_description"
    case settingsAccessibilityPermission = "settings.accessibility_permission"
    case settingsAccessibilityGranted = "settings.accessibility_granted"
    case settingsAccessibilityNotGranted = "settings.accessibility_not_granted"
    case settingsAccessibilityDescription = "settings.accessibility_description"
    case settingsOpenAccessibility = "settings.open_accessibility"

    // Export
    case noticeSavedFileFormat = "notice.saved_file_format"
    case noticeSentAsFile = "notice.sent_as_file"
    case noticeFileReadyMissingAccessibility = "notice.file_ready_missing_accessibility"
    case pickerContextSendAsFile = "picker.context.send_as_file"
    case pickerContextSaveAsTXT = "picker.context.save_as_txt"
    case settingsExportFolder = "settings.export_folder"
    case settingsExportFolderChoose = "settings.export_folder_choose"
    case settingsExportFolderUseDownloads = "settings.export_folder_use_downloads"
    case settingsKeepCopyWhenSending = "settings.keep_copy_when_sending"
    case settingsKeepCopyWhenSendingDescription = "settings.keep_copy_when_sending_description"
    case settingsRevealInFinderAfterExport = "settings.reveal_in_finder_after_export"
    case exportErrorClipNotFound = "export.error.clip_not_found"
    case exportErrorNonPlainText = "export.error.non_plain_text"
    case exportErrorFolderUnresolved = "export.error.folder_unresolved"
    case exportErrorFolderUnavailableFormat = "export.error.folder_unavailable_format"
    case exportErrorWriteFailedFormat = "export.error.write_failed_format"

    // Shortcut Recorder
    case shortcutValidationHint = "shortcut.validation_hint"
    case shortcutTypePrompt = "shortcut.type_prompt"
    case shortcutRecordingHelp = "shortcut.recording_help"
    case shortcutIdleHelp = "shortcut.idle_help"
}

public struct ClipCraftStrings: Equatable, Sendable {
    private static let resourceBundleName = "ClipCraft_ClipCraftCore.bundle"

    public let language: ResolvedLanguage

    public init(language: ResolvedLanguage) {
        self.language = language
    }

    public init(
        preference: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) {
        self.language = preference.resolved(preferredLanguages: preferredLanguages)
    }

    public var locale: Locale {
        language.locale
    }

    public func string(_ key: ClipCraftStringKey) -> String {
        let sentinel = "\u{0000}__MISSING__"
        let candidates: [ResolvedLanguage] = language == .en ? [.en] : [language, .en]
        for candidate in candidates {
            guard let localizedBundle = Self.lprojBundle(for: candidate) else { continue }
            let value = localizedBundle.localizedString(forKey: key.rawValue, value: sentinel, table: nil)
            if value != sentinel {
                return value
            }
        }
        return key.rawValue
    }

    public func clipCount(_ count: Int) -> String {
        let format = string(count == 1 ? .pickerClipCountSingular : .pickerClipCountPlural)
        return String(format: format, locale: locale, count)
    }

    public func imageRowTitle(dimensions: String) -> String {
        let format = string(.rowImageTitleFormat)
        return String(format: format, locale: locale, dimensions)
    }

    public func relativeTimestamp(for date: Date, relativeTo now: Date = Date()) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 45 {
            return string(.rowTimestampJustNow)
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }

    public func formattedByteSize(_ byteSize: Int) -> String {
        ByteCountFormatStyle(style: .file)
            .locale(locale)
            .format(Int64(byteSize))
    }

    public func savedFile(_ fileName: String) -> String {
        String(format: string(.noticeSavedFileFormat), locale: locale, fileName)
    }

    public func exportFailure(_ error: ExportClipError) -> String {
        switch error {
        case .clipNotFound:
            return string(.exportErrorClipNotFound)
        case .nonPlainTextClip:
            return string(.exportErrorNonPlainText)
        case .exportFolderUnresolved:
            return string(.exportErrorFolderUnresolved)
        case .exportFolderUnavailable(let folderURL):
            return String(
                format: string(.exportErrorFolderUnavailableFormat),
                locale: locale,
                Self.displayPath(folderURL)
            )
        case .writeFailed(let folderURL):
            return String(
                format: string(.exportErrorWriteFailedFormat),
                locale: locale,
                Self.displayPath(folderURL)
            )
        }
    }

    /// Abbreviates a path with the user's home directory as ~ for display in copy and settings.
    public static func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }

    public static func localizedTable(for language: ResolvedLanguage) -> [String: String] {
        guard let url = lprojBundle(for: language)?.url(forResource: "Localizable", withExtension: "strings"),
              let dictionary = NSDictionary(contentsOf: url) as? [String: String] else {
            return [:]
        }
        return dictionary
    }

    private static func resourceBundle() -> Bundle {
        if let mainResourceURL = Bundle.main.resourceURL {
            let bundledURL = mainResourceURL.appendingPathComponent(resourceBundleName)
            if let bundle = Bundle(url: bundledURL) {
                return bundle
            }
            if Bundle.main.path(forResource: ResolvedLanguage.en.lprojName, ofType: "lproj") != nil {
                return Bundle.main
            }
        }
        return Bundle.module
    }

    private static func lprojBundle(for language: ResolvedLanguage) -> Bundle? {
        let container = resourceBundle()
        guard let resourceURL = container.resourceURL,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: resourceURL.path) else {
            return nil
        }
        // SwiftPM lowercases localization directory names when it builds the resource
        // bundle (zh-Hans.lproj becomes zh-hans.lproj), and Bundle lookups are
        // case-sensitive, so resolve the directory by name case-insensitively.
        let expectedName = "\(language.lprojName).lproj"
        guard let directoryName = entries.first(where: {
            $0.caseInsensitiveCompare(expectedName) == .orderedSame
        }) else {
            return nil
        }
        return Bundle(path: resourceURL.appendingPathComponent(directoryName).path)
    }
}
