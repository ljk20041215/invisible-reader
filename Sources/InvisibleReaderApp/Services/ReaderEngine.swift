import Foundation

final class ReaderEngine {
    func importTXT(from url: URL) throws -> Book {
        let content = try loadText(from: url)
        let chapters = splitTXTIntoChapters(content, fallbackTitle: url.deletingPathExtension().lastPathComponent)
        return Book(
            title: url.deletingPathExtension().lastPathComponent,
            format: .txt,
            filePath: url.path,
            chapters: chapters
        )
    }

    func importEPUB(from url: URL) throws -> Book {
        let bookID = UUID()
        let workspaceURL = try makePersistentEPUBDirectory(bookID: bookID)

        try unzipEPUB(at: url, to: workspaceURL)

        let containerURL = workspaceURL.appendingPathComponent("META-INF/container.xml")
        let containerData = try Data(contentsOf: containerURL)
        let rootFilePath = try XMLNodeParser.firstAttribute(
            in: containerData,
            nodeName: "rootfile",
            attributeName: "full-path"
        )

        let opfURL = workspaceURL.appendingPathComponent(rootFilePath)
        let opfData = try Data(contentsOf: opfURL)
        let package = try EPUBPackage.parse(opfData: opfData)
        let tocMap = try loadEPUBTableOfContents(package: package, baseURL: opfURL.deletingLastPathComponent())

        let baseURL = opfURL.deletingLastPathComponent()
        let chapters = package.spine.compactMap { itemID -> Chapter? in
            guard let href = package.manifest[itemID] else {
                return nil
            }

            let chapterURL = baseURL.appendingPathComponent(href)
            guard let rawHTML = try? String(contentsOf: chapterURL, encoding: .utf8) else {
                return nil
            }

            let plainText = htmlToText(rawHTML)
            guard !plainText.isEmpty else {
                return nil
            }

            let normalizedHref = normalizeEPUBPath(href)
            let title = tocMap[normalizedHref] ?? extractHTMLTitle(rawHTML) ?? href.replacingOccurrences(of: ".xhtml", with: "")
            let blocks = makeEPUBBlocks(from: rawHTML, chapterURL: chapterURL, contentRootURL: baseURL)
            return Chapter(title: title, content: plainText, sourcePath: normalizedHref, blocks: blocks.isEmpty ? nil : blocks)
        }

        guard !chapters.isEmpty else {
            throw NSError(domain: "InvisibleReader", code: 1002, userInfo: [
                NSLocalizedDescriptionKey: "EPUB parsing succeeded but no readable chapter content was found."
            ])
        }

        return Book(
            id: bookID,
            title: package.title ?? url.deletingPathExtension().lastPathComponent,
            author: package.creator,
            format: .epub,
            filePath: url.path,
            resourceRootPath: baseURL.path,
            chapters: chapters
        )
    }

    private func loadText(from url: URL) throws -> String {
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let encodings: [String.Encoding] = [.utf8, .unicode, .utf16LittleEndian, .utf16BigEndian, gb18030]

        for encoding in encodings {
            if let content = try? String(contentsOf: url, encoding: encoding), !content.isEmpty {
                return normalize(content)
            }
        }

        return normalize(try String(contentsOf: url))
    }

    private func normalize(_ content: String) -> String {
        content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private func createTemporaryDirectory() throws -> URL {
        let baseURL = FileManager.default.temporaryDirectory
        let directoryURL = baseURL.appendingPathComponent("InvisibleReader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    private func makePersistentEPUBDirectory(bookID: UUID) throws -> URL {
        let baseDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("InvisibleReader", isDirectory: true)
            .appendingPathComponent("ImportedEPUBs", isDirectory: true)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        let directoryURL = baseDirectory.appendingPathComponent(bookID.uuidString, isDirectory: true)
        if FileManager.default.fileExists(atPath: directoryURL.path) {
            try FileManager.default.removeItem(at: directoryURL)
        }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    private func unzipEPUB(at sourceURL: URL, to destinationURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-qq", sourceURL.path, "-d", destinationURL.path]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw NSError(domain: "InvisibleReader", code: 1003, userInfo: [
                NSLocalizedDescriptionKey: "Failed to launch unzip for EPUB import: \(error.localizedDescription)"
            ])
        }

        guard process.terminationStatus == 0 else {
            throw NSError(domain: "InvisibleReader", code: 1004, userInfo: [
                NSLocalizedDescriptionKey: "Failed to extract EPUB archive."
            ])
        }
    }

