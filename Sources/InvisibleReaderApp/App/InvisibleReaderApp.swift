import SwiftUI

@main
struct InvisibleReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppContainer.shared.appState

    var body: some Scene {
        MenuBarExtra("Invisible Reader", systemImage: "text.book.closed") {
            MenuBarRootView()
                .environmentObject(appState)
        }
    }
}
