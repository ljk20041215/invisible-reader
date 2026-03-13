import AppKit

final class HotZoneWindowController {
    private let onHover: () -> Void
    private var trackingWindow: NSWindow?

    init(onHover: @escaping () -> Void) {
        self.onHover = onHover
    }

    func showHotZone() {
        let screenFrame = NSScreen.main?.frame ?? .zero
        let hotZoneFrame = NSRect(x: screenFrame.maxX - 4, y: 0, width: 4, height: screenFrame.height)

        let window = NSWindow(
            contentRect: hotZoneFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .statusBar
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.contentView = TrackingView(onHover: onHover)
        window.orderFrontRegardless()
        trackingWindow = window
    }
}

private final class TrackingView: NSView {
    private let onHover: () -> Void
    private var trackingArea: NSTrackingArea?

    init(onHover: @escaping () -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHover()
    }
}