    private func htmlToText(_ html: String) -> String {
        var text = html
        let replacements: [(String, String)] = [
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</p>", "\n\n"),
            ("(?i)</div>", "\n"),
            ("(?i)</h[1-6]>", "\n\n"),
        ]

        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")

        let normalized = normalize(text)
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized
    }

    private func makeEPUBBlocks(from html: String, chapterURL: URL, contentRootURL: URL) -> [ChapterBlock] {
        var bodyHTML = extractHTMLBody(html)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<!--.*?-->"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<script\b[^>]*>.*?</script>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<style\b[^>]*>.*?</style>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<link\b[^>]*>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<meta\b[^>]*>"#, with: "", options: .regularExpression)

        let extraction = extractMediaPlaceholders(
            from: bodyHTML,
            chapterBaseURL: chapterURL.deletingLastPathComponent(),
            contentRootURL: contentRootURL
        )

        var text = extraction.text
        let replacements: [(String, String)] = [
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</p>", "\n\n"),
            ("(?i)</div>", "\n"),
            ("(?i)</li>", "\n"),
            ("(?i)</h[1-6]>", "\n\n"),
        ]

        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeHTMLEntities(in: text)
        text = normalize(text).replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)

        return assembleBlocks(from: text, mediaBlocks: extraction.mediaBlocks)
    }

    private func extractHTMLBody(_ html: String) -> String {
        guard
            let regex = try? NSRegularExpression(pattern: #"(?is)<body[^>]*>(.*)</body>"#),
            let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
            let range = Range(match.range(at: 1), in: html)
        else {
            return html
        }

        return String(html[range])
    }

    private func extractMediaPlaceholders(from html: String, chapterBaseURL: URL, contentRootURL: URL) -> (text: String, mediaBlocks: [ChapterBlock]) {
        let patterns = [
            #"(?is)<svg\b.*?</svg>"#,
            #"(?is)<img\b[^>]*>"#,
        ]

        var output = html
        var mediaBlocks: [ChapterBlock] = []

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }

            while true {
                let range = NSRange(output.startIndex..., in: output)
                guard
                    let match = regex.firstMatch(in: output, range: range),
                    let matchRange = Range(match.range, in: output)
                else {
                    break
                }

                let fragment = String(output[matchRange])
                if let imagePath = extractImagePath(from: fragment, chapterBaseURL: chapterBaseURL, contentRootURL: contentRootURL) {
                    let placeholder = "\n[[[MEDIA_\(mediaBlocks.count)]]]\n"
                    mediaBlocks.append(ChapterBlock(kind: .image, imagePath: imagePath))
                    output.replaceSubrange(matchRange, with: placeholder)
                } else {
                    output.replaceSubrange(matchRange, with: "\n")
                }
            }
        }

        return (output, mediaBlocks)
    }

    private func extractImagePath(from fragment: String, chapterBaseURL: URL, contentRootURL: URL) -> String? {
        let patterns = [
            #"(?i)\ssrc\s*=\s*["']([^"']+)["']"#,
            #"(?i)\shref\s*=\s*["']([^"']+)["']"#,
            #"(?i)\sxlink:href\s*=\s*["']([^"']+)["']"#,
        ]

        for pattern in patterns {
            guard
                let regex = try? NSRegularExpression(pattern: pattern),
                let match = regex.firstMatch(in: fragment, range: NSRange(fragment.startIndex..., in: fragment)),
                let range = Range(match.range(at: 1), in: fragment)
            else {
                continue
            }

            let candidate = String(fragment[range])
            if let resolvedPath = resolveEPUBResourcePath(candidate, chapterBaseURL: chapterBaseURL, contentRootURL: contentRootURL) {
                return resolvedPath
            }
        }

        return nil
    }

    private func resolveEPUBResourcePath(_ path: String, chapterBaseURL: URL, contentRootURL: URL) -> String? {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            return nil
        }

        let lowercasedPath = trimmedPath.lowercased()
        if
            trimmedPath.hasPrefix("#") ||
            trimmedPath.hasPrefix("//") ||
            lowercasedPath.hasPrefix("http://") ||
            lowercasedPath.hasPrefix("https://") ||
            lowercasedPath.hasPrefix("data:") ||
            lowercasedPath.hasPrefix("javascript:") ||
            lowercasedPath.hasPrefix("mailto:")
        {
            return nil
        }

        let cleanPath = trimmedPath.components(separatedBy: "#").first ?? trimmedPath
        let baseURL = cleanPath.hasPrefix("/") ? contentRootURL : chapterBaseURL
        let relativePath = cleanPath.hasPrefix("/") ? String(cleanPath.dropFirst()) : cleanPath
        let resolvedURL = URL(fileURLWithPath: relativePath, relativeTo: baseURL).standardizedFileURL
        return resolvedURL.path
    }

    private func assembleBlocks(from text: String, mediaBlocks: [ChapterBlock]) -> [ChapterBlock] {
        guard let tokenRegex = try? NSRegularExpression(pattern: #"\[\[\[MEDIA_(\d+)]]]"#) else {
            let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalizedText.isEmpty ? [] : [ChapterBlock(kind: .paragraph, text: normalizedText)]
        }

        let matches = tokenRegex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var blocks: [ChapterBlock] = []
        var currentIndex = text.startIndex

        for match in matches {
            guard
                let matchRange = Range(match.range, in: text),
                let indexRange = Range(match.range(at: 1), in: text),
                let mediaIndex = Int(text[indexRange]),
                mediaBlocks.indices.contains(mediaIndex)
            else {
                continue
            }

            appendParagraphBlocks(from: String(text[currentIndex..<matchRange.lowerBound]), to: &blocks)
            blocks.append(mediaBlocks[mediaIndex])
            currentIndex = matchRange.upperBound
        }

        appendParagraphBlocks(from: String(text[currentIndex...]), to: &blocks)
        return blocks
    }

    private func appendParagraphBlocks(from text: String, to blocks: inout [ChapterBlock]) {
        let paragraphs = text
            .components(separatedBy: "\n\n")
            .map {
                normalize($0)
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }

        for paragraph in paragraphs {
            blocks.append(ChapterBlock(kind: .paragraph, text: paragraph))
        }
    }

    private func decodeHTMLEntities(in text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    private func extractHTMLTitle(_ html: String) -> String? {
        guard
            let regex = try? NSRegularExpression(pattern: "(?is)<title>(.*?)</title>"),
            let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
            let range = Range(match.range(at: 1), in: html)
        else {
            return nil
        }

        let title = html[range].trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private func loadEPUBTableOfContents(package: EPUBPackage, baseURL: URL) throws -> [String: String] {
        if let navHref = package.navHref {
            let navURL = baseURL.appendingPathComponent(navHref)
            if let html = try? String(contentsOf: navURL, encoding: .utf8) {
                let toc = parseHTMLNavigation(html)
                if !toc.isEmpty {
                    return toc
                }
            }
        }

        if let ncxHref = package.ncxHref {
            let ncxURL = baseURL.appendingPathComponent(ncxHref)
            if let data = try? Data(contentsOf: ncxURL) {
                let toc = NCXParser.parse(data: data)
                if !toc.isEmpty {
                    return toc
                }
            }
        }

        return [:]
    }

    private func parseHTMLNavigation(_ html: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<a[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>"#) else {
            return [:]
        }

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var result: [String: String] = [:]

        for match in matches {
            guard
                let hrefRange = Range(match.range(at: 1), in: html),
                let textRange = Range(match.range(at: 2), in: html)
            else {
                continue
            }

            let href = normalizeEPUBPath(String(html[hrefRange]))
            let title = htmlToText(String(html[textRange])).trimmingCharacters(in: .whitespacesAndNewlines)
            if !href.isEmpty, !title.isEmpty {
                result[href] = title
            }
        }

        return result
    }

    private func normalizeEPUBPath(_ path: String) -> String {
        path
            .components(separatedBy: "#")
            .first?
            .replacingOccurrences(of: "./", with: "") ?? path
    }

    private func splitTXTIntoChapters(_ content: String, fallbackTitle: String) -> [Chapter] {
        let lines = content.components(separatedBy: "\n")
        let pattern = #"^\s*(第[0-9零一二三四五六七八九十百千两〇]+[章节回卷部篇集册].*|Chapter\s+\d+.*|CHAPTER\s+\d+.*)\s*$"#
        let regex = try? NSRegularExpression(pattern: pattern, options: [])

        var chapters: [Chapter] = []
        var titleStack: [String] = []
        var currentBuffer: [String] = []

        func flushChapter() {
            let body = currentBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else {
                currentBuffer.removeAll(keepingCapacity: true)
                return
            }

            let title = titleStack.isEmpty ? fallbackTitle : titleStack.joined(separator: " · ")
            chapters.append(Chapter(title: title, content: body))
            currentBuffer.removeAll(keepingCapacity: true)
            titleStack.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let range = NSRange(location: 0, length: line.utf16.count)
            let isChapterTitle = regex?.firstMatch(in: line, options: [], range: range) != nil

            if isChapterTitle {
                if !currentBuffer.joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    flushChapter()
                }

                if !trimmedLine.isEmpty {
                    titleStack.append(trimmedLine)
                }
            } else {
                currentBuffer.append(line)
            }
        }

        flushChapter()

        if chapters.isEmpty {
            return [Chapter(title: fallbackTitle, content: content.trimmingCharacters(in: .whitespacesAndNewlines))]
        }

        return chapters
    }
}

