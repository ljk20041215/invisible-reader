import AppKit
import SwiftUI

final class ReaderWindowController: NSObject {
    private var window: NSWindow?
    private let appState: AppState

    init(appState: AppState) {
        self.appState = appState
    }

    func showReader() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let savedFrame = appState.settings.windowFrame
        let frame = NSRect(x: savedFrame.x, y: savedFrame.y, width: savedFrame.width, height: savedFrame.height)
        let window = ReaderOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = NSColor.black.withAlphaComponent(0.06)
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.minSize = frame.size
        window.maxSize = frame.size
        window.delegate = self
        window.contentView = ReaderTrackingContainerView(
            rootView: ReaderOverlayView()
                .environmentObject(appState),
            onMouseExit: { [weak self] in
                self?.hideReader()
            }
        )
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }

    func hideReader() {
        window?.orderOut(nil)
    }
}

private final class ReaderOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension ReaderWindowController: NSWindowDelegate {
    func windowDidMove(_ notification: Notification) {
        persistFrame()
    }

    func windowDidResize(_ notification: Notification) {
        persistFrame()
    }

    private func persistFrame() {
        guard let frame = window?.frame else {
            return
        }

        appState.updateSettings { settings in
            settings.windowFrame = WindowFrame(
                x: frame.origin.x,
                y: frame.origin.y,
                width: frame.size.width,
                height: frame.size.height
            )
        }
    }
}

private final class ReaderTrackingContainerView<Content: View>: NSView {
    private let hostingView: NSHostingView<Content>
    private let onMouseExit: () -> Void
    private var trackingArea: NSTrackingArea?

    init(rootView: Content, onMouseExit: @escaping () -> Void) {
        self.hostingView = ReaderHostingView(rootView: rootView)
        self.onMouseExit = onMouseExit
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.06).cgColor
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        hostingView.wantsLayer = true
        hostingView.layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(hostingView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        hostingView.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseExited(with event: NSEvent) {
        if window?.attachedSheet != nil || NSApp.modalWindow != nil {
            return
        }
        onMouseExit()
    }
}

private final class ReaderHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}
