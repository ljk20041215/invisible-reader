import Foundation

enum ReaderMode: String, Codable {
    case scroll
    case paged
}

struct ReadingProgress: Codable, Hashable {
    var bookID: UUID
    var chapterIndex: Int
    var paragraphOffset: Int
    var pageIndex: Int
    var mode: ReaderMode
    var updatedAt: Date
}
