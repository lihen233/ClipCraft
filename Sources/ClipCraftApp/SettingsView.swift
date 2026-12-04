import ClipCraftCore
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsViewModel {
    static let minHistoryLimit = 1
    static let historyLimitStep = 10

    var hotkey: HotkeyShortcut
    var isLaunchAtLoginEnabled: Bool
    var language: AppLanguage
    var strings: ClipCraftStrings
    var historyLimit: Int
    var historyLimitDraft: String
    var closePickerAfterPaste: Bool
    var exportFolderPath: String?
    var exportFolderDisplayPath: String
    var keepCopyWhenSending: Bool
    var revealInFinderAfterExport: Bool
    var isAccessibilityTrusted: Bool
    var hasLaunchAtLoginError: Bool = false
    let version: AppVersion?

    let shortcutRecorderState = ShortcutRecorderState()

    init(
        settings: ClipCraftSettings,
        exportFolderDisplayPath: String,
        isLaunchAtLoginEnabled: Bool,
        isAccessibilityTrusted: Bool
    ) {
        self.hotkey = settings.hotkey
        self.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        self.language = settings.language
        self.strings = ClipCraftStrings(preference: settings.language)
        self.historyLimit = settings.historyLimit
        self.historyLimitDraft = "\(settings.historyLimit)"
        self.closePickerAfterPaste = settings.closePickerAfterPaste
        self.exportFolderPath = settings.exportFolderPath
        self.exportFolderDisplayPath = exportFolderDisplayPath
        self.keepCopyWhenSending = settings.keepCopyWhenSending
        self.revealInFinderAfterExport = settings.revealInFinderAfterExport
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.version = AppVersion.current()
    }

    func syncSettings(_ settings: ClipCraftSettings, exportFolderDisplayPath: String) {
        hotkey = settings.hotkey
        language = settings.language
        strings = ClipCraftStrings(preference: settings.language)
        historyLimit = settings.historyLimit
        historyLimitDraft = "\(settings.historyLimit)"
        closePickerAfterPaste = settings.closePickerAfterPaste
        exportFolderPath = settings.exportFolderPath
        self.exportFolderDisplayPath = exportFolderDisplayPath
        keepCopyWhenSending = settings.keepCopyWhenSending
        revealInFinderAfterExport = settings.revealInFinderAfterExport
    }

    var isUsingDefaultExportFolder: Bool {
        exportFolderPath?.isEmpty ?? true
    }

    func refreshLiveStatus(
        isLaunchAtLoginEnabled: Bool,
        isAccessibilityTrusted: Bool
    ) {
        self.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        self.isAccessibilityTrusted = isAccessibilityTrusted
    }

    func clampedHistoryLimit(_ value: Int) -> Int {
        max(value, Self.minHistoryLimit)
    }

    func commitHistoryLimitDraft(apply: (Int) -> Void) {
        guard let resolved = resolvedHistoryLimitFromDraft() else {
            historyLimitDraft = "\(historyLimit)"
            return
        }
        historyLimitDraft = "\(resolved)"
        if resolved != historyLimit {
            historyLimit = resolved
            apply(resolved)
        }
    }

    func stepHistoryLimit(by delta: Int, apply: (Int) -> Void) {
        let base = resolvedHistoryLimitFromDraft() ?? historyLimit
        let (sum, overflow) = base.addingReportingOverflow(delta)
        let next: Int
        if overflow {
            next = delta > 0 ? Int.max : Self.minHistoryLimit
        } else {
            next = clampedHistoryLimit(sum)
        }
        historyLimitDraft = "\(next)"
        if next != historyLimit {
            historyLimit = next
            apply(next)
        }
    }

    private func resolvedHistoryLimitFromDraft() -> Int? {
        let trimmed = historyLimitDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed) else { return nil }
        return clampedHistoryLimit(parsed)
    }
}

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    let onToggleLaunchAtLogin: (Bool) -> Void
    let onUpdateLanguage: (AppLanguage) -> Void
    let onUpdateHistoryLimit: (Int) -> Void
    let onToggleClosePickerAfterPaste: (Bool) -> Void
    let onChooseExportFolder: () -> Void
    let onResetExportFolder: () -> Void
    let onToggleKeepCopyWhenSending: (Bool) -> Void
    let onToggleRevealInFinderAfterExport: (Bool) -> Void
    let onOpenAccessibilitySettings: () -> Void

    @FocusState private var isHistoryLimitFocused: Bool

    private var strings: ClipCraftStrings {
        viewModel.strings
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    // 1. Global Shortcut
                    LabeledContent(strings.string(.settingsGlobalShortcut)) {
                        ShortcutRecorderView(
                            shortcut: viewModel.hotkey,
                            strings: strings,
                            recorderState: viewModel.shortcutRecorderState
                        )
                    }

                    // 2. Launch at Login
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(
                            strings.string(.settingsLaunchAtLogin),
                            isOn: Binding(
                                get: { viewModel.isLaunchAtLoginEnabled },
                                set: { onToggleLaunchAtLogin($0) }
                            )
                        )

                        if viewModel.hasLaunchAtLoginError {
                            Text(strings.string(.settingsLaunchAtLoginError))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    // 3. Language
                    Picker(
                        strings.string(.settingsLanguage),
                        selection: Binding(
                            get: { viewModel.language },
                            set: { onUpdateLanguage($0) }
                        )
                    ) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName(in: strings))
                                .tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section {
                    // 4. History Capacity Limit
                    LabeledContent(strings.string(.settingsHistoryLimit)) {
                        HStack(spacing: 6) {
                            TextField("", text: $viewModel.historyLimitDraft)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 64)
                                .focused($isHistoryLimitFocused)
                                .onSubmit {
                                    viewModel.commitHistoryLimitDraft(apply: onUpdateHistoryLimit)
                                }

                            Stepper(
                                "",
                                onIncrement: {
                                    viewModel.stepHistoryLimit(
                                        by: SettingsViewModel.historyLimitStep,
                                        apply: onUpdateHistoryLimit
                                    )
                                },
                                onDecrement: {
                                    viewModel.stepHistoryLimit(
                                        by: -SettingsViewModel.historyLimitStep,
                                        apply: onUpdateHistoryLimit
                                    )
                                }
                            )
                            .labelsHidden()

                            Text(strings.string(.settingsHistoryLimitUnit))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 5. Close Picker After Paste
                    VStack(alignment: .leading, spacing: 3) {
                        Toggle(
                            strings.string(.settingsClosePickerAfterPaste),
                            isOn: Binding(
                                get: { viewModel.closePickerAfterPaste },
                                set: { onToggleClosePickerAfterPaste($0) }
                            )
                        )

                        Text(strings.string(.settingsClosePickerAfterPasteDescription))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section {
                    // 6. Export Folder
                    LabeledContent(strings.string(.settingsExportFolder)) {
                        HStack(spacing: 6) {
                            Text(viewModel.exportFolderDisplayPath)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 130, alignment: .trailing)

                            Button(strings.string(.settingsExportFolderChoose)) {
                                onChooseExportFolder()
                            }
                            .controlSize(.small)

                            if !viewModel.isUsingDefaultExportFolder {
                                Button(strings.string(.settingsExportFolderUseDownloads)) {
                                    onResetExportFolder()
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    // 7. Also Keep a Copy When Sending
                    VStack(alignment: .leading, spacing: 3) {
                        Toggle(
                            strings.string(.settingsKeepCopyWhenSending),
                            isOn: Binding(
                                get: { viewModel.keepCopyWhenSending },
                                set: { onToggleKeepCopyWhenSending($0) }
                            )
                        )

                        Text(strings.string(.settingsKeepCopyWhenSendingDescription))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // 8. Reveal in Finder After Export
                    Toggle(
                        strings.string(.settingsRevealInFinderAfterExport),
                        isOn: Binding(
                            get: { viewModel.revealInFinderAfterExport },
                            set: { onToggleRevealInFinderAfterExport($0) }
                        )
                    )
                }

                Section {
                    // 9. Live Accessibility Permission Status
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent(strings.string(.settingsAccessibilityPermission)) {
                            HStack(spacing: 5) {
                                Image(
                                    systemName: viewModel.isAccessibilityTrusted
                                        ? "checkmark.circle.fill"
                                        : "exclamationmark.triangle.fill"
                                )
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(viewModel.isAccessibilityTrusted ? Color.green : Color.orange)

                                Text(
                                    viewModel.isAccessibilityTrusted
                                        ? strings.string(.settingsAccessibilityGranted)
                                        : strings.string(.settingsAccessibilityNotGranted)
                                )
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(viewModel.isAccessibilityTrusted ? Color.primary : Color.orange)
                            }
                        }

                        if !viewModel.isAccessibilityTrusted {
                            HStack(alignment: .center, spacing: 8) {
                                Text(strings.string(.settingsAccessibilityDescription))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button(strings.string(.settingsOpenAccessibility)) {
                                    onOpenAccessibilitySettings()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if let versionFooterText = viewModel.version?.displayString() {
                Text(versionFooterText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: isHistoryLimitFocused) { _, focused in
            if focused {
                viewModel.shortcutRecorderState.stopRecording()
            } else {
                viewModel.commitHistoryLimitDraft(apply: onUpdateHistoryLimit)
            }
        }
    }
}
