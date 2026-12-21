import SwiftUI

let rankTypes: [(Int, String)] = [
    (101, "推荐"), (100, "完本"), (200, "巅峰"), (104, "口碑"),
    (111, "阅读"), (115, "高分"), (109, "追更"), (103, "热搜"), (146, "人气")
]

let categories: [(Int, String)] = [
    (7,"玄幻"),(1,"都市"),(12,"历史"),(19,"系统"),(751,"悬疑灵异"),(1092,"科幻"),
    (517,"修仙"),(37,"穿越"),(36,"重生"),(68,"末世"),(6,"奇幻"),(9,"仙侠"),
    (16,"武侠"),(127,"职场"),(52,"科技"),(257,"玄幻脑洞"),(262,"都市脑洞"),(383,"九叔"),
    (1219,"恐怖惊悚"),(81,"盗墓"),(746,"游戏体育"),(39,"二次元"),(538,"同人"),(1021,"都市爱情")
]

struct BookRow: View {
    let book: Book
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: URL(string: book.cover)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.secondary.opacity(0.15)
                        Image(systemName: "book.closed").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 56, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(book.name).font(.headline).lineLimit(1)
                Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if !book.category.isEmpty { Text(book.category) }
                    Text(book.statusText)
                    if !book.wordText.isEmpty { Text(book.wordText) }
                    if let s = Double(book.score), s > 0 { Text(String(format: "%.1f分", s)) }
                }
                .font(.caption).foregroundStyle(.secondary)
                if !book.abstract.isEmpty {
                    Text(book.abstract).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

struct BookListView: View {
    let title: String
    let loader: (Int) async throws -> [Book]
    @State private var books: [Book] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var ended = false

    var body: some View {
        Group {
            if books.isEmpty && loading {
                ProgressView()
            } else if books.isEmpty, let errorText = errorText {
                VStack(spacing: 12) {
                    Text(errorText).foregroundStyle(.secondary)
                    Button("重试") { Task { await load(reset: true) } }
                }
            } else {
                List {
                    ForEach(books) { book in
                        NavigationLink(value: book) { BookRow(book: book) }
                    }
                    if !ended {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .onAppear { Task { await load(reset: false) } }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(title)
        .navigationDestination(for: Book.self) { BookDetailView(book: $0) }
        .task { if books.isEmpty { await load(reset: true) } }
        .refreshable { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let offset = reset ? 0 : books.count
            let page = try await loader(offset)
            if reset {
                books = page
            } else {
                let ids = Set(books.map { $0.id })
                books += page.filter { !ids.contains($0.id) }
            }
            ended = page.isEmpty
            errorText = nil
        } catch {
            if books.isEmpty { errorText = error.localizedDescription }
        }
    }
}

struct HomeView: View {
    @State private var rankIndex = 0
    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(rankTypes.enumerated()), id: \.offset) { i, rank in
                        Button(rank.1 + "榜") { rankIndex = i }
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(rankIndex == i ? Color.accentColor : Color.secondary.opacity(0.15))
                            .foregroundStyle(rankIndex == i ? Color.white : Color.primary)
                            .clipShape(Capsule())
                    }
                    NavigationLink("分类") { CategoryGridView() }
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.15))
                        .foregroundStyle(Color.primary)
                        .clipShape(Capsule())
                }
                .padding(.horizontal).padding(.vertical, 8)
            }
            BookListView(title: "简果", loader: { offset in
                try await APIClient.shared.rankList(algoType: rankTypes[rankIndex].0, offset: offset)
            })
            .id(rankIndex)
        }
        .navigationTitle("简果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { SettingsView() } label: {
                    Image(systemName: "gearshape")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SearchView() } label: {
                    Image(systemName: "magnifyingglass")
                }
            }
        }
    }
}

struct CategoryGridView: View {
    private let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(categories, id: \.0) { cat in
                    NavigationLink(cat.1) {
                        BookListView(title: cat.1, loader: { offset in
                            try await APIClient.shared.categoryList(categoryId: cat.0, offset: offset)
                        })
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(Color.primary)
                }
            }
            .padding()
        }
        .navigationTitle("分类")
    }
}

struct SearchView: View {
    @State private var query = ""
    @State private var submitted = ""
    @AppStorage("showSearchHistory") private var showHistory = true
    @State private var history: [String] =
        UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []

    private func submit(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        submitted = q
        history.removeAll { $0 == q }
        history.insert(q, at: 0)
        history = Array(history.prefix(20))
        UserDefaults.standard.set(history, forKey: "searchHistory")
    }

    var body: some View {
        Group {
            if submitted.isEmpty {
                if showHistory && !history.isEmpty {
                    List {
                        Section {
                            ForEach(history, id: \.self) { item in
                                Button(item) { query = item; submit(item) }
                                    .foregroundStyle(.primary)
                            }
                            .onDelete { offsets in
                                history.remove(atOffsets: offsets)
                                UserDefaults.standard.set(history, forKey: "searchHistory")
                            }
                        } header: {
                            HStack {
                                Text("搜索历史")
                                Spacer()
                                Button("清空") {
                                    history = []
                                    UserDefaults.standard.removeObject(forKey: "searchHistory")
                                }
                                .font(.footnote)
                            }
                        }
                    }
                    .listStyle(.plain)
                } else {
                    ContentUnavailableView("搜索小说", systemImage: "magnifyingglass",
                                           description: Text("输入书名或作者"))
                }
            } else {
                BookListView(title: "搜索", loader: { offset in
                    try await APIClient.shared.search(submitted, offset: offset)
                })
                .id(submitted)
            }
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "书名 / 作者")
        .onSubmit(of: .search) { submit(query) }
        .onChange(of: query) { _, new in
            if new.isEmpty { submitted = "" }
        }
    }
}

