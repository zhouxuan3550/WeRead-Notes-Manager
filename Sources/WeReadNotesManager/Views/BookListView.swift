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

    var body: some View {
        let visibleBooks = appVM.filteredBooks(
            filterLowNoteBooks: filterLowNoteBooksOnImport,
            minNotesPerBook: minNotesPerImportedBook
        )
        VStack(spacing: 0) {
            toolbar(visibleCount: visibleBooks.count)
            Divider()
            if visibleBooks.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: "books.vertical")
                } description: {
                    Text(emptyDescription)
                } actions: {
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
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 18)], spacing: 20) {
                        ForEach(visibleBooks) { book in
                            Button {
                                appVM.selectedBook = book
                                appVM.selectedNote = nil
                            } label: {
                                BookShelfCard(book: book, isSelected: appVM.selectedBook?.id == book.id)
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
                    .padding(24)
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
        HStack(spacing: 12) {
            Text("书架")
                .font(.title2.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text(bookStatsText(stats: appVM.libraryStats, visibleCount: visibleCount))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
            Spacer()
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
        }
        .padding(.horizontal, 24)
        .frame(height: 60)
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
                .textFieldStyle(.roundedBorder)
            TextField("作者（可选）", text: $newBookAuthor)
                .textFieldStyle(.roundedBorder)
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
                    appVM.addBook(title: newBookTitle, author: author.isEmpty ? nil : author, context: modelContext)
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
    }
}

struct BookShelfCard: View {
    let book: Book
    let isSelected: Bool
    @Environment(\.themePalette) private var palette
    @State private var isHovering = false

    var body: some View {
        let notes = book.activeNotes
        let thoughtCount = notes.lazy.filter { $0.userNote?.isEmpty == false }.count
        VStack(spacing: 5) {
            BookCoverView(book: book, size: .custom(width: 108, height: 148))
                .padding(.bottom, 8)
            Text(book.title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2, reservesSpace: true)
            Text(book.author ?? "未知作者")
                .font(.callout)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Text(thoughtCount > 0 ? "\(notes.count) 笔记 · \(thoughtCount) 想法" : "\(notes.count) 条笔记")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(isSelected ? palette.selectionBackground : (isHovering ? palette.surfaceElevated : .clear),
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .help(book.title)
        .onHover { isHovering = $0 }
    }
}