private struct EPUBPackage {
    var title: String?
    var creator: String?
    var manifest: [String: String]
    var spine: [String]
    var navHref: String?
    var ncxHref: String?

    static func parse(opfData: Data) throws -> EPUBPackage {
        let manifest = XMLNodeParser.attributesByID(in: opfData, nodeName: "item", attributeName: "href")
        let spine = XMLNodeParser.attributes(in: opfData, nodeName: "itemref", attributeName: "idref")
        let title = XMLNodeParser.firstValue(in: opfData, nodeName: "dc:title")
        let creator = XMLNodeParser.firstValue(in: opfData, nodeName: "dc:creator")
        let navHref = XMLNodeParser.firstMatchingAttribute(
            in: opfData,
            nodeName: "item",
            attributeName: "href",
            whereAttribute: "properties",
            contains: "nav"
        )
        let ncxHref = XMLNodeParser.firstMatchingAttribute(
            in: opfData,
            nodeName: "item",
            attributeName: "href",
            whereAttribute: "media-type",
            contains: "application/x-dtbncx+xml"
        )
        return EPUBPackage(
            title: title,
            creator: creator,
            manifest: manifest,
            spine: spine,
            navHref: navHref,
            ncxHref: ncxHref
        )
    }
}

private final class XMLNodeParser: NSObject, XMLParserDelegate {
    private let targetNode: String
    private let targetAttribute: String?
    private var values: [String] = []
    private var attributesByID: [String: String] = [:]
    private var currentText = ""
    private var isCollectingText = false

