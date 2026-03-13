import AppKit
import CryptoKit
import SwiftUI
import WebKit

struct ReaderOverlayView: View {
    @EnvironmentObject private var appState: AppState
    @State private var chapterPageCache: [UUID: [ReaderPage]] = [:]
    @State private var pendingChapterID: UUID?
    @State private var isChapterListPresented = false
    @State private var pageCacheGeneration = UUID()
    @State private var loadedPageCacheBookID: UUID?
    @State private var loadedPageCacheSignature: String?
    @State private var pendingPageCacheSaveWorkItem: DispatchWorkItem?
    @StateObject private var pageScrollController = ReaderPageScrollController()

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                backgroundView
                pagedReaderView
                    .onAppear {
                        loadCachedPagesIfNeeded()
                        pageCacheGeneration = UUID()
                        refreshPagedContent()
                        prewarmNearbyChapters()
                        prewarmAllChapters()
                    }
                    .onChange(of: currentChapterIndex) { _ in
                        refreshPagedContent()
                        prewarmNearbyChapters()
                    }
                    .onChange(of: currentBook?.id) { _ in
                        chapterPageCache = [:]
                        loadedPageCacheBookID = nil
                        loadedPageCacheSignature = nil
                        loadCachedPagesIfNeeded()
                        pageCacheGeneration = UUID()
                        refreshPagedContent()
                        prewarmNearbyChapters()
                        prewarmAllChapters()
                    }
                    .onChange(of: appState.settings) { _ in
                        chapterPageCache = [:]
                        loadedPageCacheBookID = nil
                        loadedPageCacheSignature = nil
                        loadCachedPagesIfNeeded()
                        pageCacheGeneration = UUID()
                        refreshPagedContent()
                        prewarmNearbyChapters()
                        prewarmAllChapters()
                    }
            }
        }
        .ignoresSafeArea()
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Button {
                appState.isLibraryPresented = true
            } label: {
                Image(systemName: "books.vertical")
            }
            .buttonStyle(.plain)

            Button {
                appState.showImportPanel()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.plain)

            Button {
                moveBackward()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)
            .disabled(!canMoveBackward)

            Button {
                prewarmAllChapters()
                isChapterListPresented = true
            } label: {
                HStack(spacing: 6) {
                    Text(currentChapterTitle)
                        .lineLimit(1)
                    Image(systemName: "list.bullet")
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                moveForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
            .disabled(!canMoveForward)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.thinMaterial.opacity(appState.settings.readabilityMode == .transparentText ? 0.15 : 0.35))
        .sheet(isPresented: $isChapterListPresented) {
            ChapterListSheet(
                chapterTitles: chapterTitles,
                currentChapterIndex: currentChapterIndex,
                warmedChapterOffsets: warmedChapterOffsets,
                onSelect: { index in
                    appState.selectChapter(index)
                    isChapterListPresented = false
                }
            )
        }
        .sheet(isPresented: $appState.isLibraryPresented) {
            LibraryView()
                .environmentObject(appState)
        }
    }

    private var backgroundView: some View {
        Group {
            switch appState.settings.readabilityMode {
            case .transparentText:
                Color.black.opacity(0.03)
            case .translucentBackground:
                Color.black.opacity(0.18)
            }
        }
    }

    private var textColor: Color {
        Color(hex: appState.settings.textColorHex) ?? .white
    }

    private var displayText: String {
        guard let book = currentBook else {
            return """
            尚未选择书籍。

            你可以从阅读窗左上角导入 txt 或 epub 文件，然后在书架里点击一本书开始阅读。
            """
        }

        if let chapter = currentChapter {
            return chapter.content.isEmpty ? "当前章节没有可显示内容。" : chapter.content
        }

        return "\(book.title)\n\n当前书籍还没有可展示的章节内容。"
    }

    private var currentChapter: Chapter? {
        guard let book = currentBook, !book.chapters.isEmpty else {
            return nil
        }
        let index = max(0, min(currentChapterIndex, book.chapters.count - 1))
        return book.chapters[index]
    }

    private var currentChapterIndex: Int {
        guard let currentBookID = appState.currentBookID else {
            return 0
        }
        return appState.progress(for: currentBookID).chapterIndex
    }

    private var chapterTitles: [String] {
        currentBook?.chapters.enumerated().map { index, chapter in
            chapter.title.isEmpty ? "第\(index + 1)章" : chapter.title
        } ?? []
    }

    private var currentChapterTitle: String {
        guard chapterTitles.indices.contains(currentChapterIndex) else {
            return "选择章节"
        }
        return chapterTitles[currentChapterIndex]
    }

    private var warmedChapterOffsets: Set<Int> {
        guard let book = currentBook else {
            return []
        }

        return Set(book.chapters.enumerated().compactMap { index, chapter in
            chapterPageCache[chapter.id] != nil ? index : nil
        })
    }

    private var currentBook: Book? {
        guard let currentBookID = appState.currentBookID else {
            return nil
        }
        return appState.books.first(where: { $0.id == currentBookID })
    }

    private var currentPageCacheSignature: String {
        let settings = appState.settings
        return [
            "paged-v1",
            settings.fontName,
            String(settings.fontSize),
            String(settings.lineSpacing),
            String(settings.windowFrame.width),
            String(settings.windowFrame.height),
        ].joined(separator: "|")
    }

    private func refreshPagedContent() {
        guard let chapter = currentChapter else {
            return
        }

        if chapterPageCache[chapter.id] != nil {
            pendingChapterID = chapter.id
            return
        }

        let chapterID = chapter.id
        pendingChapterID = chapterID
        let blocks = blocksForRendering(chapter)
        let settings = appState.settings

        DispatchQueue.global(qos: .userInitiated).async {
            let pages = ReaderNativePaginator.makePages(
                from: blocks,
                fontName: settings.fontName,
                fontSize: settings.fontSize,
                lineSpacing: settings.lineSpacing,
                windowFrame: settings.windowFrame
            )
            DispatchQueue.main.async {
                chapterPageCache[chapterID] = pages
                schedulePageCacheSave()
            }
        }
    }

    private func prewarmNearbyChapters() {
        guard let book = currentBook else {
            return
        }

        let currentGeneration = pageCacheGeneration
        let candidateIndexes = [
            currentChapterIndex - 2,
            currentChapterIndex - 1,
            currentChapterIndex + 1,
            currentChapterIndex + 2,
        ].filter { $0 >= 0 && $0 < book.chapters.count }

        DispatchQueue.global(qos: .utility).async {
            for index in candidateIndexes {
                let chapter = book.chapters[index]
                if chapterPageCache[chapter.id] != nil {
                    continue
                }

                let chapterID = chapter.id
                let blocks = blocksForRendering(chapter)
                let settings = appState.settings
                let pages = ReaderNativePaginator.makePages(
                    from: blocks,
                    fontName: settings.fontName,
                    fontSize: settings.fontSize,
                    lineSpacing: settings.lineSpacing,
                    windowFrame: settings.windowFrame
                )
                DispatchQueue.main.async {
                    guard pageCacheGeneration == currentGeneration else {
                        return
                    }
                    chapterPageCache[chapterID] = pages
                    schedulePageCacheSave()
                }
            }
        }
    }

    private func prewarmAllChapters() {
        guard let book = currentBook else {
            return
        }

        let currentGeneration = pageCacheGeneration
        let settings = appState.settings
        let cachedChapterIDs = Set(chapterPageCache.keys)
        let orderedChapters = book.chapters.enumerated().sorted { lhs, rhs in
            abs(lhs.offset - currentChapterIndex) < abs(rhs.offset - currentChapterIndex)
        }

        DispatchQueue.global(qos: .utility).async {
            for (_, chapter) in orderedChapters {
                if cachedChapterIDs.contains(chapter.id) {
                    continue
                }

                let blocks = blocksForRendering(chapter)
                let pages = ReaderNativePaginator.makePages(
                    from: blocks,
                    fontName: settings.fontName,
                    fontSize: settings.fontSize,
                    lineSpacing: settings.lineSpacing,
                    windowFrame: settings.windowFrame
                )

                DispatchQueue.main.async {
                    guard pageCacheGeneration == currentGeneration else {
                        return
                    }
                    if chapterPageCache[chapter.id] == nil {
                        chapterPageCache[chapter.id] = pages
                        schedulePageCacheSave()
                    }
                }
            }
        }
    }

    private func loadCachedPagesIfNeeded() {
        guard
            let bookID = currentBook?.id,
            loadedPageCacheBookID != bookID || loadedPageCacheSignature != currentPageCacheSignature
        else {
            return
        }

        loadedPageCacheBookID = bookID
        loadedPageCacheSignature = currentPageCacheSignature

        guard let snapshot = appState.loadPageCache(for: bookID), snapshot.signature == currentPageCacheSignature else {
            chapterPageCache = [:]
            return
        }

        chapterPageCache = snapshot.pagesByChapterID
    }

    private func schedulePageCacheSave() {
        guard let bookID = currentBook?.id else {
            return
        }

        pendingPageCacheSaveWorkItem?.cancel()
        let snapshot = ReaderPageCacheSnapshot(
            signature: currentPageCacheSignature,
            pagesByChapterID: chapterPageCache
        )
        let workItem = DispatchWorkItem {
            appState.savePageCache(snapshot, for: bookID)
        }
        pendingPageCacheSaveWorkItem = workItem
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }

    private func blocksForRendering(_ chapter: Chapter) -> [ChapterBlock] {
        if let blocks = chapter.blocks, !blocks.isEmpty {
            return blocks
        }

        return ReaderTextChunker.makeBlocks(from: chapter.content).map {
            ChapterBlock(kind: .paragraph, text: $0)
        }
    }

    private var currentPages: [ReaderPage] {
        guard let chapter = currentChapter else {
            return [.placeholder]
        }
        return chapterPageCache[chapter.id] ?? [.loading]
    }

    private var currentPageIndex: Int {
        guard let currentBookID = appState.currentBookID else {
            return 0
        }
        return min(appState.progress(for: currentBookID).pageIndex, max(currentPages.count - 1, 0))
    }

    private var pagedReaderView: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("第 \(currentPageIndex + 1) / \(max(currentPages.count, 1)) 页")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                ZStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(currentPage.items.enumerated()), id: \.offset) { _, item in
                                ReaderPageItemView(
                                    item: item,
                                    textColor: textColor,
                                    fontName: appState.settings.fontName,
                                    fontSize: appState.settings.fontSize,
                                    lineSpacing: appState.settings.lineSpacing,
                                    maxImageHeight: max(geometry.size.height - 92, 120)
                                )
                            }
                        }
                        .background(
                            ReaderScrollViewResolver(controller: pageScrollController)
                                .frame(width: 0, height: 0)
                        )
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }

                    HStack(spacing: 0) {
                        ReaderPageTapZone(direction: .backward, isEnabled: canMoveBackward, action: moveBackward)
                            .frame(width: 72)

                        Spacer(minLength: 0)

                        ReaderPageTapZone(direction: .forward, isEnabled: canMoveForward, action: moveForward)
                            .frame(width: 72)
                    }
                    .padding(.vertical, 12)

                    ReaderKeyboardMonitor(
                        onPreviousPage: moveBackward,
                        onNextPage: moveForward,
                        onScrollUp: { pageScrollController.scrollUp() },
                        onScrollDown: { pageScrollController.scrollDown() }
                    )
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var currentPage: ReaderPage {
        currentPages.indices.contains(currentPageIndex) ? currentPages[currentPageIndex] : .placeholder
    }

    private var canMoveBackward: Bool {
        currentPageIndex > 0 || currentChapterIndex > 0
    }

    private var canMoveForward: Bool {
        currentPageIndex < currentPages.count - 1 || currentChapterIndex < chapterTitles.count - 1
    }

    private func moveBackward() {
        if currentPageIndex > 0 {
            appState.updatePageIndex(currentPageIndex - 1)
        } else {
            appState.moveToAdjacentChapter(step: -1)
            if currentChapterIndex > 0, let previousChapter = currentBook?.chapters[safe: currentChapterIndex - 1] {
                let previousPages = chapterPageCache[previousChapter.id] ?? [.loading]
                appState.updatePageIndex(max(previousPages.count - 1, 0))
            }
        }
    }

    private func moveForward() {
        if currentPageIndex < currentPages.count - 1 {
            appState.updatePageIndex(currentPageIndex + 1)
        } else {
            moveToNextChapter()
        }
    }

    private func moveToPreviousChapter() {
        guard currentChapterIndex > 0 else {
            return
        }
        appState.moveToAdjacentChapter(step: -1)
        appState.updatePageIndex(0)
    }

    private func moveToNextChapter() {
        guard currentChapterIndex < chapterTitles.count - 1 else {
            return
        }
        appState.moveToAdjacentChapter(step: 1)
        appState.updatePageIndex(0)
    }
}

