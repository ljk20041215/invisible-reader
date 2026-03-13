import Foundation

enum BookFormat: String, Codable {
    case txt
    case epub
}

enum ChapterBlockKind: String, Codable {
    case paragraph
    case image
}

struct ChapterBlock: Codable, Identifiable, Hashable {
    let id: UUID
    var kind: ChapterBlockKind
    var text: String?
    var imagePath: String?

    init(id: UUID = UUID(), kind: ChapterBlockKind, text: String? = nil, imagePath: String? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imagePath = imagePath
    }
}

struct Chapter: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var content: String
    var sourcePath: String?
    var blocks: [ChapterBlock]?

    init(id: UUID = UUID(), title: String, content: String, sourcePath: String? = nil, blocks: [ChapterBlock]? = nil) {
        self.id = id
        self.title = title
        self.content = content
        self.sourcePath = sourcePath
        self.blocks = blocks
    }
}

struct Book: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var author: String?
    var format: BookFormat
    var filePath: String
    var resourceRootPath: String?
    var chapters: [Chapter]
    var lastOpenedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        author: String? = nil,
        format: BookFormat,
        filePath: String,
        resourceRootPath: String? = nil,
        chapters: [Chapter] = [],
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.format = format
        self.filePath = filePath
        self.resourceRootPath = resourceRootPath
        self.chapters = chapters
        self.lastOpenedAt = lastOpenedAt
    }
}
