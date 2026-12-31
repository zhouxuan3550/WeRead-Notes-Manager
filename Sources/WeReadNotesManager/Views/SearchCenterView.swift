import SwiftUI

struct SearchScope: Equatable {
    let query: String
    let book: UUID?
    let chapter: String
    let tag: String?
    let thoughts: Bool
    let favorites: Bool
    let browseAll: Bool

    var hasFilters: Bool { book != nil || chapter != "全部" || tag != nil || thoughts || favorites }
    var isIdle: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasFilters && !browseAll }
}

struct SearchCenterView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette
    @State private var selectedBookID: UUID?
    @State private var tagID: String?
    @State private var selectedChapter = "全部"
    private var onlyThoughts: Bool {
        get { appVM.searchThoughtsOnly }
        nonmutating set { appVM.searchThoughtsOnly = newValue }
    }
    @State private var onlyFavorites = false

    @State var filters = false
    @State private var browseAll = false
    @State private var selecting = false
    @State private var cursor: UUID?
    @State private var preview = false
    @FocusState private var typing: Bool
    @FocusState private var browsing: Bool

    private func activate(_ note: ReadingNote, in order: [ReadingNote], command: Bool = false) {
        cursor = note.id
        if selecting || command {
            selecting = true
            appVM.pick(note.id, selected: !appVM.picks.contains(note.id))
        } else { open(note, in: order) }
    }

    private func open(_ note: ReadingNote, in order: [ReadingNote]) {
        preview = false
        appVM.selectedBook = note.book
        appVM.openNote(note, in: order)
    }

    @State private var confirmLibrary = false
    @State private var semantic = false
    @State private var searching = false
    @State private var ranked: [ReadingNote] = []
    private var scope: SearchScope {
        SearchScope(query: appVM.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                    book: selectedBookID, chapter: selectedChapter, tag: tagID,
                    thoughts: onlyThoughts, favorites: onlyFavorites, browseAll: browseAll)
    }
    private var useRanking: Bool { semantic && !scope.query.isEmpty }
    private struct Request: Equatable {
        let scope: SearchScope
        let version: Int
        let semantic: Bool
    }

    var body: some View {
        let request = Request(scope: scope, version: appVM.booksVersion, semantic: semantic)
        let results = scope.isIdle ? [] : (useRanking ? ranked : candidates(query: scope.query))
        let groups = groupedResults(results)
        let ordered = groups.flatMap(\.notes)
        VStack(spacing: 0) {
            header(ordered)
            if scope.isIdle {
                if !filters { suggestions }
                Spacer(minLength: 0)
            } else if searching {
                ProgressView("在本机查找相关书摘…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                VStack(spacing: 16) {
                    ReadingEmpty(title: appVM.allNotes.isEmpty ? "还没有可搜索的书摘" : "没有匹配结果", icon: "magnifyingglass")
                        .frame(height: 124)
                    if !semantic && !scope.query.isEmpty && !appVM.allNotes.isEmpty {
                        Button("试试语义搜索", systemImage: "sparkle.magnifyingglass") { semantic = true }.buttonStyle(.link)
                    }
                    Button("重新搜索") { resetSearch() }.flatActionButton(height: 32)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(groups, id: \.book.id) { group in
                            Section {
                                ForEach(group.notes) { note in
                                    HStack {
                                        if selecting {
                                            Toggle("选择书摘", isOn: Binding(get: { appVM.picks.contains(note.id) },
                                            set: { appVM.pick(note.id, selected: $0) }))
                                            .labelsHidden().toggleStyle(.checkbox)
                                        }
                                        SearchResultRow(note: note, query: scope.query, preferThought: onlyThoughts) {
                                            activate(note, in: ordered, command: NSEvent.modifierFlags.contains(.command))
                                        }.draggable(note.id.uuidString)
                                    }.id(note.id)
                                    .listRowBackground(cursor == note.id ? palette.selectionBackground : Color.clear)
                                    .contextMenu {
                                        Button(appVM.picks.contains(note.id) ? "移出所选" : "加入所选") {
                                            selecting = true
                                            appVM.pick(note.id, selected: !appVM.picks.contains(note.id))
                                        }
                                    }
                                }
                            } header: {
                                HStack(spacing: 8) {
                                    Image(systemName: "book.closed").foregroundStyle(palette.brandBrown)
                                    Text(group.book.title).lineLimit(1)
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Text("\(group.notes.count) 条")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }.padding(.vertical, 6).textCase(nil)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .readingColumn()
                    .focusable().focused($browsing)
                    .onChange(of: cursor) { if let cursor { proxy.scrollTo(cursor, anchor: .center) } }
                    .onKeyPress(keys: [.upArrow, .downArrow, .space, .return, .escape]) { press in
                        guard browsing, !ordered.isEmpty else { return .ignored }
                        let i = ordered.firstIndex { $0.id == cursor } ?? 0
                        switch press.key {
                        case .return: activate(ordered[i], in: ordered)
                        case .space: cursor = ordered[i].id; preview.toggle()
                        case .escape: preview = false; typing = true
                        default:
                            let next = i + (press.key == .upArrow ? -1 : 1)
                            cursor = ordered[min(max(0, next), ordered.count - 1)].id
                        }
                        return .handled
                    }
                    .overlay {
                        if preview, let cursor, let n = appVM.activeNoteMap[cursor] {
                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text(n.book?.title ?? "书摘预览").font(WorkspaceLayout.section)
                                    Spacer()
                                    Button("打开") { open(n, in: ordered) }.flatActionButton(height: 30)
                                    Button("关闭", systemImage: "xmark") { preview = false; browsing = true }.labelStyle(.iconOnly)
                                }
                                ScrollView {
                                    Text([n.highlight,n.userNote ?? ""].joined(separator: "\n\n"))
                                        .font(WorkspaceLayout.reading).lineSpacing(6).textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.padding(24).background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                            .padding(16).background(palette.background.opacity(0.8))
                        }
                    }
                }
            }
            if selecting || !appVM.picks.isEmpty {
                let outside = Set(appVM.picks).subtracting(results.map(\.id)).count
                Divider().readingColumn()
                HStack {
                    Button("已选 \(appVM.picks.count) 条" + (outside > 0 ? " · 列表外 \(outside)" : "")) { appVM.study = .selection }
                    Spacer()
                    Button("清空") { appVM.picks.removeAll() }.buttonStyle(.plain)
                    Button("只问所选") { appVM.ask(appVM.picks, seed: appVM.searchText) }
                    Button(appVM.addingTo == nil ? "留作问题" : "核对并加入") { appVM.study = .selection }.keyboardShortcut("s", modifiers: [.command,.shift])
                        .flatActionButton(.accent, height: 30)
                }.disabled(appVM.picks.isEmpty).padding(.vertical, 12).readingColumn()
            }
        }
        .confirmationDialog("允许在全库检索并使用普通助手的取材设置？", isPresented: $confirmLibrary) {
            Button("在全库查找") { appVM.assistant.start(notes: [], title: "全库查找", question: appVM.searchText) }
        }
        .onChange(of: scope.hasFilters) { if scope.hasFilters { browseAll = false } }
        .onChange(of: appVM.study?.id) {
            if appVM.study == nil { typing = true }
        }
        .onChange(of: appVM.selectedNote?.id) {
            if appVM.selectedNote == nil { browsing = true }
        }
        .onChange(of: appVM.addingTo) {
            if appVM.addingTo != nil { selecting = true; typing = true }
        }
        .onAppear { typing = true; selecting = !appVM.picks.isEmpty || appVM.addingTo != nil }
        .frame(minWidth: 520, minHeight: 440)
        .background(palette.background)
        .task(id: request) {
            cursor = nil; preview = false
            ranked = []
            searching = useRanking
            guard useRanking else { return }
            defer { if !Task.isCancelled { searching = false } }
            do {
                try await Task.sleep(for: .milliseconds(260))
                let found = try await LibrarySearch.matches(candidates(query: ""), query: request.scope.query, limit: 80)
                try Task.checkCancellation()
                ranked = found
            } catch {
                if !Task.isCancelled { ranked = candidates(query: request.scope.query) }
            }
        }
    }

    private func clearFilters() {
        selectedBookID = nil
        tagID = nil
        selectedChapter = "全部"
        onlyThoughts = false
        onlyFavorites = false
        browseAll = false
    }

    private func resetSearch() {
        clearFilters()
        appVM.searchText = ""
        semantic = false
        filters = false
        typing = true
    }

    private var suggestions: some View {
        HStack(spacing: 22) {
            Button("有想法", systemImage: "quote.bubble") { onlyThoughts = true }
            Button("已收藏", systemImage: "star") { onlyFavorites = true }
            Spacer()
            Button("浏览全部", systemImage: "list.bullet") { browseAll = true }
        }
        .buttonStyle(.plain).foregroundStyle(palette.textSecondary)
        .padding(.top, 16).readingColumn()
    }

    private func header(_ results: [ReadingNote]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ReadingHeader("搜索", detail: scope.isIdle || searching ? "" : "\(results.count) 条") {
                Button("已存问题", systemImage: "bookmark") { appVM.study = .library }
                if !results.isEmpty || selecting {
                    Button(selecting ? "退出多选" : "多选", systemImage: "checkmark.circle") {
                        if selecting { appVM.picks.removeAll() }
                        selecting.toggle()
                    }
                }
                Menu {
                    Toggle("语义搜索", isOn: $semantic)
                    Divider()
                    if !appVM.picks.isEmpty {
                        Button("只问所选") { appVM.ask(appVM.picks, seed: appVM.searchText) }
                    }
                    Button("问当前结果（\(results.count) 条）") { appVM.ask(results.map(\.id), seed: appVM.searchText) }
                        .disabled(searching || results.isEmpty)
                    Button("在全库查找…") { confirmLibrary = true }
                    Button("跨书问答") { appVM.selectedSidebarItem = .askAI }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 22, height: 28)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("智能检索与提问")
                    .accessibilityLabel("智能检索与提问")
            }
            if let target = appVM.addingTo {
                Button("返回原问题", systemImage: "chevron.left") { appVM.openStudy(.project(target)) }.buttonStyle(.link).padding(.bottom, 12)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                TextField("搜索书名、作者、章节、划线或想法", text: Binding(
                    get: { appVM.searchText },
                    set: { browseAll = false; appVM.searchText = $0 }
                ))
                .textFieldStyle(.plain).font(.system(size: 16)).focused($typing)
                .accessibilityLabel("搜索书摘")
                .onSubmit { if !searching, let first = results.first { activate(first, in: results) } }
                .onKeyPress(.downArrow) {
                    guard let first = results.first, !searching else { return .ignored }
                    cursor = first.id; browsing = true
                    return .handled
                }

                if semantic { chip("语义搜索") { semantic = false } }
                if !appVM.searchText.isEmpty {
                    Button {
                        appVM.searchText = ""; typing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityLabel("清空搜索词")
                    .help("清空搜索词")
                }
                Divider().frame(height: 18)
                Button(filters ? "收起" : "筛选", systemImage: "line.3.horizontal.decrease") { filters.toggle() }
                    .buttonStyle(.plain).fixedSize().foregroundStyle(filters || scope.hasFilters ? palette.accent : palette.textSecondary)
                    .accessibilityValue(filters ? "已展开" : "已收起")
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .appFieldSurface(cornerRadius: 8, isActive: typing)

            if filters {
                filterControls.padding(.top, 16)
            } else if scope.hasFilters || browseAll {
                ScrollView(.horizontal, showsIndicators: false) {
                    activeFilters
                }.padding(.top, 12)
            }
            if !scope.isIdle { Divider().padding(.top, 18) }
        }.readingColumn()
    }

    private var filterControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 22) {
                Picker("书籍", selection: $selectedBookID) {
                    Text("全部书籍").tag(UUID?.none)
                    ForEach(appVM.books) { book in Text(book.title).tag(Optional(book.id)) }
                }
                .onChange(of: selectedBookID) { selectedChapter = "全部" }
                Picker("章节", selection: $selectedChapter) {
                    ForEach(chapterOptions, id: \.self) { Text($0).tag($0) }
                }
                Picker("标签", selection: $tagID) {
                    Text("全部标签").tag(String?.none)
                    ForEach(appVM.allTags) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            .pickerStyle(.menu).buttonStyle(.borderless)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 16) {
                Toggle("有想法", isOn: Binding(get: { onlyThoughts }, set: { onlyThoughts = $0 }))
                Toggle("已收藏", isOn: $onlyFavorites)
                Spacer()
                Button("管理标签") { appVM.selectedSidebarItem = .tags }
                Button("清除筛选", action: clearFilters).disabled(!scope.hasFilters && !browseAll)
            }.toggleStyle(.checkbox).buttonStyle(.plain)
        }.foregroundStyle(palette.textSecondary)
    }

    private var activeFilters: some View {
        HStack {
            if browseAll { chip("全部书摘") { browseAll = false } }
            if let tagID { chip(appVM.allTags.first { $0.id == tagID }?.name ?? "标签") { self.tagID = nil } }
            if let book = appVM.books.first(where: { $0.id == selectedBookID }) {
                chip(book.title) { selectedBookID = nil; selectedChapter = "全部" }
            }
            if selectedChapter != "全部" { chip(selectedChapter) { selectedChapter = "全部" } }
            if onlyThoughts { chip("有想法") { onlyThoughts = false } }
            if onlyFavorites { chip("已收藏") { onlyFavorites = false } }
        }
    }

    private func chip(_ name: String, clear: @escaping () -> Void) -> some View {
        Button(name, systemImage: "xmark.circle.fill", action: clear)
            .lineLimit(1).frame(maxWidth: 180).flatActionButton(height: 30)
            .accessibilityLabel("移除筛选：" + name)
    }

    private func candidates(query: String) -> [ReadingNote] {
        appVM.searchNotes(
            query: query,
            bookID: selectedBookID,
            chapter: selectedChapter,
            onlyThoughts: onlyThoughts,
            onlyFavorites: onlyFavorites,
            tagID: tagID
        )
    }

    private func groupedResults(_ results: [ReadingNote]) -> [(book: Book, notes: [ReadingNote])] {
        let grouped = Dictionary(grouping: results) { note in
            note.book ?? Book(title: "未知书籍", author: nil)
        }
        if useRanking {
            var seen = Set<UUID>()
            return results.compactMap { note in
                guard let book = note.book, seen.insert(book.id).inserted else { return nil }
                return (book, grouped[book] ?? [])
            }
        }
        return grouped
            .map { ($0.key, $0.value) }
            .sorted { $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending }
    }

    private var chapterOptions: [String] {
        let notes: [ReadingNote]
        if let selectedBookID {
            notes = appVM.allNotes.filter { $0.book?.id == selectedBookID }
        } else {
            notes = appVM.allNotes
        }
        let chapters = Set(notes.map { $0.chapter?.isEmpty == false ? $0.chapter! : "未分章" })
        return ["全部"] + chapters.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

private struct SearchResultRow: View {
    @Environment(\.themePalette) private var palette
    let note: ReadingNote
    let query: String
    let preferThought: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            let snippet = SearchSnippet(note: note, query: query, preferThought: preferThought)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(note.chapter ?? "未分章").lineLimit(1)
                    if snippet.isThought { Label("想法", systemImage: "quote.bubble") }
                    Spacer()
                    if note.isFavorite {
                        Image(systemName: "star.fill").foregroundStyle(palette.accent).accessibilityLabel("已收藏")
                    }
                }.font(.caption).foregroundStyle(palette.textSecondary)
                HighlightedText(text: snippet.text, query: query, font: .system(size: 16, design: .serif), lineLimit: 2)
                    .lineSpacing(5).multilineTextAlignment(.leading)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct SearchSnippet {
    let text: String
    let isThought: Bool

    init(note: ReadingNote, query: String, preferThought: Bool = false) {
        let thought = note.userNote ?? ""
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let match = note.highlight.range(of: query, options: options)
        let other = thought.range(of: query, options: options)
        isThought = note.highlight.isEmpty || (match == nil && other != nil)
            || (preferThought && !thought.isEmpty && (query.isEmpty || other != nil || match == nil))
        let source = isThought ? thought : note.highlight
        let hit = isThought ? other : match
        let start = hit.flatMap { source.index($0.lowerBound, offsetBy: -14, limitedBy: source.startIndex) } ?? source.startIndex
        let fragment = source[start...].prefix(110)
        text = (start == source.startIndex ? "" : "…") + fragment.replacingOccurrences(of: "\n", with: " ")
            + (fragment.endIndex == source.endIndex ? "" : "…")
    }
}
