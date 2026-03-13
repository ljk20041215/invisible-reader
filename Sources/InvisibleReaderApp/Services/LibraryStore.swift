import Foundation

final class LibraryStore {
    private let fileManager = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    func loadBooks() -> [Book] {
        guard
            let data = try? Data(contentsOf: booksURL),
            let books = try? decoder.decode([Book].self, from: data)
        else {
            return []
        }

        return books
    }

    func saveBooks(_ books: [Book]) {
        do {
            try prepareDirectories()
            let data = try encoder.encode(books)
            try data.write(to: booksURL, options: .atomic)
        } catch {
            NSLog("Failed to save books: \(error.localizedDescription)")
        }
    }

    func loadSettings() -> ReaderSettings {
        guard
            let data = try? Data(contentsOf: settingsURL),
            let settings = try? decoder.decode(ReaderSettings.self, from: data)
        else {
            return .defaultValue
        }

        return settings
    }

    func saveSettings(_ settings: ReaderSettings) {
        do {
            try prepareDirectories()
            let data = try encoder.encode(settings)
            try data.write(to: settingsURL, options: .atomic)
        } catch {
            NSLog("Failed to save settings: \(error.localizedDescription)")
        }
    }

    func loadProgress() -> [UUID: ReadingProgress] {
        guard
            let data = try? Data(contentsOf: progressURL),
            let progress = try? decoder.decode([UUID: ReadingProgress].self, from: data)
        else {
            return [:]
        }

        return progress
    }

    func saveProgress(_ progress: [UUID: ReadingProgress]) {
        do {
            try prepareDirectories()
            let data = try encoder.encode(progress)
            try data.write(to: progressURL, options: .atomic)
        } catch {
            NSLog("Failed to save reading progress: \(error.localizedDescription)")
        }
    }

    func loadChunkCache(for bookID: UUID) -> [UUID: [String]] {
        let url = chunkCacheURL(for: bookID)
        guard
            let data = try? Data(contentsOf: url),
            let cache = try? decoder.decode([UUID: [String]].self, from: data)
        else {
            return [:]
        }
        return cache
    }

    func saveChunkCache(_ cache: [UUID: [String]], for bookID: UUID) {
        do {
            try prepareDirectories()
            try fileManager.createDirectory(at: chunkCacheDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(cache)
            try data.write(to: chunkCacheURL(for: bookID), options: .atomic)
        } catch {
            NSLog("Failed to save chunk cache: \(error.localizedDescription)")
        }
    }

    func loadPageCache(for bookID: UUID) -> ReaderPageCacheSnapshot? {
        let url = pageCacheURL(for: bookID)
        guard
            let data = try? Data(contentsOf: url),
            let snapshot = try? decoder.decode(ReaderPageCacheSnapshot.self, from: data)
        else {
            return nil
        }
        return snapshot
    }

    func savePageCache(_ snapshot: ReaderPageCacheSnapshot, for bookID: UUID) {
        do {
            try prepareDirectories()
            try fileManager.createDirectory(at: pageCacheDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(snapshot)
            try data.write(to: pageCacheURL(for: bookID), options: .atomic)
        } catch {
            NSLog("Failed to save page cache: \(error.localizedDescription)")
        }
    }

    private var appSupportDirectory: URL {
        let baseDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return baseDirectory.appendingPathComponent("InvisibleReader", isDirectory: true)
    }

    private var booksURL: URL {
        appSupportDirectory.appendingPathComponent("library.json")
    }

    private var settingsURL: URL {
        appSupportDirectory.appendingPathComponent("settings.json")
    }

    private var progressURL: URL {
        appSupportDirectory.appendingPathComponent("progress.json")
    }

    private var chunkCacheDirectory: URL {
        appSupportDirectory.appendingPathComponent("ChunkCache", isDirectory: true)
    }

    private var pageCacheDirectory: URL {
        appSupportDirectory.appendingPathComponent("PageCache", isDirectory: true)
    }

    private func chunkCacheURL(for bookID: UUID) -> URL {
        chunkCacheDirectory.appendingPathComponent("\(bookID.uuidString).json")
    }

    private func pageCacheURL(for bookID: UUID) -> URL {
        pageCacheDirectory.appendingPathComponent("\(bookID.uuidString).json")
    }

    private func prepareDirectories() throws {
        try fileManager.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
    }
}