struct ShelfView: View {
    @EnvironmentObject private var shelf: ShelfStore
    var body: some View {
        Group {
            if shelf.entries.isEmpty {
                ContentUnavailableView("书架是空的", systemImage: "bookmark",
                                       description: Text("在书城或搜索里找书，加入书架"))
            } else {
                List {
                    ForEach(shelf.entries) { entry in
                        NavigationLink { ShelfReaderView(entry: entry) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                BookRow(book: entry.book)
                                if !entry.chapterTitle.isEmpty {
                                    Text("读到：\(entry.chapterTitle)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { shelf.remove(shelf.entries[i].book.id) }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("书架")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { SettingsView() } label: {
                    Image(systemName: "gearshape")
                }
            }
        }
    }
}

/// 书架点开：拉目录后直达上次阅读的章节页
struct ShelfReaderView: View {
    let entry: ShelfEntry
    @State private var chapters: [Chapter] = []
    @State private var errorText: String?
    var body: some View {
        Group {
            if !chapters.isEmpty {
                ReaderView(book: entry.book, chapters: chapters,
                           startIndex: min(entry.chapterIndex, chapters.count - 1),
                           startPage: entry.pageIndex ?? 0)
            } else if let errorText {
                ContentUnavailableView("加载失败", systemImage: "exclamationmark.triangle",
                                       description: Text(errorText))
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                chapters = try await APIClient.shared.directory(bookId: entry.book.id).chapters
                if chapters.isEmpty { errorText = "目录为空" }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

struct BookDetailView: View {
    @EnvironmentObject private var shelf: ShelfStore
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @State private var detail: Book?
    @State private var chapters: [Chapter] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var showAllChapters = false

    private var shown: Book { detail ?? book }
    private var startIndex: Int { shelf.entry(book.id)?.chapterIndex ?? 0 }

    var body: some View {
        List {
            Section {
                BookRow(book: shown)
                if !shown.abstract.isEmpty {
                    Text(shown.abstract).font(.subheadline)
                }
                if !shown.lastChapterTitle.isEmpty {
                    Text("最新：\(shown.lastChapterTitle)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    if !chapters.isEmpty {
                        NavigationLink {
                            ReaderView(book: shown, chapters: chapters,
                                       startIndex: min(startIndex, chapters.count - 1))
                        } label: {
                            Text(startIndex > 0 ? "继续阅读" : "开始阅读")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button(shelf.contains(book.id) ? "已在书架" : "加入书架") {
                        if shelf.contains(book.id) {
                            shelf.remove(book.id)
                        } else {
                            shelf.add(shown)
                        }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                }
            }
            Section("目录\(chapters.isEmpty ? "" : "（\(chapters.count)章）")") {
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let errorText = errorText {
                    VStack(spacing: 8) {
                        Text(errorText).foregroundStyle(.secondary)
                        Button("重试") { Task { await load() } }
                    }
                } else {
                    let list = showAllChapters ? chapters : Array(chapters.prefix(50))
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, chapter in
                        NavigationLink {
                            ReaderView(book: shown, chapters: chapters, startIndex: i)
                        } label: {
                            HStack {
                                Text(chapter.title).lineLimit(1)
                                Spacer()
                                if chapter.wordNumber > 0 {
                                    Text("\(chapter.wordNumber)字")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if !showAllChapters && chapters.count > 50 {
                        Button("显示全部 \(chapters.count) 章") { showAllChapters = true }
                    }
                }
            }
        }
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await APIClient.shared.directory(bookId: book.id)
            if let b = result.book, !b.name.isEmpty {
                var merged = b
                if merged.cover.isEmpty { merged.cover = book.cover }
                if merged.abstract.isEmpty { merged.abstract = book.abstract }
                detail = merged
            }
            chapters = result.chapters
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

enum ReaderTheme: Int, CaseIterable {
    case white, sepia, dark
    var name: String {
        switch self { case .white: return "白色"; case .sepia: return "护眼"; case .dark: return "夜间" }
    }
    var background: Color {
        switch self {
        case .white: return Color.white
        case .sepia: return Color(red: 0.96, green: 0.91, blue: 0.82)
        case .dark: return Color.black
        }
    }
    var foreground: Color {
        switch self {
        case .white: return Color.black
        case .sepia: return Color(red: 0.25, green: 0.2, blue: 0.15)
        case .dark: return Color(red: 0.85, green: 0.85, blue: 0.85)
        }
    }
}

struct ReaderView: View {
    @EnvironmentObject private var shelf: ShelfStore
    let book: Book
    let chapters: [Chapter]
    @State private var index: Int
    @State private var paragraphs: [String] = []
    @State private var neighborParagraphs: [Int: [String]] = [:]
    @State private var loading = true
    @State private var errorText: String?
    @State private var showControls = false
    @State private var page = 0
    @State private var pendingLastPage = false
    @State private var pageDirection = 1
    @State private var hideTask: Task<Void, Never>?
    @State private var showSpacing = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("readerFontSize") private var fontSize: Double = 19
    @AppStorage("readerTheme") private var themeRaw: Int = 0
    @AppStorage("readerLineSpacing") private var lineSpacingFactor: Double = 0.45
    @AppStorage("readerParagraphSpacing") private var paragraphSpacingLines: Double = 1
    @AppStorage("readerPageMode") private var pageModeRaw: Int = 0
    @AppStorage("readerMargin") private var margin: Double = 20
    @State private var showCatalog = false
    @State private var brightness: Double = Double(UIScreen.main.brightness)

    init(book: Book, chapters: [Chapter], startIndex: Int, startPage: Int = 0) {
        self.book = book
        self.chapters = chapters
        _index = State(initialValue: startIndex)
        _page = State(initialValue: startPage)
    }

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .white }
    private var chapter: Chapter? { chapters.indices.contains(index) ? chapters[index] : nil }

    // 按字号和可用区域估算分页（中文按全角字宽）
    private func pages(width: CGFloat, height: CGFloat) -> [String] {
        pages(paragraphs: paragraphs, title: chapter?.title, width: width, height: height)
    }

    private func pages(paragraphs: [String], title: String?,
                       width: CGFloat, height: CGFloat) -> [String] {
        let charsPerLine = max(8, Int((width - margin * 2) / fontSize))
        let lineHeight = fontSize * (1.2 + lineSpacingFactor)
        let linesPerPage = max(6, Int((height - 48) / lineHeight))
        var lines: [String] = []
        if let title, !title.isEmpty {
            lines.append(title)
            lines.append("")
        }
        for p in paragraphs {
            let text = "　　" + p
            var rest = Substring(text)
            while !rest.isEmpty {
                lines.append(String(rest.prefix(charsPerLine)))
                rest = rest.dropFirst(charsPerLine)
            }
            for _ in 0..<Int(paragraphSpacingLines.rounded()) { lines.append("") }
        }
        if lines.isEmpty { return [""] }
        var result: [String] = []
        var i = 0
        while i < lines.count {
            result.append(lines[i..<min(i + linesPerPage, lines.count)].joined(separator: "\n"))
            i += linesPerPage
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let pageTexts = pages(width: geo.size.width, height: geo.size.height)
            let _ = DispatchQueue.main.async { currentPageCount = pageTexts.count }
            let prevTexts = neighborParagraphs[index - 1].map {
                pages(paragraphs: $0, title: chapters[index - 1].title,
                      width: geo.size.width, height: geo.size.height)
            } ?? []
            let nextTexts = neighborParagraphs[index + 1].map {
                pages(paragraphs: $0, title: chapters[index + 1].title,
                      width: geo.size.width, height: geo.size.height)
            } ?? []
            let allTexts = prevTexts + pageTexts + nextTexts
            let globalPage = Binding(
                get: { prevTexts.count + min(page, max(0, pageTexts.count - 1)) },
                set: { newGlobal in
                    if newGlobal < prevTexts.count {
                        index -= 1
                        page = newGlobal
                        Task { await load() }
                    } else if newGlobal >= prevTexts.count + pageTexts.count {
                        index += 1
                        page = newGlobal - prevTexts.count - pageTexts.count
                        Task { await load() }
                    } else {
                        page = newGlobal - prevTexts.count
                    }
                })
            ZStack {
                theme.background.ignoresSafeArea()
                if loading {
                    ProgressView()
                } else if let errorText = errorText {
                    VStack(spacing: 12) {
                        Text(errorText).foregroundStyle(theme.foreground)
                        Button("重试") { Task { await load() } }
                    }
                } else {
                    if pageModeRaw == 2 {
                        ScrollView {
                            Text(paragraphs.map { "　　" + $0 }.joined(separator: "\n"))
                                .font(.system(size: fontSize))
                                .lineSpacing(fontSize * lineSpacingFactor)
                                .foregroundStyle(theme.foreground)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .padding(.horizontal, margin)
                                .padding(.vertical, 36)
                        }
                        .id(index)
                    } else if pageModeRaw == 1 {
                        Text(pageTexts[min(page, pageTexts.count - 1)])
                            .font(.system(size: fontSize))
                            .lineSpacing(fontSize * lineSpacingFactor)
                            .foregroundStyle(theme.foreground)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: .topLeading)
                            .padding(.horizontal, margin)
                            .padding(.vertical, 16)
                            .id("\(index)-\(page)")
                            .transition(.asymmetric(
                                insertion: .move(edge: pageDirection > 0 ? .trailing : .leading),
                                removal: .move(edge: pageDirection > 0 ? .leading : .trailing)))
                    } else {
                        PageCurlView(pageTexts: allTexts, page: globalPage,
                                     fontSize: fontSize,
                                     lineSpacing: fontSize * lineSpacingFactor,
                                     foreground: UIColor(theme.foreground),
                                     background: UIColor(theme.background),
                                     controlsShown: showControls,
                                     onTap: { location in
                                         handleTap(location, size: geo.size,
                                                   total: pageTexts.count)
                                     })
                            .id(index)
                    }
                    if !showControls {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("\(min(page, pageTexts.count - 1) + 1)/\(pageTexts.count)")
                        }
                        .font(.caption2)
                        .foregroundStyle(theme.foreground.opacity(0.45))
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                    }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                if pageModeRaw != 0 {
                    handleTap(location, size: geo.size, total: pageTexts.count)
                }
            }
            .onChange(of: loading) { _, isLoading in
                if !isLoading && pendingLastPage {
                    page = max(0, pageTexts.count - 1)
                    pendingLastPage = false
                }
            }
            .onChange(of: fontSize) { _, _ in
                page = min(page, max(0, pageTexts.count - 1))
            }
        }
        .navigationTitle(chapter?.title ?? book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(!showControls)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .top) {
            if !showControls {
            Text(chapter?.title ?? "")
                .font(.caption)
                .foregroundStyle(theme.foreground.opacity(0.5))
                .lineLimit(1)
                .padding(.top, 6)
                .padding(.horizontal, 70)
            }
        }
        .overlay(alignment: .topLeading) {
            if showControls {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .font(.title3)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.leading, 16)
                .padding(.top, 8)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if showControls {
                VStack(spacing: 4) {
                    Slider(value: Binding(
                        get: { Double(page) },
                        set: { page = Int($0.rounded()) }),
                        in: 0...Double(max(1, currentPageCount - 1)), step: 1)
                    Text("第 \(page + 1)/\(currentPageCount) 页")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 16)
                .padding(.bottom, 84)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showControls {
                HStack(spacing: 20) {
                    Button { showCatalog = true } label: {
                        Image(systemName: "list.bullet")
                    }
                    Button { toggleBookmark() } label: {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    }
                    Button { showSpacing = true } label: {
                        Image(systemName: "textformat.size")
                    }
                }
                .font(.title3)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.trailing, 16)
                .padding(.bottom, 28)
                .transition(.opacity)
            }
        }
        .task { await load() }
        .onChange(of: page) { _, _ in
            if let chapter {
                shelf.updateProgress(book: book, chapterIndex: index,
                                     chapterTitle: chapter.title, pageIndex: page)
            }
        }
        .onDisappear { hideTask?.cancel() }
        .sheet(isPresented: $showCatalog) {
            CatalogView(book: book, chapters: chapters, currentIndex: index) { target in
                showCatalog = false
                go(target)
            } onBookmark: { bm in
                showCatalog = false
                if bm.chapterIndex == index {
                    page = bm.pageIndex
                } else {
                    go(bm.chapterIndex)
                    page = bm.pageIndex
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSpacing) {
            SpacingSettingsView(fontSize: $fontSize, themeRaw: $themeRaw,
                                lineSpacingFactor: $lineSpacingFactor,
                                paragraphSpacingLines: $paragraphSpacingLines,
                                pageModeRaw: $pageModeRaw, margin: $margin,
                                brightness: $brightness)
                .presentationDetents([.height(620)])
                .presentationDragIndicator(.visible)
        }
    }

    @State private var currentPageCount = 1
    @State private var lastToggleAt = Date.distantPast

    private var isBookmarked: Bool {
        BookmarkStore.list(book.id).contains {
            $0.chapterIndex == index && $0.pageIndex == page
        }
    }

    private func toggleBookmark() {
        BookmarkStore.toggle(bookId: book.id, chapterIndex: index,
                             chapterTitle: chapter?.title ?? "", pageIndex: page)
    }

    private func handleTap(_ location: CGPoint, size: CGSize, total: Int) {
        if Date().timeIntervalSince(lastToggleAt) < 0.4 { return }
        if showControls {
            let inBack = location.x < 90 && location.y < 110
            let inTools = location.x > size.width - 220
                && location.y > size.height - 110
            // 进度条在底部胶囊上方一整条，点它跳页不要误触沉浸
            let inSlider = location.y > size.height - 165
                && location.y < size.height - 75
            if inBack || inTools || inSlider { return }
            toggleControls()
            return
        }
        // 中央呼出区优先判定，绝不翻页
        if location.x > size.width * 0.3, location.x < size.width * 0.7,
           location.y > size.height * 0.25, location.y < size.height * 0.75 {
            toggleControls()
            return
        }
        let col = location.x < size.width / 3 ? 0
            : (location.x > size.width * 2 / 3 ? 2 : 1)
        let row = location.y < size.height / 3 ? 0
            : (location.y > size.height * 2 / 3 ? 2 : 1)
        if row == 2 {
            turnPage(1, total: total)
        } else if col == 0 {
            turnPage(-1, total: total)
        } else if col == 2 {
            turnPage(1, total: total)
        } else {
            toggleControls()
        }
    }

    private func toggleControls() {
        withAnimation { showControls.toggle() }
        hideTask?.cancel()
        if showControls {
            hideTask = Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled {
                    withAnimation { showControls = false }
                }
            }
        }
    }

    private func turnPage(_ delta: Int, total: Int) {
        pageDirection = delta > 0 ? 1 : -1
        let next = page + delta
        if next < 0 {
            if index > 0 { go(index - 1, toLastPage: true) }
        } else if next >= total {
            if index < chapters.count - 1 { go(index + 1) }
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { page = next }
        }
    }

    private func go(_ newIndex: Int, toLastPage: Bool = false) {
        guard chapters.indices.contains(newIndex) else { return }
        index = newIndex
        page = 0
        pendingLastPage = toLastPage
        Task { await load() }
    }

    private func load() async {
        guard let chapter = chapter else { return }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            paragraphs = try await APIClient.shared.chapterContent(itemId: chapter.id)
            neighborParagraphs = [:]
            for neighbor in [index - 1, index + 1] where chapters.indices.contains(neighbor) {
                if let paras = try? await APIClient.shared.chapterContent(
                    itemId: chapters[neighbor].id) {
                    neighborParagraphs[neighbor] = paras
                }
            }
            shelf.updateProgress(book: book, chapterIndex: index, chapterTitle: chapter.title, pageIndex: page)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 设置

struct SettingsView: View {
    @AppStorage(ChapterCache.limitKey) private var cacheLimitMB: Int = 200
    @AppStorage("showSearchHistory") private var showSearchHistory = true
    @State private var cacheBytes: Int64 = 0
    @State private var showCleared = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section("缓存") {
                Picker("缓存上限", selection: $cacheLimitMB) {
                    Text("50 MB").tag(50)
                    Text("100 MB").tag(100)
                    Text("200 MB").tag(200)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
                .onChange(of: cacheLimitMB) { _, _ in
                    ChapterCache.trim()
                    cacheBytes = ChapterCache.totalBytes()
                }
                LabeledContent("当前缓存",
                               value: ByteCountFormatter.string(
                                   fromByteCount: cacheBytes, countStyle: .file))
                Button("清理缓存", role: .destructive) {
                    ChapterCache.clear()
                    cacheBytes = ChapterCache.totalBytes()
                    showCleared = true
                }
            }
            Section("搜索") {
                Toggle("显示搜索历史", isOn: $showSearchHistory)
            }
            Section("关于") {
                LabeledContent("简果", value: version)
                Text("纯小说阅读器，无短剧、无登录。内容来自红果/番茄小说后端，仅供个人阅读。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { cacheBytes = ChapterCache.totalBytes() }
        .alert("缓存已清理", isPresented: $showCleared) {
            Button("好", role: .cancel) {}
        }
    }
}

// MARK: - 仿真翻页（系统 pageCurl，跟手卷页，可跨章）

struct PageCurlView: UIViewControllerRepresentable {
    let pageTexts: [String]
    @Binding var page: Int
    let fontSize: Double
    let lineSpacing: Double
    let foreground: UIColor
    let background: UIColor
    var controlsShown = false
    var onTap: ((CGPoint) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let vc = UIPageViewController(transitionStyle: .pageCurl,
                                      navigationOrientation: .horizontal)
        vc.dataSource = context.coordinator
        vc.delegate = context.coordinator
        vc.isDoubleSided = false
        let start = min(page, max(0, pageTexts.count - 1))
        vc.setViewControllers([context.coordinator.makePage(start)],
                              direction: .forward, animated: false)
        context.coordinator.current = start
        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = true
        tap.delegate = context.coordinator
        vc.view.addGestureRecognizer(tap)
        return vc
    }

    func updateUIViewController(_ vc: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        // 呼出状态禁用卷页手势，让右滑返回和按钮可用
        for recognizer in vc.gestureRecognizers {
            // pageCurl 自带点按翻页手势（左右点按翻页），必须禁用，
            // 点按分区由我们自己的手势处理；只保留拖拽卷页
            if recognizer is UITapGestureRecognizer {
                recognizer.isEnabled = false
            } else {
                recognizer.isEnabled = !controlsShown
                recognizer.delegate = context.coordinator
            }
        }
        vc.navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        vc.navigationController?.interactivePopGestureRecognizer?.delegate = nil
        let target = min(page, max(0, pageTexts.count - 1))
        guard target != context.coordinator.current,
              !context.coordinator.animating else { return }
        let direction: UIPageViewController.NavigationDirection =
            target > context.coordinator.current ? .forward : .reverse
        context.coordinator.animating = true
        vc.setViewControllers([context.coordinator.makePage(target)],
                              direction: direction, animated: true) { _ in
            context.coordinator.current = target
            context.coordinator.animating = false
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource,
                             UIPageViewControllerDelegate,
                             UIGestureRecognizerDelegate {
        var parent: PageCurlView
        var current = 0
        var animating = false
        init(_ parent: PageCurlView) { self.parent = parent }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            parent.onTap?(recognizer.location(in: recognizer.view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
            -> Bool { true }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer)
            -> Bool {
            if gestureRecognizer is UITapGestureRecognizer { return true }
            guard let view = gestureRecognizer.view else { return true }
            let location = gestureRecognizer.location(in: view)
            let inCenter = location.x > view.bounds.width * 0.3
                && location.x < view.bounds.width * 0.7
                && location.y > view.bounds.height * 0.25
                && location.y < view.bounds.height * 0.75
            return !inCenter
        }

        func makePage(_ index: Int) -> UIViewController {
            let vc = UIViewController()
            vc.view.backgroundColor = parent.background
            let label = UILabel()
            label.numberOfLines = 0
            label.textColor = parent.foreground
            let style = NSMutableParagraphStyle()
            style.lineSpacing = parent.lineSpacing
            label.attributedText = NSAttributedString(
                string: parent.pageTexts.indices.contains(index) ? parent.pageTexts[index] : "",
                attributes: [.font: UIFont.systemFont(ofSize: parent.fontSize),
                             .paragraphStyle: style])
            label.translatesAutoresizingMaskIntoConstraints = false
            vc.view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 20),
                label.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -20),
                label.topAnchor.constraint(equalTo: vc.view.topAnchor, constant: 16),
            ])
            vc.view.tag = index
            return vc
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerBefore viewController: UIViewController)
            -> UIViewController? {
            let i = viewController.view.tag
            return i > 0 ? makePage(i - 1) : nil
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerAfter viewController: UIViewController)
            -> UIViewController? {
            let i = viewController.view.tag
            return i < parent.pageTexts.count - 1 ? makePage(i + 1) : nil
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController],
                                transitionCompleted completed: Bool) {
            guard completed,
                  let vc = pageViewController.viewControllers?.first else { return }
            current = vc.view.tag
            if parent.page != current { parent.page = current }
        }
    }
}

// MARK: - 间距设置面板

struct SpacingSettingsView: View {
    @Binding var fontSize: Double
    @Binding var themeRaw: Int
    @Binding var lineSpacingFactor: Double
    @Binding var paragraphSpacingLines: Double
    @Binding var pageModeRaw: Int
    @Binding var margin: Double
    @Binding var brightness: Double
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                }
                Spacer()
                Text("阅读设置").font(.headline)
                Spacer()
                Button("重置") {
                    fontSize = 19
                    lineSpacingFactor = 0.45
                    paragraphSpacingLines = 1
                }
                .foregroundStyle(.secondary)
            }
            .padding()
            Divider()
            VStack(alignment: .leading, spacing: 28) {
                spacingRow(title: "字体大小", value: $fontSize,
                           range: 14...28, step: 1)
                spacingRow(title: "行间距", value: $lineSpacingFactor,
                           range: 0.1...1.0, step: 0.1)
                spacingRow(title: "段间距", value: $paragraphSpacingLines,
                           range: 0...3, step: 0.5)
                spacingRow(title: "页边距", value: $margin,
                           range: 8...48, step: 4)
                spacingRow(title: "亮度", value: $brightness,
                           range: 0.05...1, step: 0.05)
                    .onChange(of: brightness) { _, v in
                        UIScreen.main.brightness = CGFloat(v)
                    }
                VStack(alignment: .leading, spacing: 10) {
                    Text("翻页方式")
                    Picker("翻页方式", selection: $pageModeRaw) {
                        Text("仿真").tag(0)
                        Text("平移").tag(1)
                        Text("滚动").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("主题")
                    Picker("主题", selection: $themeRaw) {
                        ForEach(ReaderTheme.allCases, id: \.rawValue) { t in
                            Text(t.name).tag(t.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding()
            Divider()
            Button("关闭") { dismiss() }
                .frame(maxWidth: .infinity)
                .padding()
        }
    }

    private func spacingRow(title: String, value: Binding<Double>,
                            range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
            HStack(spacing: 12) {
                Text("小").foregroundStyle(.secondary)
                Slider(value: value, in: range, step: step)
                Text("大").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 目录与书签

struct CatalogView: View {
    let book: Book
    let chapters: [Chapter]
    let currentIndex: Int
    let onSelect: (Int) -> Void
    let onBookmark: (Bookmark) -> Void
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("目录").tag(0)
                Text("书签").tag(1)
            }
            .pickerStyle(.segmented)
            .padding()
            if tab == 0 {
                ScrollViewReader { proxy in
                    List(Array(chapters.enumerated()), id: \.offset) { i, ch in
                        Button {
                            onSelect(i)
                        } label: {
                            HStack {
                                Text(ch.title)
                                    .foregroundStyle(i == currentIndex
                                                     ? Color.accentColor : .primary)
                                if i == currentIndex {
                                    Spacer()
                                    Image(systemName: "book.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .id(i)
                    }
                    .listStyle(.plain)
                    .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
                }
            } else {
                let marks = BookmarkStore.list(book.id)
                if marks.isEmpty {
                    ContentUnavailableView("暂无书签", systemImage: "bookmark",
                                           description: Text("阅读时点右下角书签按钮添加"))
                } else {
                    List(marks) { bm in
                        Button {
                            onBookmark(bm)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(bm.chapterTitle).foregroundStyle(.primary)
                                Text("第 \(bm.pageIndex + 1) 页")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
    }
}
