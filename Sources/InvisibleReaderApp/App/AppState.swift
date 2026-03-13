import Foundation
import Combine
import AppKit
import UniformTypeIdentifiers

final class AppState: ObservableObject {
    @Published var books: [Book]
    @Published var currentBookID: UUID?
    @Published var settings: ReaderSettings
    @Published var progressByBookID: [UUID: ReadingProgress]
    @Published var isLibraryPresented = false
    @Published var isSettingsPresented = false

    private let libraryStore: LibraryStore
    private let readerEngine: ReaderEngine

    init(libraryStore: LibraryStore, readerEngine: ReaderEngine) {
        self.libraryStore = libraryStore
        self.readerEngine = readerEngine
        self.books = libraryStore.loadBooks()
        self.settings = libraryStore.loadSettings()
        self.progressByBookID = libraryStore.loadProgress()
    }

    func importBook(from url: URL, using engine: ReaderEngine) throws {
        let book: Book
        switch url.pathExtension.lowercased() {
        case "txt":
            book = try engine.importTXT(from: url)
        case "epub":
            book = try engine.importEPUB(from: url)
        default:
            throw ReaderImportError.unsupportedFormat(url.pathExtension)
        }

        books.insert(book, at: 0)
        currentBookID = book.id
        progressByBookID[book.id] = ReadingProgress(
            bookID: book.id,
            chapterIndex: 0,
            paragraphOffset: 0,
            pageIndex: 0,
            mode: .paged,
            updatedAt: Date()
        )
        saveLibrary()
        saveProgress()
    }

    func deleteBooks(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) {
            let removedBook = books.remove(at: index)
            progressByBookID.removeValue(forKey: removedBook.id)
            if currentBookID == removedBook.id {
                currentBookID = nil
            }
        }
        saveLibrary()
        saveProgress()
    }

    func markCurrentBookOpened(_ bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else {
            return
        }
        books[index].lastOpenedAt = Date()
        currentBookID = bookID
        if progressByBookID[bookID] == nil {
            progressByBookID[bookID] = ReadingProgress(
                bookID: bookID,
                chapterIndex: 0,
                paragraphOffset: 0,
                pageIndex: 0,
                mode: .paged,
                updatedAt: Date()
            )
        }
        saveLibrary()
        saveProgress()
    }

    func progress(for bookID: UUID) -> ReadingProgress {
        progressByBookID[bookID] ?? ReadingProgress(
            bookID: bookID,
            chapterIndex: 0,
            paragraphOffset: 0,
            pageIndex: 0,
            mode: .paged,
            updatedAt: Date()
        )
    }

    func selectChapter(_ chapterIndex: Int) {
        guard let bookID = currentBookID else {
            return
        }

        var progress = progress(for: bookID)
        guard progress.chapterIndex != chapterIndex else {
            return
        }
        progress.chapterIndex = chapterIndex
        progress.paragraphOffset = 0
        progress.pageIndex = 0
        progress.updatedAt = Date()
        progressByBookID[bookID] = progress
        saveProgress()
    }

    func selectChapter(matchingSourcePath sourcePath: String) {
        guard
            let bookID = currentBookID,
            let book = books.first(where: { $0.id == bookID })
        else {
            return
        }

        let normalizedSourcePath = sourcePath.components(separatedBy: "#").first ?? sourcePath
        guard let index = book.chapters.firstIndex(where: { chapter in
            guard let chapterSourcePath = chapter.sourcePath else {
                return false
            }
            return chapterSourcePath == normalizedSourcePath
        }) else {
            return
        }

        guard progress(for: bookID).chapterIndex != index else {
            return
        }
        selectChapter(index)
    }

    func moveToAdjacentChapter(step: Int) {
        guard
            let bookID = currentBookID,
            let book = books.first(where: { $0.id == bookID })
        else {
            return
        }

        let currentIndex = progress(for: bookID).chapterIndex
        let nextIndex = max(0, min(book.chapters.count - 1, currentIndex + step))
        guard nextIndex != currentIndex else {
            return
        }

        selectChapter(nextIndex)
    }

    func updateReaderMode(_ mode: ReaderMode) {
        guard let bookID = currentBookID else {
            return
        }

        var progress = progress(for: bookID)
        progress.mode = mode
        progress.updatedAt = Date()
        progressByBookID[bookID] = progress
        saveProgress()
    }

    func updatePageIndex(_ pageIndex: Int) {
        guard let bookID = currentBookID else {
            return
        }

        var progress = progress(for: bookID)
        progress.pageIndex = max(0, pageIndex)
        progress.updatedAt = Date()
        progressByBookID[bookID] = progress
        saveProgress()
    }

    func updateSettings(_ transform: (inout ReaderSettings) -> Void) {
        transform(&settings)
        libraryStore.saveSettings(settings)
    }

    func saveLibrary() {
        libraryStore.saveBooks(books)
    }

    func saveProgress() {
        libraryStore.saveProgress(progressByBookID)
    }

    func loadChunkCache(for bookID: UUID) -> [UUID: [String]] {
        libraryStore.loadChunkCache(for: bookID)
    }

    func saveChunkCache(_ cache: [UUID: [String]], for bookID: UUID) {
        libraryStore.saveChunkCache(cache, for: bookID)
    }

    func loadPageCache(for bookID: UUID) -> ReaderPageCacheSnapshot? {
        libraryStore.loadPageCache(for: bookID)
    }

    func savePageCache(_ snapshot: ReaderPageCacheSnapshot, for bookID: UUID) {
        libraryStore.savePageCache(snapshot, for: bookID)
    }

    func showImportPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .epubBook]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try importBook(from: url, using: readerEngine)
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }
}

enum ReaderImportError: LocalizedError {
    case unsupportedFormat(String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedFormat(extensionName):
            return "Unsupported file format: \(extensionName)"
        }
    }
}

private extension UTType {
    static let epubBook = UTType(filenameExtension: "epub") ?? .data
}
