import AppKit
import ClipCraftCore
import SwiftUI

@MainActor
final class ThumbnailImageCache {
    static let shared = ThumbnailImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 200
    }

    func image(at url: URL?, fallback fallbackURL: URL?) -> NSImage? {
        for candidate in [url, fallbackURL].compactMap({ $0 }) {
            let key = candidate.path as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            if let loaded = NSImage(contentsOf: candidate) {
                cache.setObject(loaded, forKey: key)
                return loaded
            }
        }
        return nil
    }

    func removeImages(at urls: [URL?]) {
        for url in urls.compactMap({ $0 }) {
            cache.removeObject(forKey: url.path as NSString)
        }
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

struct ClipRowState {
    let isSelected: Bool
    let isHovered: Bool
    let isDeleteHovered: Bool
    let isEditButtonHovered: Bool
    let isEditing: Bool
    let canSaveEdit: Bool
    let thumbnailURL: URL?
    let fallbackImageURL: URL?
}

struct ClipRowActions {
    let onActivate: () -> Void
    let onDelete: () -> Void
    let onDeleteHoverChanged: (Bool) -> Void
    let onEditButtonHoverChanged: (Bool) -> Void
    let onStartEdit: () -> Void
    let onCancelEdit: () -> Void
    let onSaveEdit: () -> Void
    let onSaveEditAndDirectPaste: () -> Void
}

struct ClipRowView: View {
    let clip: Clip
    let index: Int
    let state: ClipRowState
    let strings: ClipCraftStrings
    @Binding var editDraft: String
    let actions: ClipRowActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                rowContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !state.isEditing else { return }
                        actions.onActivate()
                    }
                    .help(state.isEditing ? "" : strings.string(.rowActivateHelp))

                HStack(spacing: 4) {
                    if !state.isEditing && (state.isHovered || state.isSelected) {
                        if clip.isEditable {
                            RowActionIconButton(
                                systemName: "pencil",
                                helpText: strings.string(.rowEditHelp),
                                isHovered: state.isEditButtonHovered,
                                onHoverChanged: actions.onEditButtonHoverChanged,
                                action: actions.onStartEdit
                            )
                        }

                        RowActionIconButton(
                            systemName: "trash",
                            helpText: strings.string(.rowDeleteHelp),
                            isHovered: state.isDeleteHovered,
                            isDestructive: true,
                            onHoverChanged: actions.onDeleteHoverChanged,
                            action: actions.onDelete
                        )
                    }

                    if index < 9 && !state.isEditing {
                        KeycapBadge(label: "⌘\(index + 1)")
                            .onTapGesture {
                                actions.onActivate()
                            }
                    }
                }
            }

            if state.isEditing {
                InlineClipEditorView(
                    draft: $editDraft,
                    canSave: state.canSaveEdit,
                    strings: strings,
                    onCancel: actions.onCancelEdit,
                    onSave: actions.onSaveEdit,
                    onSaveAndDirectPaste: actions.onSaveEditAndDirectPaste
                )
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(rowBackground)
        .overlay(rowBorder)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private var rowContent: some View {
        switch clip.content {
        case .plainText(let text):
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)

                Text(relativeTimestamp)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
            }

        case .image(let imageData):
            HStack(alignment: .center, spacing: 10) {
                ClipThumbnailView(
                    thumbnailURL: state.thumbnailURL,
                    fallbackImageURL: state.fallbackImageURL
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.imageRowTitle(dimensions: imageData.dimensionsLabel))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text("\(strings.formattedByteSize(imageData.byteSize)) · \(relativeTimestamp)")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var relativeTimestamp: String {
        strings.relativeTimestamp(for: clip.capturedAt)
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                (state.isSelected || state.isEditing)
                    ? Color.accentColor.opacity(0.20)
                    : (state.isHovered ? Color.primary.opacity(0.07) : Color.clear)
            )
    }

    @ViewBuilder
    private var rowBorder: some View {
        if state.isSelected || state.isEditing {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
        }
    }
}

private struct ClipThumbnailView: View {
    let thumbnailURL: URL?
    let fallbackImageURL: URL?

    var body: some View {
        Group {
            if let nsImage = ThumbnailImageCache.shared.image(at: thumbnailURL, fallback: fallbackImageURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.primary.opacity(0.06)
                    Image(systemName: "photo")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(width: 44, height: 30)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        )
    }
}

private struct RowActionIconButton: View {
    let systemName: String
    let helpText: String
    let isHovered: Bool
    var isDestructive: Bool = false
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isHovered ? (isDestructive ? Color.red : Color.primary) : Color.secondary)
                .frame(width: 22, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? (isDestructive ? Color.red.opacity(0.16) : Color.primary.opacity(0.12)) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChanged)
        .help(helpText)
    }
}

private struct InlineClipEditorView: View {
    @Binding var draft: String
    let canSave: Bool
    let strings: ClipCraftStrings
    let onCancel: () -> Void
    let onSave: () -> Void
    let onSaveAndDirectPaste: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 7) {
            InlineTextEditor(text: $draft)
                .frame(minHeight: 84, maxHeight: 132)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.65))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 1)
                        .allowsHitTesting(false)
                )

            HStack(spacing: 6) {
                Button(action: onCancel) {
                    Text(strings.string(.editorCancel))
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help(strings.string(.editorCancelHelp))

                Button(action: onSave) {
                    HStack(spacing: 4) {
                        Text(strings.string(.editorSave))
                        Text("⌘↵")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.42)
                .help(strings.string(.editorSaveHelp))

                Button(action: onSaveAndDirectPaste) {
                    HStack(spacing: 4) {
                        Text(strings.string(.editorSaveAndPaste))
                        Text("⇧⌘↵")
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.85)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.42)
                .help(strings.string(.editorSaveAndPasteHelp))
            }
        }
    }
}
