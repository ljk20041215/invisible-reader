import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var hotZoneController: HotZoneWindowController?
    private(set) var readerWindowController: ReaderWindowController?
    private let container = AppContainer.shared
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        let readerWindowController = ReaderWindowController(appState: container.appState)
        let hotZoneController = HotZoneWindowController {
            readerWindowController.showReader()
        }

        self.readerWindowController = readerWindowController
        self.hotZoneController = hotZoneController

        hotZoneController.showHotZone()
        registerNotifications()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func registerNotifications() {
        let showObserver = NotificationCenter.default.addObserver(
            forName: .showReaderWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.readerWindowController?.showReader()
        }

        let hideObserver = NotificationCenter.default.addObserver(
            forName: .hideReaderWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.readerWindowController?.hideReader()
        }

        observers = [showObserver, hideObserver]
    }
}