private struct ReaderPageTapZone: View {
    enum Direction {
        case backward
        case forward
    }

    let direction: Direction
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .onTapGesture {
                guard isEnabled else {
                    return
                }
                action()
            }
    }
}

private struct ReaderKeyboardMonitor: NSViewRepresentable {
    let onPreviousPage: () -> Void
    let onNextPage: () -> Void
    let onScrollUp: () -> Void
    let onScrollDown: () -> Void

    func makeNSView(context: Context) -> ReaderKeyboardMonitorView {
        let view = ReaderKeyboardMonitorView()
        view.onPreviousPage = onPreviousPage
        view.onNextPage = onNextPage
        view.onScrollUp = onScrollUp
        view.onScrollDown = onScrollDown
        return view
    }

    func updateNSView(_ nsView: ReaderKeyboardMonitorView, context: Context) {
        nsView.onPreviousPage = onPreviousPage
        nsView.onNextPage = onNextPage
        nsView.onScrollUp = onScrollUp
        nsView.onScrollDown = onScrollDown
    }
}

private final class ReaderKeyboardMonitorView: NSView {
    var onPreviousPage: (() -> Void)?
    var onNextPage: (() -> Void)?
    var onScrollUp: (() -> Void)?
    var onScrollDown: (() -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installMonitorIfNeeded()
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else {
            return
        }

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let disallowedModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard
                let self,
                let window = self.window,
                window.isVisible,
                window.attachedSheet == nil,
                NSApp.modalWindow == nil,
                disallowedModifiers.isEmpty
            else {
                return event
            }

            switch event.keyCode {
            case 123:
                self.onPreviousPage?()
                return nil
            case 124:
                self.onNextPage?()
                return nil
            case 126:
                self.onScrollUp?()
                return nil
            case 125:
                self.onScrollDown?()
                return nil
            default:
                return event
            }
        }
    }
}

