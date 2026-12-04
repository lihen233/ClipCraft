import AppKit
import ClipCraftCore
import Observation
import SwiftUI

struct NoticePillContent: View {
    let notice: PickerNotice
    let strings: ClipCraftStrings
    let onAction: () -> Void
    let onDismiss: () -> Void

    private var noticeIconName: String {
        if notice.isError {
            return "exclamationmark.triangle.fill"
        }
        return notice.isAccessibilityFallback ? "lock.shield.fill" : "checkmark.circle.fill"
    }

    private var noticeIconColor: Color {
        notice.isError ? Color.orange : (notice.isAccessibilityFallback ? Color.accentColor : Color.secondary)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: noticeIconName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(noticeIconColor)

            Text(notice.message.text(in: strings))
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let actionTitleKey = notice.actionTitleKey {
                Button(action: onAction) {
                    Text(strings.string(actionTitleKey))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.16))
                        )
                }
                .buttonStyle(.plain)
                .help(strings.string(.noticeOpenSettingsHelp))
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help(strings.string(.noticeDismissHelp))
        }
    }
}

@MainActor
@Observable
private final class FloatingNoticeState {
    var notice: PickerNotice
    var strings: ClipCraftStrings

    init(notice: PickerNotice, strings: ClipCraftStrings) {
        self.notice = notice
        self.strings = strings
    }
}

private final class FloatingNoticePanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        PanelLayoutSupport.configureFloatingPanel(self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct FloatingNoticeView: View {
    @Bindable var state: FloatingNoticeState
    let onAction: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        NoticePillContent(
            notice: state.notice,
            strings: state.strings,
            onAction: onAction,
            onDismiss: onDismiss
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: PanelLayoutSupport.floatingPanelCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }
}

@MainActor
final class NoticePanelController {
    private static let panelWidth: CGFloat = 388
    private static let panelHeight: CGFloat = 46

    private var panel: FloatingNoticePanel?
    private var noticeState: FloatingNoticeState?
    private var autoDismissWorkItem: DispatchWorkItem?

    func show(
        notice: PickerNotice,
        strings: ClipCraftStrings,
        anchorFrame: NSRect?,
        duration: TimeInterval = 6.0,
        onAction: @escaping () -> Void
    ) {
        dismiss()

        let size = NSSize(width: Self.panelWidth, height: Self.panelHeight)
        let targetFrame = computeFrame(size: size, anchorFrame: anchorFrame)

        let state = FloatingNoticeState(notice: notice, strings: strings)
        let panel = FloatingNoticePanel(contentRect: targetFrame)
        let rootView = FloatingNoticeView(
            state: state,
            onAction: { [weak self] in
                self?.dismiss()
                onAction()
            },
            onDismiss: { [weak self] in
                self?.dismiss()
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        panel.contentView = PanelLayoutSupport.makeFloatingHUDContainer(
            frame: NSRect(origin: .zero, size: size),
            contentView: hostingView
        )
        panel.setFrame(targetFrame, display: true)
        panel.orderFrontRegardless()
        self.noticeState = state
        self.panel = panel

        let workItem = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        self.autoDismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: workItem)
    }

    func updateStrings(_ strings: ClipCraftStrings) {
        noticeState?.strings = strings
    }

    func dismiss() {
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil
        panel?.orderOut(nil)
        panel = nil
        noticeState = nil
    }

    private func computeFrame(size: NSSize, anchorFrame: NSRect?) -> NSRect {
        let referencePoint: NSPoint
        if let anchorFrame {
            referencePoint = NSPoint(x: anchorFrame.midX, y: anchorFrame.maxY)
        } else {
            referencePoint = NSEvent.mouseLocation
        }

        let visibleFrame = PanelLayoutSupport.visibleFrame(containing: referencePoint)
        let desiredOrigin: NSPoint
        if let anchorFrame {
            desiredOrigin = NSPoint(x: anchorFrame.minX, y: anchorFrame.maxY - size.height)
        } else {
            desiredOrigin = NSPoint(
                x: referencePoint.x - size.width / 2,
                y: referencePoint.y - size.height - 12
            )
        }

        return PanelLayoutSupport.clampedFrame(
            desiredOrigin: desiredOrigin,
            size: size,
            within: visibleFrame
        )
    }
}
