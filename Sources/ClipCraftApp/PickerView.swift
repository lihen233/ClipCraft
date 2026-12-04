import AppKit
import ClipCraftCore
import SwiftUI

struct PickerView: View {
    @Bindable var viewModel: PickerViewModel
    let actions: PickerActions
    let onFocusSearch: () -> Void
    let onDismiss: () -> Void

    private var strings: ClipCraftStrings {
        viewModel.strings
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            subtleDivider
            historyList
            if let notice = viewModel.notice {
                subtleDivider
                NoticePillContent(
                    notice: notice,
                    strings: strings,
                    onAction: actions.onOpenAccessibilitySettings,
                    onDismiss: actions.onDismissNotice
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .transition(.opacity)
            }
            subtleDivider
            footerBar
        }
        .animation(
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                ? nil
                : .easeOut(duration: 0.14),
            value: viewModel.notice
        )
        .animation(
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                ? nil
                : .easeOut(duration: 0.14),
            value: viewModel.editingClipID
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: PanelLayoutSupport.floatingPanelCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            PickerSearchField(
                text: viewModel.searchQuery,
                placeholder: strings.string(.pickerSearchPlaceholder),
                onTextChange: { updated in
                    viewModel.setSearchQuery(updated)
                },
                onFieldReady: { field in
                    viewModel.searchTextField = field
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 19)

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.resetSearch()
                    onFocusSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(strings.string(.pickerClearSearchHelp))
            }

            Button(action: {
                if viewModel.isEditing {
                    viewModel.cancelEditing()
                    onFocusSearch()
                } else {
                    onDismiss()
                }
            }) {
                KeycapBadge(label: "Esc")
            }
            .buttonStyle(.plain)
            .help(viewModel.isEditing ? strings.string(.pickerCancelEditHelp) : strings.string(.pickerDismissHelp))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var historyList: some View {
        if viewModel.visibleClips.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(viewModel.visibleClips.enumerated()), id: \.element.id) { index, clip in
                            let isRowEditing = viewModel.editingClipID == clip.id
                            ClipRowView(
                                clip: clip,
                                index: index,
                                state: ClipRowState(
                                    isSelected: index == viewModel.selectedIndex,
                                    isHovered: viewModel.hoveredClipID == clip.id,
                                    isDeleteHovered: viewModel.hoveredDeleteClipID == clip.id,
                                    isEditButtonHovered: viewModel.hoveredEditButtonClipID == clip.id,
                                    isEditing: isRowEditing,
                                    canSaveEdit: viewModel.canSaveEdit,
                                    thumbnailURL: viewModel.thumbnailURL(for: clip),
                                    fallbackImageURL: viewModel.imageURL(for: clip)
                                ),
                                strings: strings,
                                editDraft: $viewModel.editDraft,
                                actions: makeRowActions(for: clip, index: index, isRowEditing: isRowEditing)
                            )
                            .id(clip.id)
                            .onHover { hovering in
                                viewModel.hoveredClipID = hovering
                                    ? clip.id
                                    : (viewModel.hoveredClipID == clip.id ? nil : viewModel.hoveredClipID)
                            }
                            .contextMenu {
                                Button(strings.string(.pickerContextDirectPaste)) {
                                    viewModel.cancelEditing()
                                    viewModel.selectedIndex = index
                                    actions.onDirectPaste(clip)
                                }
                                Button(strings.string(.pickerContextCopyOnly)) {
                                    viewModel.cancelEditing()
                                    viewModel.selectedIndex = index
                                    actions.onCopyOnly(clip)
                                }
                                if clip.isEditable {
                                    Button(strings.string(.pickerContextEdit)) {
                                        viewModel.beginEditing(clip: clip)
                                    }
                                    Button(strings.string(.pickerContextSendAsFile)) {
                                        viewModel.cancelEditing()
                                        viewModel.selectedIndex = index
                                        actions.onSendAsFile(clip)
                                    }
                                    Button(strings.string(.pickerContextSaveAsTXT)) {
                                        viewModel.cancelEditing()
                                        viewModel.selectedIndex = index
                                        actions.onExport(clip)
                                    }
                                }
                                Divider()
                                Button(strings.string(.pickerContextDelete), role: .destructive) {
                                    actions.onDelete(clip)
                                }
                            }
                        }
                    }
                    .padding(6)
                }
                .onChange(of: viewModel.selectedIndex) { _, _ in
                    guard let selectedID = viewModel.selectedClip?.id else { return }
                    scrollToClip(selectedID, using: proxy)
                }
                .onChange(of: viewModel.editingClipID) { _, newEditingID in
                    guard let newEditingID else { return }
                    scrollToClip(newEditingID, using: proxy)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            if viewModel.isSearching {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tertiary)
                Text(strings.string(.pickerEmptySearchTitle))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Button(strings.string(.pickerEmptySearchAction)) {
                    viewModel.resetSearch()
                    onFocusSearch()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
            } else {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tertiary)
                Text(strings.string(.pickerEmptyHistoryTitle))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(strings.string(.pickerEmptyHistorySubtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func makeRowActions(for clip: Clip, index: Int, isRowEditing: Bool) -> ClipRowActions {
        ClipRowActions(
            onActivate: {
                guard !isRowEditing else { return }
                viewModel.cancelEditing()
                viewModel.selectedIndex = index
                let modifiers = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
                if modifiers.contains(.option) {
                    actions.onCopyOnly(clip)
                } else {
                    actions.onDirectPaste(clip)
                }
            },
            onDelete: {
                actions.onDelete(clip)
            },
            onDeleteHoverChanged: { hovering in
                viewModel.hoveredDeleteClipID = hovering
                    ? clip.id
                    : (viewModel.hoveredDeleteClipID == clip.id ? nil : viewModel.hoveredDeleteClipID)
            },
            onEditButtonHoverChanged: { hovering in
                viewModel.hoveredEditButtonClipID = hovering
                    ? clip.id
                    : (viewModel.hoveredEditButtonClipID == clip.id ? nil : viewModel.hoveredEditButtonClipID)
            },
            onStartEdit: {
                viewModel.hoveredEditButtonClipID = nil
                viewModel.beginEditing(clip: clip)
            },
            onCancelEdit: {
                viewModel.cancelEditing()
                onFocusSearch()
            },
            onSaveEdit: {
                guard viewModel.canSaveEdit else { return }
                actions.onSaveEdit(clip.id, viewModel.editDraft)
            },
            onSaveEditAndDirectPaste: {
                guard viewModel.canSaveEdit else { return }
                actions.onSaveEditAndDirectPaste(clip.id, viewModel.editDraft)
            }
        )
    }

    private func scrollToClip(_ clipID: UUID, using proxy: ScrollViewProxy) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            proxy.scrollTo(clipID, anchor: .center)
        } else {
            withAnimation(.easeOut(duration: 0.12)) {
                proxy.scrollTo(clipID, anchor: .center)
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 6) {
            if viewModel.isEditing {
                HStack(spacing: 4) {
                    KeycapBadge(label: "Esc")
                    Text(strings.string(.pickerFooterCancel))
                }

                HStack(spacing: 4) {
                    KeycapBadge(label: "⌘↵")
                    Text(strings.string(.pickerFooterSave))
                }

                HStack(spacing: 4) {
                    KeycapBadge(label: "⇧⌘↵")
                    Text(strings.string(.pickerFooterSaveAndPaste))
                }
            } else {
                HStack(spacing: 3) {
                    KeycapBadge(label: "↵")
                    Text(strings.string(.pickerFooterPaste))
                }

                HStack(spacing: 3) {
                    KeycapBadge(label: strings.string(.pickerFooterOptionClickKeycap))
                    Text(strings.string(.pickerFooterCopy))
                }

                HStack(spacing: 3) {
                    KeycapBadge(label: "⌘E")
                    Text(strings.string(.pickerFooterEdit))
                }

                HStack(spacing: 3) {
                    KeycapBadge(label: "⌘⌫")
                    Text(strings.string(.pickerFooterDelete))
                }
            }

            Spacer(minLength: 4)

            Text(strings.clipCount(viewModel.visibleClips.count))
                .monospacedDigit()
        }
        .font(.system(size: 11, weight: .regular))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Color.primary.opacity(0.03))
    }

    private var subtleDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.5)
    }
}
