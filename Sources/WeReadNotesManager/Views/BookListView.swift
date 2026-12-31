import SwiftUI
import SwiftData

struct BookListView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @State private var pendingDeletion: Book?
    @State private var showAddBook = false
    @State private var newBookTitle = ""
    @State private var newBookAuthor = ""
    @AppStorage("filterLowNoteBooksOnImport") private var filterLowNoteBooksOnImport = true
    @AppStorage("minNotesPerImportedBook") private var minNotesPerImportedBook = 5

    @AppStorage("shelf.list") private var list = false
    @AppStorage("shelf.size") private var width = 108.0
    @AppStorage("shelf.order") private var order = "最近阅读"
    @State private var options = false
    @State private var saveFailed = false

    private var sorted: [Book] {
        let books = appVM.filteredBooks(
            filterLowNoteBooks: filterLowNoteBooksOnImport,
            minNotesPerBook: minNotesPerImportedBook
        )
        switch order {
        case "书名": return books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "笔记数量":
            return books.map { ($0, $0.activeNotes.count) }.sorted { $0.1 > $1.1 }.map(\.0)
        default:
            let visited = appVM.plan.recent.compactMap { appVM.activeNoteMap[$0]?.book?.id }
            let rank = Dictionary(visited.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
            return books.sorted { rank[$0.id, default: .max] < rank[$1.id, default: .max] }
        }
    }

    var body: some View {
        let visibleBooks = sorted
        VStack(spacing: 0) {
            toolbar(visibleCount: visibleBooks.count)
            Divider().readingColumn(width: .infinity)
            if visibleBooks.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    ReadingEmpty(title: emptyTitle, icon: "books.vertical").frame(height: 120)
                    Text(emptyDescription).foregroundStyle(palette.textSecondary)
                    HStack(spacing: 10) {
                        Button("添加书籍") {
                            showAddBook = true
                        }
                        .flatActionButton(.accent, height: 32)
                        Button("调整过滤规则") {
                            appVM.selectedSidebarItem = .settings
                        }
                        .flatActionButton(height: 32)
                    }
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(list ? .flexible() : .adaptive(minimum: width + 28), spacing: 16)], spacing: list ? 8 : 24) {
                        ForEach(visibleBooks) { book in
                            Button {
                                appVM.selectedBook = book
                                appVM.selectedNote = nil
                            } label: {
                                BookShelfCard(book: book, width: width, list: list)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                AssistantActions(actions: [.ask, .summary, .topics, .map, .debate, .otherBooks], notes: book.activeNotes, title: book.title)
                                Divider()
                                Button("删除", role: .destructive) {
                                    pendingDeletion = book
                                }
                            }
                        }
                    }
                    .padding(.vertical, 24).readingColumn(width: .infinity)
                }
            }
        }
        .tint(palette.accent)
        .alert("永久删除这本书？", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { book in
            Button("取消", role: .cancel) {}
            Button("永久删除", role: .destructive) {
                appVM.deleteBook(book, context: modelContext)
            }
        } message: { book in
            Text("《\(book.title)》及关联的 \(book.notes.count) 条笔记将永久删除，包括回收站中的笔记。此操作无法撤销。")
        }
        .sheet(isPresented: $showAddBook) {
            addBookSheet
        }
    }

    private func toolbar(visibleCount: Int) -> some View {
        ReadingHeader("书架", detail: bookStatsText(stats: appVM.libraryStats, visibleCount: visibleCount)) {
            Button("排序与封面", systemImage: "slider.horizontal.3") { options = true }
                .labelStyle(.iconOnly).buttonStyle(.plain).help("排序与封面大小")
                .popover(isPresented: $options) {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("排序", selection: $order) {
                            ForEach(["最近阅读", "笔记数量", "书名"], id: \.self) { Text($0) }
                        }
                        if !list {
                            Slider(value: $width, in: 84...156, step: 4) { Text("封面大小") }
                        }
                    }.padding(16).frame(width: 240)
                }
            Picker("书架布局", selection: $list) {
                Image(systemName: "square.grid.2x2").accessibilityLabel("网格").tag(false)
                Image(systemName: "list.bullet").accessibilityLabel("列表").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 76)
            Button {
                showAddBook = true
            } label: {
                Label("添加书籍", systemImage: "plus")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
            .help("添加书籍")
        }.readingColumn(width: .infinity)
    }

    private var emptyTitle: String {
        if filterLowNoteBooksOnImport, !appVM.books.isEmpty {
            return "没有符合过滤规则的书籍"
        }
        return "暂无书籍"
    }

    private var emptyDescription: String {
        if filterLowNoteBooksOnImport, !appVM.books.isEmpty {
            return "当前隐藏了少于 \(minNotesPerImportedBook) 条笔记的书，可在设置里调整。"
        }
        return "点击上方 + 添加书籍，或导入笔记文件"
    }

    private func bookStatsText(stats: LibraryStats, visibleCount: Int) -> String {
        if filterLowNoteBooksOnImport, visibleCount != stats.bookCount {
            return "显示 \(visibleCount) / \(stats.bookCount) 本书 · \(stats.noteCount) 条笔记"
        }
        return "\(stats.bookCount) 本书 · \(stats.noteCount) 条笔记"
    }

    private var addBookSheet: some View {
        VStack(spacing: 16) {
            Text("添加书籍")
                .font(.system(size: 18, weight: .semibold))
            TextField("书名", text: $newBookTitle)
                .textFieldStyle(.plain).padding(9).appFieldSurface()
            TextField("作者（可选）", text: $newBookAuthor)
                .textFieldStyle(.plain).padding(9).appFieldSurface()
            HStack {
                Button("取消") {
                    showAddBook = false
                    newBookTitle = ""
                    newBookAuthor = ""
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("添加") {
                    guard !newBookTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    let author = newBookAuthor.trimmingCharacters(in: .whitespaces)
                    guard appVM.addBook(title: newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines), author: author.isEmpty ? nil : author, context: modelContext) else {
                        saveFailed = true
                        return
                    }
                    showAddBook = false
                    newBookTitle = ""
                    newBookAuthor = ""
                }
                .flatActionButton(.accent, height: 32)
                .keyboardShortcut(.defaultAction)
                .disabled(newBookTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 360)
        .alert("书籍未保存，输入已保留", isPresented: $saveFailed) { Button("返回重试") {} }
    }
}

struct BookShelfCard: View {
    let book: Book
    let width: CGFloat
    let list: Bool
    @Environment(\.themePalette) private var palette


    var body: some View {

        let layout = list ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 10))
        let w = list ? 48.0 : width
        layout {
            BookCoverView(book: book, size: .custom(width: w, height: (w * 1.37).rounded()))
            VStack(alignment: list ? .leading : .center, spacing: 4) {
            Text(book.title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2, reservesSpace: !list)
            Text(book.author ?? "未知作者")
                .font(.callout)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            if list {
            let notes = book.activeNotes
            let thoughtCount = notes.lazy.filter { $0.userNote?.isEmpty == false }.count
            Text(thoughtCount > 0 ? "\(notes.count) 笔记 · \(thoughtCount) 想法" : "\(notes.count) 条笔记")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            }
            }.frame(maxWidth: .infinity, alignment: list ? .leading : .center)
        }
        .multilineTextAlignment(list ? .leading : .center)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .help(book.title)

    }
}
