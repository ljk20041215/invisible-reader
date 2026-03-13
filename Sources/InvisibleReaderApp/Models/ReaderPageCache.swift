import Foundation

enum ReaderPageItemKind: String, Codable {
    case text
    case image
}

struct ReaderPageItem: Codable, Hashable {
    var kind: ReaderPageItemKind
    var text: String?
    var imagePath: String?
}

struct ReaderPage: Codable, Hashable {
    var items: [ReaderPageItem]

    static let loading = ReaderPage(items: [.init(kind: .text, text: "正在分页章节内容...", imagePath: nil)])
    static let placeholder = ReaderPage(items: [.init(kind: .text, text: "当前章节没有可显示内容。", imagePath: nil)])
}

struct ReaderPageCacheSnapshot: Codable {
    var signature: String
    var pagesByChapterID: [UUID: [ReaderPage]]
}