    private init(targetNode: String, targetAttribute: String?) {
        self.targetNode = targetNode
        self.targetAttribute = targetAttribute
    }

    static func firstValue(in data: Data, nodeName: String) -> String? {
        let parser = XMLNodeParser(targetNode: nodeName, targetAttribute: nil)
        parser.parse(data: data)
        return parser.values.first
    }

    static func firstAttribute(in data: Data, nodeName: String, attributeName: String) throws -> String {
        let parser = XMLNodeParser(targetNode: nodeName, targetAttribute: attributeName)
        parser.parse(data: data)
        guard let value = parser.values.first else {
            throw NSError(domain: "InvisibleReader", code: 1005, userInfo: [
                NSLocalizedDescriptionKey: "Missing XML attribute '\(attributeName)' on node '\(nodeName)'."
            ])
        }
        return value
    }

    static func attributes(in data: Data, nodeName: String, attributeName: String) -> [String] {
        let parser = XMLNodeParser(targetNode: nodeName, targetAttribute: attributeName)
        parser.parse(data: data)
        return parser.values
    }

    static func attributesByID(in data: Data, nodeName: String, attributeName: String) -> [String: String] {
        let parser = XMLNodeParser(targetNode: nodeName, targetAttribute: attributeName)
        parser.parse(data: data)
        return parser.attributesByID
    }

