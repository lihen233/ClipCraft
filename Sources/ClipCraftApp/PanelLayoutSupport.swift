import AppKit

enum PanelLayoutSupport {
    static let defaultFallbackVisibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
    static let floatingPanelCornerRadius: CGFloat = 14
    static let defaultScreenMargin: CGFloat = 10

    static func screen(containing point: NSPoint = NSEvent.mouseLocation) -> NSScreen? {
        NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    static func visibleFrame(containing point: NSPoint = NSEvent.mouseLocation) -> NSRect {
        screen(containing: point)?.visibleFrame ?? defaultFallbackVisibleFrame
    }

    static func clampedFrame(
        desiredOrigin: NSPoint,
        size: NSSize,
        within visibleScreenFrame: NSRect,
        margin: CGFloat = defaultScreenMargin
    ) -> NSRect {
        let minX = visibleScreenFrame.minX + margin
        let maxX = visibleScreenFrame.maxX - size.width - margin
        let clampedX = minX <= maxX
            ? min(max(desiredOrigin.x, minX), maxX)
            : visibleScreenFrame.minX

        let minY = visibleScreenFrame.minY + margin
        let maxY = visibleScreenFrame.maxY - size.height - margin
        let clampedY = minY <= maxY
            ? min(max(desiredOrigin.y, minY), maxY)
            : visibleScreenFrame.minY

        return NSRect(origin: NSPoint(x: clampedX, y: clampedY), size: size)
    }

    @MainActor
    static func configureFloatingPanel(_ panel: NSPanel) {
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
    }

    @MainActor
    static func makeFloatingHUDContainer(frame: NSRect, contentView: NSView) -> NSVisualEffectView {
        let container = NSVisualEffectView(frame: frame)
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = floatingPanelCornerRadius
        container.layer?.masksToBounds = true
        container.autoresizingMask = [.width, .height]

        contentView.frame = container.bounds
        contentView.autoresizingMask = [.width, .height]
        container.addSubview(contentView)
        return container
    }
}
