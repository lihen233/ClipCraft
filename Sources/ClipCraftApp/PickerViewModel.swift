import AppKit
import ClipCraftCore
import Observation

enum PickerNoticeMessage: Equatable, Sendable {
    case key(ClipCraftStringKey)
    case savedFile(fileName: String)
    case exportFailure(ExportClipError)

    func text(in strings: ClipCraftStrings) -> String {
        switch self {
        case .key(let key):
            return strings.string(key)
        case .savedFile(let fileName):
            return strings.savedFile(fileName)
        case .exportFailure(let error):
            return strings.exportFailure(error)
        }
    }
}

struct PickerNotice: Equatable, Identifiable {
    let id = UUID()
    let message: PickerNoticeMessage
    let actionTitleKey: ClipCraftStringKey?
    let isAccessibilityFallback: Bool
    let isError: Bool

    init(
        message: PickerNoticeMessage,
        actionTitleKey: ClipCraftStringKey? = nil,
        isAccessibilityFallback: Bool = false,
        isError: Bool = false
    ) {
        self.message = message
        self.actionTitleKey = actionTitleKey
        self.isAccessibilityFallback = isAccessibilityFallback
        self.isError = isError
    }

    init(
        messageKey: ClipCraftStringKey,
        actionTitleKey: ClipCraftStringKey? = nil,
        isAccessibilityFallback: Bool = false,
        isError: Bool = false
    ) {
        self.init(
            message: .key(messageKey),
            actionTitleKey: actionTitleKey,
            isAccessibilityFallback: isAccessibilityFallback,
            isError: isError
        )
    }
}

struct PickerActions {
    let onDirectPaste: (Clip) -> Void
    let onCopyOnly: (Clip) -> Void
    let onDelete: (Clip) -> Void
    let onSaveEdit: (UUID, String) -> Void
    let onSaveEditAndDirectPaste: (UUID, String) -> Void
    let onExport: (Clip) -> Void
    let onSendAsFile: (Clip) -> Void
    let onOpenAccessibilitySettings: () -> Void
    let onDismissNotice: () -> Void
}

@MainActor
@Observable
final class PickerViewModel {
    var history: [Clip]
    var searchQuery: String = ""
    var selectedIndex: Int = 0
    var hoveredClipID: UUID?
    var hoveredDeleteClipID: UUID?
    var hoveredEditButtonClipID: UUID?
    var editingClipID: UUID?
    var editDraft: String = ""
    var notice: PickerNotice?
    var strings: ClipCraftStrings

    @ObservationIgnored weak var searchTextField: NSTextField?
    @ObservationIgnored private let filterProvider: ((String) -> [Clip])?
    @ObservationIgnored private let thumbnailURLProvider: (Clip) -> URL?
    @ObservationIgnored private let imageURLProvider: (Clip) -> URL?

    init(
        history: [Clip] = [],
        strings: ClipCraftStrings = ClipCraftStrings(preference: .system),
        filterProvider: ((String) -> [Clip])? = nil,
        thumbnailURLProvider: @escaping (Clip) -> URL? = { _ in nil },
        imageURLProvider: @escaping (Clip) -> URL? = { _ in nil }
    ) {
        self.history = history
        self.strings = strings
        self.filterProvider = filterProvider
        self.thumbnailURLProvider = thumbnailURLProvider
        self.imageURLProvider = imageURLProvider
    }

    func thumbnailURL(for clip: Clip) -> URL? {
        thumbnailURLProvider(clip)
    }

    func imageURL(for clip: Clip) -> URL? {
        imageURLProvider(clip)
    }

    var visibleClips: [Clip] {
        _ = history
        if let filterProvider {
            return filterProvider(searchQuery)
        }
        return history
    }

    var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var selectedClip: Clip? {
        guard visibleClips.indices.contains(selectedIndex) else { return nil }
        return visibleClips[selectedIndex]
    }

    var isEditing: Bool {
        editingClipID != nil
    }

    var canSaveEdit: Bool {
        editingClipID != nil && ClipCraftEngine.isValidEditedPlainText(editDraft)
    }

    func clip(atVisibleIndex index: Int) -> Clip? {
        guard visibleClips.indices.contains(index) else { return nil }
        return visibleClips[index]
    }

    func setSearchQuery(_ query: String) {
        guard searchQuery != query else { return }
        searchQuery = query
        if let editingID = editingClipID,
           !visibleClips.contains(where: { $0.id == editingID }) {
            cancelEditing()
        }
        selectedIndex = 0
    }

    func resetSearch() {
        searchQuery = ""
        selectedIndex = 0
        hoveredDeleteClipID = nil
    }

    func moveSelection(delta: Int) {
        guard !visibleClips.isEmpty else {
            selectedIndex = 0
            return
        }
        let next = selectedIndex + delta
        selectedIndex = min(max(next, 0), visibleClips.count - 1)
    }

    @discardableResult
    func beginEditing(clip: Clip) -> Bool {
        guard clip.isEditable, let text = clip.plainText else {
            return false
        }
        if let visibleIndex = visibleClips.firstIndex(where: { $0.id == clip.id }) {
            selectedIndex = visibleIndex
        }
        editingClipID = clip.id
        editDraft = text
        return true
    }

    func cancelEditing() {
        editingClipID = nil
        editDraft = ""
    }

    func didDeleteClip(id clipID: UUID) {
        if editingClipID == clipID {
            cancelEditing()
        }
        if hoveredClipID == clipID {
            hoveredClipID = nil
        }
        if hoveredDeleteClipID == clipID {
            hoveredDeleteClipID = nil
        }
        if hoveredEditButtonClipID == clipID {
            hoveredEditButtonClipID = nil
        }
    }

    func updateHistory(_ newHistory: [Clip]) {
        history = newHistory
        if let editingID = editingClipID {
            if let editingIndex = visibleClips.firstIndex(where: { $0.id == editingID }) {
                selectedIndex = editingIndex
            } else {
                cancelEditing()
            }
        }
        if visibleClips.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(selectedIndex, visibleClips.count - 1)
        }
    }
}