    static func firstMatchingAttribute(
        in data: Data,
        nodeName: String,
        attributeName: String,
        whereAttribute: String,
        contains valueFragment: String
    ) -> String? {
        let parser = XMLNodeParser(targetNode: nodeName, targetAttribute: attributeName)
        parser.matchingAttributeName = whereAttribute
        parser.matchingAttributeFragment = valueFragment
        parser.parse(data: data)
        return parser.values.first
    }

    private var matchingAttributeName: String? {
        get { associatedMatchingAttributeName }
        set { associatedMatchingAttributeName = newValue }
    }

    private var matchingAttributeFragment: String? {
        get { associatedMatchingAttributeFragment }
        set { associatedMatchingAttributeFragment = newValue }
    }

    private var associatedMatchingAttributeName: String?
    private var associatedMatchingAttributeFragment: String?

    private func parse(data: Data) {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        parser.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let normalizedName = qName ?? elementName
        if normalizedName == targetNode {
            if let targetAttribute {
                if let matchingAttributeName,
                   let matchingAttributeFragment,
                   !(attributeDict[matchingAttributeName]?.contains(matchingAttributeFragment) ?? false) {
                    return
                }
                if let value = attributeDict[targetAttribute] {
                    values.append(value)
                    if let id = attributeDict["id"] {
                        attributesByID[id] = value
                    }
                }
            } else {
                currentText = ""
                isCollectingText = true
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard isCollectingText else {
            return
        }
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let normalizedName = qName ?? elementName
        if normalizedName == targetNode, targetAttribute == nil {
            let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                values.append(value)
            }
            currentText = ""
            isCollectingText = false
        }
    }
}

private final class NCXParser: NSObject, XMLParserDelegate {
    private var toc: [String: String] = [:]
    private var currentLabel = ""
    private var currentSrc: String?
    private var collectingLabel = false

    static func parse(data: Data) -> [String: String] {
        let parserDelegate = NCXParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        parser.parse()
        return parserDelegate.toc
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let normalizedName = qName ?? elementName
        if normalizedName == "text" {
            currentLabel = ""
            collectingLabel = true
        } else if normalizedName == "content" {
            currentSrc = attributeDict["src"]?.components(separatedBy: "#").first
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if collectingLabel {
            currentLabel += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let normalizedName = qName ?? elementName
        if normalizedName == "text" {
            collectingLabel = false
        } else if normalizedName == "navPoint" {
            let label = currentLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if let currentSrc, !currentSrc.isEmpty, !label.isEmpty {
                toc[currentSrc] = label
            }
            currentLabel = ""
            currentSrc = nil
        }
    }
}