private final class ReaderPageScrollController: ObservableObject {
    weak var scrollView: NSScrollView?

    func scrollUp() {
        scroll(by: -1)
    }

    func scrollDown() {
        scroll(by: 1)
    }

    private func scroll(by direction: CGFloat) {
        guard let scrollView else {
            return
        }

        let documentHeight = scrollView.documentView?.bounds.height ?? 0
        let visibleHeight = scrollView.contentView.bounds.height
        guard documentHeight > visibleHeight else {
            return
        }

        let step = max(visibleHeight * 0.72, 120)
        let maxOffset = max(documentHeight - visibleHeight, 0)
        let currentOffset = scrollView.contentView.bounds.origin.y
        let targetOffset = min(max(currentOffset + direction * step, 0), maxOffset)
        guard abs(targetOffset - currentOffset) > 1 else {
            return
        }

        scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: targetOffset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}

private struct ReaderScrollViewResolver: NSViewRepresentable {
    @ObservedObject var controller: ReaderPageScrollController

    func makeNSView(context: Context) -> ReaderScrollViewResolverView {
        let view = ReaderScrollViewResolverView()
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: ReaderScrollViewResolverView, context: Context) {
        nsView.controller = controller
        nsView.resolveIfNeeded()
    }
}

private final class ReaderScrollViewResolverView: NSView {
    weak var controller: ReaderPageScrollController?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resolveIfNeeded()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        resolveIfNeeded()
    }

    func resolveIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            var candidate: NSView? = self
            while let current = candidate {
                if let scrollView = current.enclosingScrollView {
                    self.controller?.scrollView = scrollView
                    return
                }
                candidate = current.superview
            }
        }
    }
}

private struct ReaderTextBlockView: View {
    let text: String
    let textColor: Color
    let fontName: String
    let fontSize: Double
    let lineSpacing: Double

