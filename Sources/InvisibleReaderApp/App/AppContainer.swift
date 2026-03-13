import Foundation

final class AppContainer {
    static let shared = AppContainer()

    let libraryStore: LibraryStore
    let readerEngine: ReaderEngine
    let appState: AppState

    private init() {
        self.libraryStore = LibraryStore()
        self.readerEngine = ReaderEngine()
        self.appState = AppState(libraryStore: libraryStore, readerEngine: readerEngine)
    }
}
