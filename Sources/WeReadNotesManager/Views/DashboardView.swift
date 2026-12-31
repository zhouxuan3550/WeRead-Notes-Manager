import SwiftUI

struct DashboardView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette
    let isSyncing: Bool
    let syncState: SyncState
    let onImport: () -> Void
    let onExport: () -> Void
    let onSync: () -> Void
    let onSearch: () -> Void

    @State private var selection: UUID?
    @State private var reflecting = false
    @State private var today = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CommandBar(isSyncing: isSyncing, syncState: syncState, onImport: onImport,
                           onExport: onExport, onSync: onSync, onSearch: onSearch)
                if let id = appVM.lastBatchID, !isSyncing {
                    BatchButton(id: id).padding(.top, 8)
                }
                if let note = appVM.todayExcerpt(selection, on: today) {
                    excerpt(note).padding(.vertical, 32)
                } else {
                    VStack(spacing: 16) {
                        ReadingEmpty(title: appVM.allNotes.isEmpty ? "从第一条书摘开始" : "今天的书摘已读完", icon: "book")
                            .frame(height: 122)
                        if appVM.allNotes.isEmpty {
                            HStack(spacing: 16) {
                                Button("同步微信读书", action: onSync).flatActionButton(.accent).disabled(isSyncing)
                                Button("导入文件", action: onImport).flatActionButton()
                            }
                        } else {
                            Button("查看复习计划") { appVM.selectedSidebarItem = .todayReview }.buttonStyle(.link)
                        }
                    }.frame(maxWidth: .infinity).padding(.vertical, 32)
                }
                if !appVM.books.isEmpty {
                    Divider()
                    recentShelf.padding(.vertical, 24)
                }
                if !appVM.allNotes.isEmpty {
                    Divider()
                    memory.padding(.top, 20)
                }
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 36).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(palette.textPrimary)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if !reflecting { today = .now; selection = nil }
        }
    }

    private func excerpt(_ note: ReadingNote) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("今日书摘", systemImage: "quote.opening")
                    .font(.bodyStrong).foregroundStyle(palette.brandBrown)
                Spacer()
                Text(today, format: .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
                    .font(.caption).foregroundStyle(palette.textSecondary)
            }
            Button { appVM.selectedNote = note } label: {
                Text(note.highlight.isEmpty ? (note.userNote ?? "") : note.highlight)
                    .font(.system(size: 25, weight: .medium, design: .serif))
                    .lineSpacing(10).lineLimit(5).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help("阅读全文").id(note.id).transition(.opacity)
            if let book = note.book {
                Button {
                    appVM.selectedSidebarItem = .books
                    appVM.selectedBook = book
                } label: {
                    Text("《\(book.title)》  \(book.author ?? "")")
                        .lineLimit(1).foregroundStyle(palette.textSecondary)
                }.buttonStyle(.plain)
            }
            HStack(spacing: 20) {
                Button { appVM.toggleFavorite(note) } label: {
                    Label(note.isFavorite ? "已收藏" : "收藏", systemImage: note.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(note.isFavorite ? palette.accent : palette.textSecondary)
                        .modifier(FavoriteFeedback(active: note.isFavorite))
                }
                Button(reflecting ? "收起想法" : "写想法", systemImage: "pencil.line") {
                    reflecting.toggle()
                }
                Button("问 AI", systemImage: "sparkles") { appVM.assistant.start(notes: [note]) }
                Spacer()
                Button("换一条", systemImage: "shuffle") {
                    let next = appVM.randomExcerpt(excluding: note.id)
                    withAnimation(reduce ? nil : .easeOut(duration: 0.18)) { selection = next?.id ?? note.id }
                }.disabled(reflecting || appVM.allNotes.count < 2)
            }
            .buttonStyle(.plain).font(.body).foregroundStyle(palette.textSecondary).frame(height: 32)
            if reflecting {
                if let thought = note.userNote, !thought.isEmpty {
                    Text(thought).lineLimit(4).foregroundStyle(palette.textSecondary)
                }
                ReflectionEditor(note: note, compact: true) { reflecting = false }.id(note.id)
            }
        }
        .onAppear { selection = note.id }
    }

    private var recentShelf: some View {
        let recent = appVM.plan.recent.compactMap { appVM.activeNoteMap[$0] }
        var seen = Set<UUID>()
        let visited = recent.compactMap(\.book).filter { seen.insert($0.id).inserted }
        let books = visited + appVM.books.filter { !seen.contains($0.id) }
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(visited.isEmpty ? "最近的书" : "继续阅读").font(WorkspaceLayout.section)
                Spacer()
                Button("全部书籍", systemImage: "chevron.right") { appVM.selectedSidebarItem = .books }
                    .labelStyle(.titleAndIcon).buttonStyle(.plain).foregroundStyle(palette.textSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(books.prefix(14)) { book in
                        Button {
                            appVM.selectedSidebarItem = .books
                            appVM.selectedBook = book
                            appVM.selectedNote = recent.first { $0.book?.id == book.id }
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                BookCoverView(book: book, size: .custom(width: 100, height: 137))
                                Text(book.title).font(.caption).lineLimit(1).frame(width: 100, alignment: .leading)
                            }
                        }.buttonStyle(.plain).help(book.title)
                    }
                }.padding(.bottom, 4)
            }
        }
    }

    private var memory: some View {
        let past = appVM.pastExcerpt(on: today, excluding: selection)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(past?.anniversary == true ? "那年今日" : "时光回顾").font(WorkspaceLayout.section)
                Spacer()
                Button("查看回顾", systemImage: "clock.arrow.circlepath") { appVM.selectedSidebarItem = .timeline }
                    .buttonStyle(.plain).foregroundStyle(palette.textSecondary)
            }
            if let past {
                Button { appVM.selectedNote = past.note } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(past.note.highlight.isEmpty ? (past.note.userNote ?? "") : past.note.highlight)
                            .font(.system(size: 17, design: .serif)).lineSpacing(6).lineLimit(3)
                        Text((past.note.createdAt ?? past.note.importedAt).formatted(date: .numeric, time: .omitted)
                             + "   " + (past.note.book?.title ?? ""))
                            .font(.caption).foregroundStyle(palette.textSecondary)
                    }.multilineTextAlignment(.leading)
                }.buttonStyle(.plain)
            }
        }
    }
}