    var body: some View {
        Text(text)
            .foregroundColor(textColor)
            .font(.custom(fontName, size: fontSize))
            .lineSpacing(lineSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ReaderPageItemView: View {
    let item: ReaderPageItem
    let textColor: Color
    let fontName: String
    let fontSize: Double
    let lineSpacing: Double
    let maxImageHeight: Double

    var body: some View {
        switch item.kind {
        case .text:
            ReaderTextBlockView(
                text: item.text ?? "",
                textColor: textColor,
                fontName: fontName,
                fontSize: fontSize,
                lineSpacing: lineSpacing
            )
        case .image:
            if let path = item.imagePath {
                ReaderImageBlockView(imagePath: path, maxHeight: maxImageHeight)
            } else {
                EmptyView()
            }
        }
    }
}

private struct ReaderChapterBlockView: View {
    let block: ChapterBlock
    let textColor: Color
    let fontName: String
    let fontSize: Double
    let lineSpacing: Double

    var body: some View {
        switch block.kind {
        case .paragraph:
            ReaderTextBlockView(
                text: block.text ?? "",
                textColor: textColor,
                fontName: fontName,
                fontSize: fontSize,
                lineSpacing: lineSpacing
            )

        case .image:
            if let imagePath = block.imagePath {
                ReaderImageBlockView(imagePath: imagePath)
            } else {
                EmptyView()
            }
        }
    }
}

private struct ReaderImageBlockView: View {
    let imagePath: String
    var maxHeight: Double = 420

    var body: some View {
        Group {
            if let image = ReaderImageCache.shared.image(at: imagePath) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: maxHeight)
            } else {
                Text("图片加载失败")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private final class ReaderImageCache {
    static let shared = ReaderImageCache()

    private let cache = NSCache<NSString, NSImage>()

    func image(at path: String) -> NSImage? {
        if let cached = cache.object(forKey: path as NSString) {
            return cached
        }

        guard let image = NSImage(contentsOfFile: path) else {
            return nil
        }

        cache.setObject(image, forKey: path as NSString)
        return image
    }
}

private struct ChapterListSheet: View {
    @Environment(\.dismiss) private var dismiss
    let chapterTitles: [String]
    let currentChapterIndex: Int
    let warmedChapterOffsets: Set<Int>
    let onSelect: (Int) -> Void
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("章节目录")
                        .font(.headline)

                    Spacer()

                    Button("返回阅读") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                }

                TextField("搜索章节", text: $query)
                    .textFieldStyle(.roundedBorder)

                Text("已预热 \(warmedChapterOffsets.count) / \(chapterTitles.count)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)

            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !recommendedChapters.isEmpty {
                    Section("就近可跳转") {
                        ForEach(recommendedChapters, id: \.offset) { item in
                            chapterRow(item)
                        }
                    }
                }

                Section(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "全部章节" : "搜索结果") {
                    ForEach(filteredChapters, id: \.offset) { item in
                        chapterRow(item)
                    }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 520)
    }

    private var filteredChapters: [(offset: Int, title: String)] {
        let chapters = Array(chapterTitles.enumerated()).map { (offset: $0.offset, title: $0.element) }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            return chapters
        }

        return chapters.filter { item in
            item.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var recommendedChapters: [(offset: Int, title: String)] {
        Array(chapterTitles.enumerated())
            .map { (offset: $0.offset, title: $0.element) }
            .filter { item in
                item.offset == currentChapterIndex ||
                abs(item.offset - currentChapterIndex) <= 6 ||
                warmedChapterOffsets.contains(item.offset)
            }
            .sorted { lhs, rhs in
                let lhsWarm = warmedChapterOffsets.contains(lhs.offset)
                let rhsWarm = warmedChapterOffsets.contains(rhs.offset)
                if lhsWarm != rhsWarm {
                    return lhsWarm && !rhsWarm
                }

                let lhsDistance = abs(lhs.offset - currentChapterIndex)
                let rhsDistance = abs(rhs.offset - currentChapterIndex)
                if lhsDistance != rhsDistance {
                    return lhsDistance < rhsDistance
                }

                return lhs.offset < rhs.offset
            }
            .prefix(18)
            .map { $0 }
    }

    @ViewBuilder
    private func chapterRow(_ item: (offset: Int, title: String)) -> some View {
        Button {
            onSelect(item.offset)
        } label: {
            HStack(spacing: 10) {
                Text(item.title)
                    .lineLimit(1)

                Spacer()

                Text(warmedChapterOffsets.contains(item.offset) ? "已预热" : "预热中")
                    .font(.caption)
                    .foregroundColor(warmedChapterOffsets.contains(item.offset) ? .green : .secondary)

                if item.offset == currentChapterIndex {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct EPUBChapterWebView: NSViewRepresentable {
    let chapterURL: URL
    let readAccessURL: URL
    let neighborChapterURLs: [URL]
    let currentSourcePath: String?
    let fontSize: Double
    let textColorHex: String
    let onInternalNavigation: (String) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.enclosingScrollView?.drawsBackground = false
        webView.setValue(true, forKey: "allowsMagnification")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.currentSourcePath = currentSourcePath
        let renderSignature = [
            chapterURL.path,
            String(fontSize),
            textColorHex,
            "lightweight-v1",
        ].joined(separator: "|")

        guard context.coordinator.lastRenderSignature != renderSignature else {
            return
        }

        if context.coordinator.pendingRenderSignature == renderSignature {
            return
        }

        let renderedURL = renderedChapterURL(for: renderSignature)
        if FileManager.default.fileExists(atPath: renderedURL.path) {
            context.coordinator.pendingRenderSignature = nil
            context.coordinator.lastRenderSignature = renderSignature
            webView.loadFileURL(renderedURL, allowingReadAccessTo: readAccessURL)
            prewarmRenderedChapters()
            return
        }

        context.coordinator.pendingRenderSignature = renderSignature

        let chapterURL = chapterURL
        let readAccessURL = readAccessURL
        let fontSize = fontSize
        let textColorHex = textColorHex

        DispatchQueue.global(qos: .userInitiated).async {
            guard let rawHTML = try? String(contentsOf: chapterURL) else {
                DispatchQueue.main.async {
                    guard context.coordinator.pendingRenderSignature == renderSignature else {
                        return
                    }
                    context.coordinator.pendingRenderSignature = nil
                    context.coordinator.lastRenderSignature = renderSignature
                    webView.loadHTMLString("<html><body><p>EPUB 章节加载失败。</p></body></html>", baseURL: readAccessURL)
                }
                return
            }

            let lightweightHTML = makeLightweightRenderedHTML(
                from: rawHTML,
                chapterBaseURL: chapterURL.deletingLastPathComponent(),
                contentRootURL: readAccessURL,
                fontSize: fontSize,
                textColorHex: textColorHex
            )

            do {
                try FileManager.default.createDirectory(
                    at: renderedURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try lightweightHTML.write(to: renderedURL, atomically: true, encoding: .utf8)

                DispatchQueue.main.async {
                    guard context.coordinator.pendingRenderSignature == renderSignature else {
                        return
                    }
                    context.coordinator.pendingRenderSignature = nil
                    context.coordinator.lastRenderSignature = renderSignature
                    webView.loadFileURL(renderedURL, allowingReadAccessTo: readAccessURL)
                    prewarmRenderedChapters()
                }
            } catch {
                DispatchQueue.main.async {
                    guard context.coordinator.pendingRenderSignature == renderSignature else {
                        return
                    }
                    context.coordinator.pendingRenderSignature = nil
                    context.coordinator.lastRenderSignature = renderSignature
                    webView.loadHTMLString(lightweightHTML, baseURL: readAccessURL)
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            readAccessURL: readAccessURL,
            currentSourcePath: currentSourcePath,
            onInternalNavigation: onInternalNavigation
        )
    }

    private func wrapHTMLForReading(_ html: String, fontSize: Double, textColorHex: String, baseURL: URL) -> String {
        let injection = """
        <base href="\(baseURL.absoluteString)"/>
        <style type="text/css">
        html, body {
          background: transparent !important;
          color: \(textColorHex) !important;
          font-size: \(fontSize)px !important;
          line-height: 1.8 !important;
          margin: 0 !important;
          padding: 12px 16px 24px 16px !important;
          overflow-wrap: break-word !important;
        }
        img, svg, video {
          max-width: 100% !important;
          height: auto !important;
          display: block !important;
          margin: 0 auto 16px auto !important;
        }
        a {
          color: #8ec5ff !important;
          text-decoration: none !important;
        }
        </style>
        """

        if html.range(of: "</head>", options: .caseInsensitive) != nil {
            return html.replacingOccurrences(of: "</head>", with: "\(injection)</head>", options: .caseInsensitive)
        }

        if let htmlTagRange = html.range(of: "<html[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(
                in: htmlTagRange,
                with: "\(html[htmlTagRange])<head>\(injection)</head>"
            )
        }

        if let bodyTagRange = html.range(of: "<body[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(
                in: bodyTagRange,
                with: "<head>\(injection)</head>\(html[bodyTagRange])"
            )
        }

        return """
        <!DOCTYPE html>
        <html>
        <head>\(injection)</head>
        <body>\(html)</body>
        </html>
        """
    }

    private func makeStyleInjectionScript(fontSize: Double, textColorHex: String) -> String {
        let css = """
        html, body {
          background: transparent !important;
          color: \(textColorHex) !important;
          font-size: \(fontSize)px !important;
          line-height: 1.8 !important;
          margin: 0 !important;
          padding: 12px 16px 24px 16px !important;
          overflow-wrap: break-word !important;
        }
        img, svg, video {
          max-width: 100% !important;
          height: auto !important;
          display: block !important;
          margin: 0 auto 16px auto !important;
        }
        a {
          color: #8ec5ff !important;
          text-decoration: none !important;
        }
        """

        let cssLiteral = javaScriptStringLiteral(css)
        return """
        (() => {
          const styleId = 'invisible-reader-style';
          let styleElement = document.getElementById(styleId);
          if (!styleElement) {
            styleElement = document.createElement('style');
            styleElement.id = styleId;
            (document.head || document.documentElement).appendChild(styleElement);
          }
          styleElement.textContent = \(cssLiteral);
        })();
        """
    }

    private func javaScriptStringLiteral(_ text: String) -> String {
        guard
            let data = try? JSONSerialization.data(withJSONObject: [text]),
            let json = String(data: data, encoding: .utf8)
        else {
            return "\"\""
        }

        return String(json.dropFirst().dropLast())
    }

    private func makeLightweightRenderedHTML(
        from rawHTML: String,
        chapterBaseURL: URL,
        contentRootURL: URL,
        fontSize: Double,
        textColorHex: String
    ) -> String {
        var bodyHTML = extractBodyHTML(from: rawHTML)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<!--.*?-->"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<script\b[^>]*>.*?</script>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<style\b[^>]*>.*?</style>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<link\b[^>]*>"#, with: "", options: .regularExpression)
        bodyHTML = bodyHTML.replacingOccurrences(of: #"(?is)<meta\b[^>]*>"#, with: "", options: .regularExpression)

        let resolvedHTML = resolveResourceURLs(
            in: bodyHTML,
            chapterBaseURL: chapterBaseURL,
            contentRootURL: contentRootURL
        )
        let mediaExtraction = extractMediaBlocks(from: resolvedHTML)
        let renderedBody = renderLightweightBody(
            from: mediaExtraction.textWithPlaceholders,
            mediaBlocks: mediaExtraction.mediaBlocks
        )

        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8"/>
        <style type="text/css">
        html, body {
          background: transparent !important;
          color: \(textColorHex) !important;
          font-size: \(fontSize)px !important;
          line-height: 1.8 !important;
          margin: 0 !important;
          padding: 0 !important;
          overflow-wrap: break-word !important;
        }
        body {
          padding: 12px 16px 24px 16px !important;
        }
        p, h1, h2, h3, h4, h5, h6 {
          margin: 0 0 0.9em 0 !important;
        }
        .media-block {
          margin: 0 auto 16px auto !important;
          text-align: center !important;
        }
        img, svg, video {
          max-width: 100% !important;
          height: auto !important;
          display: inline-block !important;
        }
        a {
          color: #8ec5ff !important;
          text-decoration: none !important;
        }
        </style>
        </head>
        <body>\(renderedBody)</body>
        </html>
        """
    }

    private func extractBodyHTML(from html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<body[^>]*>(.*)</body>"#),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html)
        else {
            return html
        }

        return String(html[range])
    }

    private func extractMediaBlocks(from html: String) -> (textWithPlaceholders: String, mediaBlocks: [String]) {
        let patterns = [
            #"(?is)<svg\b.*?</svg>"#,
            #"(?is)<img\b[^>]*>"#,
            #"(?is)<video\b.*?</video>"#,
        ]

        var output = html
        var mediaBlocks: [String] = []

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }

            while true {
                let range = NSRange(output.startIndex..., in: output)
                guard let match = regex.firstMatch(in: output, range: range),
                      let matchRange = Range(match.range, in: output)
                else {
                    break
                }

                let placeholder = "[[[MEDIA_\(mediaBlocks.count)]]]"
                mediaBlocks.append(String(output[matchRange]))
                output.replaceSubrange(matchRange, with: placeholder)
            }
        }

        return (output, mediaBlocks)
    }

    private func renderLightweightBody(from html: String, mediaBlocks: [String]) -> String {
        var text = html
        let replacements: [(String, String)] = [
            (#"(?i)<br\s*/?>"#, "\n"),
            (#"(?i)</p>"#, "\n\n"),
            (#"(?i)</div>"#, "\n"),
            (#"(?i)</li>"#, "\n"),
            (#"(?i)</h[1-6]>"#, "\n\n"),
        ]

        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = decodeBasicHTMLEntities(in: text)
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)

        let tokenRegex = try? NSRegularExpression(pattern: #"\[\[\[MEDIA_(\d+)]]]"#)
        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = tokenRegex?.matches(in: text, range: nsRange) ?? []

        var htmlParts: [String] = []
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

            let prefix = String(text[currentIndex..<matchRange.lowerBound])
            htmlParts.append(renderParagraphs(from: prefix))
            htmlParts.append("<div class=\"media-block\">\(mediaBlocks[mediaIndex])</div>")
            currentIndex = matchRange.upperBound
        }

        htmlParts.append(renderParagraphs(from: String(text[currentIndex...])))
        return htmlParts.filter { !$0.isEmpty }.joined()
    }

    private func renderParagraphs(from text: String) -> String {
        let paragraphs = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .reduce(into: [String]()) { result, line in
                let value = String(line)
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result.append("\n")
                } else if result.last == "\n" || result.isEmpty {
                    result.append(value)
                } else {
                    result[result.count - 1] += "\n" + value
                }
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "\n" }

        return paragraphs.map { paragraph in
            let escaped = escapeHTML(paragraph).replacingOccurrences(of: "\n", with: "<br/>")
            return "<p>\(escaped)</p>"
        }.joined()
    }

    private func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func decodeBasicHTMLEntities(in text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    private func renderedChapterURL(for renderSignature: String) -> URL {
        let digest = SHA256.hash(data: Data(renderSignature.utf8))
            .compactMap { String(format: "%02x", $0) }
            .joined()

        return readAccessURL
            .appendingPathComponent(".rendered", isDirectory: true)
            .appendingPathComponent("\(digest).html")
    }

    private func prewarmRenderedChapters() {
        let neighborChapterURLs = neighborChapterURLs
        guard !neighborChapterURLs.isEmpty else {
            return
        }

        let readAccessURL = readAccessURL
        let fontSize = fontSize
        let textColorHex = textColorHex

        DispatchQueue.global(qos: .utility).async {
            for chapterURL in neighborChapterURLs {
                let renderSignature = [
                    chapterURL.path,
                    String(fontSize),
                    textColorHex,
                    "lightweight-v1",
                ].joined(separator: "|")
                let renderedURL = renderedChapterURL(for: renderSignature)
                if FileManager.default.fileExists(atPath: renderedURL.path) {
                    continue
                }

                guard let rawHTML = try? String(contentsOf: chapterURL) else {
                    continue
                }

                let lightweightHTML = makeLightweightRenderedHTML(
                    from: rawHTML,
                    chapterBaseURL: chapterURL.deletingLastPathComponent(),
                    contentRootURL: readAccessURL,
                    fontSize: fontSize,
                    textColorHex: textColorHex
                )

                do {
                    try FileManager.default.createDirectory(
                        at: renderedURL.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try lightweightHTML.write(to: renderedURL, atomically: true, encoding: .utf8)
                } catch {
                    continue
                }
            }
        }
    }

    private func resolveResourceURLs(in html: String, chapterBaseURL: URL, contentRootURL: URL) -> String {
        let patterns = [
            #"(?i)(<img[^>]*\ssrc\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<source[^>]*\ssrc\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<source[^>]*\ssrcset\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<link[^>]*\shref\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<object[^>]*\sdata\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<video[^>]*\sposter\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<embed[^>]*\ssrc\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<image[^>]*\shref\s*=\s*["'])([^"']+)(["'])"#,
            #"(?i)(<image[^>]*\sxlink:href\s*=\s*["'])([^"']+)(["'])"#,
        ]

        var output = html
        for pattern in patterns {
            if pattern.contains(#"\ssrcset\s*="#) {
                output = replacingSrcsetURLs(
                    in: output,
                    pattern: pattern,
                    chapterBaseURL: chapterBaseURL,
                    contentRootURL: contentRootURL
                )
            } else {
                output = replacingRelativeURLs(
                    in: output,
                    pattern: pattern,
                    chapterBaseURL: chapterBaseURL,
                    contentRootURL: contentRootURL
                )
            }
        }
        output = replacingCSSURLs(in: output, chapterBaseURL: chapterBaseURL, contentRootURL: contentRootURL)
        return output
    }

    private func replacingRelativeURLs(in html: String, pattern: String, chapterBaseURL: URL, contentRootURL: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return html
        }

        let nsRange = NSRange(html.startIndex..., in: html)
        let matches = regex.matches(in: html, range: nsRange)
        guard !matches.isEmpty else {
            return html
        }

        var output = html
        for match in matches.reversed() {
            guard
                let prefixRange = Range(match.range(at: 1), in: output),
                let urlRange = Range(match.range(at: 2), in: output),
                let suffixRange = Range(match.range(at: 3), in: output)
            else {
                continue
            }

            let originalURL = String(output[urlRange])
            guard let rewrittenURL = absoluteResourceURL(
                from: originalURL,
                chapterBaseURL: chapterBaseURL,
                contentRootURL: contentRootURL
            ) else {
                continue
            }

            let replacement = "\(output[prefixRange])\(rewrittenURL)\(output[suffixRange])"
            output.replaceSubrange(Range(match.range, in: output)!, with: replacement)
        }

        return output
    }

    private func replacingSrcsetURLs(in html: String, pattern: String, chapterBaseURL: URL, contentRootURL: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return html
        }

        let nsRange = NSRange(html.startIndex..., in: html)
        let matches = regex.matches(in: html, range: nsRange)
        guard !matches.isEmpty else {
            return html
        }

        var output = html
        for match in matches.reversed() {
            guard
                let prefixRange = Range(match.range(at: 1), in: output),
                let valueRange = Range(match.range(at: 2), in: output),
                let suffixRange = Range(match.range(at: 3), in: output)
            else {
                continue
            }

            let originalValue = String(output[valueRange])
            let rewrittenValue = rewriteSrcsetValue(
                originalValue,
                chapterBaseURL: chapterBaseURL,
                contentRootURL: contentRootURL
            )

            let replacement = "\(output[prefixRange])\(rewrittenValue)\(output[suffixRange])"
            output.replaceSubrange(Range(match.range, in: output)!, with: replacement)
        }

        return output
    }

    private func rewriteSrcsetValue(_ value: String, chapterBaseURL: URL, contentRootURL: URL) -> String {
        value
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { candidate -> String in
                let trimmedCandidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedCandidate.isEmpty else {
                    return String(candidate)
                }

                let parts = trimmedCandidate.split(
                    maxSplits: 1,
                    omittingEmptySubsequences: true,
                    whereSeparator: { $0.isWhitespace }
                )
                guard let rawURL = parts.first else {
                    return String(candidate)
                }

                let rewrittenURL = absoluteResourceURL(
                    from: String(rawURL),
                    chapterBaseURL: chapterBaseURL,
                    contentRootURL: contentRootURL
                ) ?? String(rawURL)

                if parts.count == 2 {
                    return "\(rewrittenURL) \(parts[1])"
                }
                return rewrittenURL
            }
            .joined(separator: ", ")
    }

    private func replacingCSSURLs(in html: String, chapterBaseURL: URL, contentRootURL: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)url\(\s*(['"]?)([^'")]+)\1\s*\)"#) else {
            return html
        }

        let nsRange = NSRange(html.startIndex..., in: html)
        let matches = regex.matches(in: html, range: nsRange)
        guard !matches.isEmpty else {
            return html
        }

        var output = html
        for match in matches.reversed() {
            guard
                let quoteRange = Range(match.range(at: 1), in: output),
                let valueRange = Range(match.range(at: 2), in: output)
            else {
                continue
            }

            let originalValue = String(output[valueRange])
            guard let rewrittenURL = absoluteResourceURL(
                from: originalValue,
                chapterBaseURL: chapterBaseURL,
                contentRootURL: contentRootURL
            ) else {
                continue
            }

            let quote = String(output[quoteRange])
            let replacement = "url(\(quote)\(rewrittenURL)\(quote))"
            output.replaceSubrange(Range(match.range, in: output)!, with: replacement)
        }

        return output
    }

    private func absoluteResourceURL(from path: String, chapterBaseURL: URL, contentRootURL: URL) -> String? {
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
            lowercasedPath.hasPrefix("file:") ||
            lowercasedPath.hasPrefix("javascript:") ||
            lowercasedPath.hasPrefix("mailto:")
        {
            return nil
        }

        let fragmentParts = trimmedPath.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let pathAndQuery = String(fragmentParts[0])
        let fragment = fragmentParts.count > 1 ? String(fragmentParts[1]) : nil

        let queryParts = pathAndQuery.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = String(queryParts[0])
        let query = queryParts.count > 1 ? String(queryParts[1]) : nil

        let baseURL = rawPath.hasPrefix("/") ? contentRootURL : chapterBaseURL
        let relativePath = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        let resolvedURL = URL(fileURLWithPath: relativePath, relativeTo: baseURL).standardizedFileURL

        var absoluteURL = resolvedURL.absoluteString
        if let query, !query.isEmpty {
            absoluteURL += "?\(query)"
        }
        if let fragment, !fragment.isEmpty {
            absoluteURL += "#\(fragment)"
        }

        return absoluteURL
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let readAccessURL: URL
        var currentSourcePath: String?
        var lastRenderSignature: String?
        var pendingRenderSignature: String?
        private let onInternalNavigation: (String) -> Void

        init(readAccessURL: URL, currentSourcePath: String?, onInternalNavigation: @escaping (String) -> Void) {
            self.readAccessURL = readAccessURL
            self.currentSourcePath = currentSourcePath
            self.onInternalNavigation = onInternalNavigation
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            guard
                navigationAction.navigationType == .linkActivated,
                navigationAction.targetFrame?.isMainFrame != false,
                url.isFileURL,
                url.path.hasPrefix(readAccessURL.path),
                let relativePath = normalizedRelativePath(for: url)
            else {
                decisionHandler(.allow)
                return
            }

            if relativePath == currentSourcePath {
                decisionHandler(.allow)
                return
            }

            onInternalNavigation(relativePath)
            decisionHandler(.cancel)
        }

        private func normalizedRelativePath(for url: URL) -> String? {
            let relativePath = String(url.path.dropFirst(readAccessURL.path.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

            guard !relativePath.isEmpty else {
                return nil
            }

            if relativePath.hasPrefix(".rendered/") {
                return String(relativePath.dropFirst(".rendered/".count))
            }

            return relativePath
        }
    }
}

private enum ReaderTextChunker {
    static func makeBlocks(from text: String, preferredBlockSize: Int = 1200) -> [String] {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return ["当前章节没有可显示内容。"]
        }

        let paragraphs = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !paragraphs.isEmpty else {
            return [normalized]
        }

        var blocks: [String] = []
        var buffer = ""

        func flushBuffer() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                blocks.append(trimmed)
            }
            buffer = ""
        }

        for paragraph in paragraphs {
            if paragraph.count > preferredBlockSize * 2 {
                flushBuffer()
                blocks.append(contentsOf: splitLongParagraph(paragraph, maxLength: preferredBlockSize))
                continue
            }

            if !buffer.isEmpty && buffer.count + paragraph.count + 2 > preferredBlockSize {
                flushBuffer()
            }

            if buffer.isEmpty {
                buffer = paragraph
            } else {
                buffer += "\n\n" + paragraph
            }
        }

        flushBuffer()
        return blocks.isEmpty ? [normalized] : blocks
    }

    private static func splitLongParagraph(_ paragraph: String, maxLength: Int) -> [String] {
        var result: [String] = []
        var current = ""

        for character in paragraph {
            current.append(character)
            if current.count >= maxLength, "。！？!?；;".contains(character) {
                result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
        }

        let remaining = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remaining.isEmpty {
            result.append(remaining)
        }

        return result.isEmpty ? [paragraph] : result
    }
}

private enum ReaderNativePaginator {
    static func makePages(from blocks: [ChapterBlock], fontName: String, fontSize: Double, lineSpacing: Double, windowFrame: WindowFrame) -> [ReaderPage] {
        guard !blocks.isEmpty else {
            return [.placeholder]
        }

        let usableWidth = max(windowFrame.width - 64, 220)
        let usableHeight = max(windowFrame.height - 92, 220)
        let itemSpacing = 16.0

        var pages: [ReaderPage] = []
        var currentItems: [ReaderPageItem] = []
        var currentHeight = 0.0

        let textMeasurer = ReaderTextMeasurer(
            fontName: fontName,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            width: usableWidth
        )

        func flushPage() {
            guard !currentItems.isEmpty else {
                return
            }
            pages.append(ReaderPage(items: currentItems))
            currentItems.removeAll(keepingCapacity: true)
            currentHeight = 0
        }

        for block in blocks {
            switch block.kind {
            case .image:
                flushPage()
                if let imagePath = block.imagePath {
                    pages.append(ReaderPage(items: [.init(kind: .image, text: nil, imagePath: imagePath)]))
                }

            case .paragraph:
                let text = block.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !text.isEmpty else {
                    continue
                }

                let segments = makeTextSegments(
                    from: text,
                    measurer: textMeasurer,
                    maxHeight: usableHeight
                )
                for segment in segments {
                    let segmentHeight = textMeasurer.height(for: segment)
                    let requiredHeight = currentHeight == 0 ? segmentHeight : currentHeight + itemSpacing + segmentHeight
                    if currentHeight > 0, requiredHeight > usableHeight {
                        flushPage()
                    }
                    currentItems.append(.init(kind: .text, text: segment, imagePath: nil))
                    currentHeight = currentHeight == 0 ? segmentHeight : currentHeight + itemSpacing + segmentHeight
                }
            }
        }

        flushPage()
        return pages.isEmpty ? [.placeholder] : pages
    }

    private static func makeTextSegments(from text: String, measurer: ReaderTextMeasurer, maxHeight: Double) -> [String] {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return []
        }

        if measurer.height(for: normalized) <= maxHeight {
            return [normalized]
        }

        let sentences = splitIntoSentences(normalized)
        guard sentences.count > 1 else {
            return splitByBinarySearch(normalized, measurer: measurer, maxHeight: maxHeight)
        }

        var segments: [String] = []
        var current = ""

        for sentence in sentences {
            let candidate = current.isEmpty ? sentence : current + sentence
            if !current.isEmpty, measurer.height(for: candidate) > maxHeight {
                segments.append(contentsOf: makeTextSegments(from: current, measurer: measurer, maxHeight: maxHeight))
                current = sentence
            } else {
                current = candidate
            }
        }

        if !current.isEmpty {
            segments.append(contentsOf: makeTextSegments(from: current, measurer: measurer, maxHeight: maxHeight))
        }

        return segments
    }

    private static func splitIntoSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""

        for character in text {
            current.append(character)
            if "。！？!?；;\n".contains(character) {
                result.append(current)
                current = ""
            }
        }

        if !current.isEmpty {
            result.append(current)
        }

        return result.isEmpty ? [text] : result
    }

    private static func splitByBinarySearch(_ text: String, measurer: ReaderTextMeasurer, maxHeight: Double) -> [String] {
        let characters = Array(text)
        var result: [String] = []
        var start = 0

        while start < characters.count {
            var low = start
            var high = characters.count
            var best = start + 1

            while low < high {
                let mid = (low + high) / 2
                let candidate = String(characters[start...mid])
                if measurer.height(for: candidate) <= maxHeight {
                    best = max(best, mid + 1)
                    low = mid + 1
                } else {
                    high = mid
                }
            }

            let segment = String(characters[start..<best]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !segment.isEmpty {
                result.append(segment)
            }
            start = best
        }

        return result.isEmpty ? [text] : result
    }
}

private struct ReaderTextMeasurer {
    let font: NSFont
    let paragraphStyle: NSMutableParagraphStyle
    let width: Double

    init(fontName: String, fontSize: Double, lineSpacing: Double, width: Double) {
        self.font = NSFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing
        paragraphStyle.lineBreakMode = .byWordWrapping
        self.paragraphStyle = paragraphStyle
        self.width = width
    }

    func height(for text: String) -> Double {
        guard !text.isEmpty else {
            return 0
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let rect = attributed.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(rect.height)
    }
}

private enum ReaderPaginator {
    static func makePages(from blocks: [String], fontSize: Double, windowFrame: WindowFrame) -> [String] {
        let usableWidth = max(windowFrame.width - 48, 180)
        let usableHeight = max(windowFrame.height - 120, 240)
        let approxCharsPerLine = max(Int(usableWidth / max(fontSize * 0.72, 8)), 10)
        let approxLinesPerPage = max(Int(usableHeight / max(fontSize + 10, 18)), 6)
        let approxCharsPerPage = max(approxCharsPerLine * approxLinesPerPage, 400)

        let text = blocks.joined(separator: "\n\n")
        guard !text.isEmpty else {
            return ["当前章节没有可显示内容。"]
        }

        var pages: [String] = []
        var current = ""

        for paragraph in text.components(separatedBy: "\n\n") {
            let piece = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty else {
                continue
            }

            if piece.count > approxCharsPerPage {
                if !current.isEmpty {
                    pages.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                    current = ""
                }
                pages.append(contentsOf: splitLongText(piece, maxLength: approxCharsPerPage))
                continue
            }

            let candidate = current.isEmpty ? piece : current + "\n\n" + piece
            if candidate.count > approxCharsPerPage, !current.isEmpty {
                pages.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = piece
            } else {
                current = candidate
            }
        }

        if !current.isEmpty {
            pages.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return pages.isEmpty ? [text] : pages
    }

    private static func splitLongText(_ text: String, maxLength: Int) -> [String] {
        var pages: [String] = []
        var current = ""

        for character in text {
            current.append(character)
            if current.count >= maxLength, "。！？!?；;\n".contains(character) {
                pages.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
        }

        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pages.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return pages
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private extension Color {
    init?(hex: String) {
        let normalized = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard normalized.count == 6, let value = Int(normalized, radix: 16) else {
            return nil
        }

        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