struct BookCoverView: View {
    enum Size: Equatable {
        case small
        case medium
        case large
        case custom(width: CGFloat, height: CGFloat)

        var width: CGFloat {
            switch self {
            case .small: return 36
            case .medium: return 48
            case .large: return 82
            case .custom(let w, _): return w
            }
        }

        var height: CGFloat {
            switch self {
            case .small, .medium, .large: return width * 1.36
            case .custom(_, let h): return h
            }
        }

        static func == (lhs: Size, rhs: Size) -> Bool {
            lhs.width == rhs.width && lhs.height == rhs.height
        }

        /// 大尺寸 custom（>100 宽）—— 决定是否显示副标题
        var sizeIsLargeCustom: Bool {
            if case .custom(let w, _) = self, w > 100 { return true }
            return false
        }
    }

    let book: Book
    let size: Size

    @Environment(\.themePalette) private var palette

    var body: some View {
        Group {
            if let coverURL = book.coverURL, let url = URL(string: coverURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: max(3, size.width * 0.05)))
        .overlay(
            RoundedRectangle(cornerRadius: max(3, size.width * 0.05))
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var fallback: some View {
        let index = book.title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 5 }
        let inks = ["#315e75", "#864d3c", "#2e6456", "#524c72", "#7c582a"]
        return ZStack(alignment: .leading) {
            Color(hex: inks[index]) ?? palette.actionFill
            Rectangle().fill(.white.opacity(0.25)).frame(width: 1).padding(.leading, size.width * 0.1)
            VStack(alignment: .leading, spacing: 4) {
                Text(size.width < 55 ? String(book.title.prefix(1)) : book.title)
                    .font(.system(size: size.width < 55 ? size.width * 0.4 : 15, weight: .semibold, design: .serif))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                if size.width >= 70 {
                    Spacer(minLength: 2)
                    Text(book.author ?? "树懒书摘").font(.system(size: 10)).lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(.leading, size.width * 0.21)
            .padding(.trailing, size.width * 0.09)
            .padding(.vertical, size.width * 0.17)
        }
    }
}
