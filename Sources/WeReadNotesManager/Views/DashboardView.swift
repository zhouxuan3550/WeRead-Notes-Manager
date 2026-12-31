import SwiftUI

struct DashboardView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette
    @Binding var searchText: String
    let isAutoSyncEnabled: Bool
    let isSyncing: Bool
    let syncState: SyncState
    let onImport: () -> Void
    let onExport: () -> Void
    let onSync: () -> Void
    let onSearch: () -> Void

    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommandBar(searchText: $searchText, isAutoSyncEnabled: isAutoSyncEnabled,
                       isSyncing: isSyncing, syncState: syncState, onImport: onImport,
                       onExport: onExport, onSync: onSync, onSearch: onSearch)
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    today
                    if !appVM.allNotes.isEmpty { DailyInsightStrip() }
                    recentShelf
                    library
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 1180, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(palette.textPrimary)
        .onChange(of: appVM.booksVersion, initial: true) { _, _ in appVM.plan.prepare(appVM.dueNotes) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in appVM.plan.prepare(appVM.dueNotes) }
    }

    private var today: some View {
        let plan = appVM.plan
        let excluded = plan.state.hidden.union(plan.state.mastered)
        let notes = appVM.reviewRecommendedNotes().filter { !excluded.contains($0.id) }
        let count = plan.remaining(appVM.dueNotes).count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("今日阅读").font(.system(size: 22, weight: .semibold))
                Text(Date.now, format: .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
                    .font(.callout).foregroundStyle(palette.textSecondary)
                Spacer()
                if notes.count > 1 {
                    Button {
                        selection = (selection + 1) % notes.count
                    } label: {
                        Label("换一条", systemImage: "shuffle")
                    }
                    .buttonStyle(.plain).foregroundStyle(palette.textSecondary)
                }
            }
            if !notes.isEmpty {
                let note = notes[(selection + Calendar.current.ordinality(of: .day, in: .era, for: .now)!) % notes.count]
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 16) {
                        Button { appVM.selectedNote = note } label: {
                            Text(note.highlight)
                                .font(.system(size: 19, weight: .medium, design: .serif))
                                .lineSpacing(7).lineLimit(4)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help("阅读全文")
                        if let thought = note.userNote, !thought.isEmpty {
                            Text("当时的我 · " + thought).font(.body).lineLimit(2).lineSpacing(4)
                                .foregroundStyle(palette.textSecondary)
                        }
                        ReflectionEditor(note: note).id(note.id)
                        HStack(spacing: 10) {
                            if let book = note.book {
                                Button {
                                    appVM.selectedSidebarItem = .books
                                    appVM.selectedBook = book
                                } label: {
                                    HStack(spacing: 10) {
                                        BookCoverView(book: book, size: .custom(width: 26, height: 36))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(book.title).font(.headline).lineLimit(1)
                                            if let author = book.author {
                                                Text(author).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                                            }
                                        }
                                    }
                                }.buttonStyle(.plain)
                            }
                            Spacer(minLength: 4)
                            Button { appVM.toggleFavorite(note) } label: {
                                Image(systemName: note.isFavorite ? "star.fill" : "star")
                                    .foregroundStyle(note.isFavorite ? palette.warning : palette.textSecondary)
                                    .frame(width: 28, height: 30)
                            }.buttonStyle(.plain).help(note.isFavorite ? "取消收藏" : "收藏")
                                .accessibilityLabel(note.isFavorite ? "取消收藏" : "收藏")
                        }
                    }.padding(.vertical, 4)
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("本轮剩余").font(.callout).foregroundStyle(palette.textSecondary)
                        Text(count.formatted()).font(.system(size: 30, weight: .semibold, design: .rounded))
                        Button { appVM.selectedSidebarItem = .todayReview } label: {
                            Label(count == 0 ? "复习记录" : "开始复习", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }.flatActionButton(.accent)
                    }
                    .frame(width: 128, alignment: .leading)
                }
                .padding(22)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(palette.accent).frame(width: 3).padding(.vertical, 23)
                }
            } else if !appVM.allNotes.isEmpty {
                Button("查看复习计划") { appVM.selectedSidebarItem = .todayReview }
            } else {
                Button("导入第一条书摘", action: onImport).flatActionButton(.accent)
            }
        }
    }

    private var recentShelf: some View {
        let recent = appVM.plan.recent.compactMap { appVM.activeNoteMap[$0] }
        var seen = Set<UUID>()
        let visited = recent.compactMap(\.book).filter { seen.insert($0.id).inserted }
        let books = visited.isEmpty ? appVM.books.sorted { ($0.lastImportedAt ?? $0.updatedAt) > ($1.lastImportedAt ?? $1.updatedAt) } : visited
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(visited.isEmpty ? "最近导入" : "最近阅读").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { appVM.selectedSidebarItem = .books } label: {
                    HStack(spacing: 4) {
                        Text("全部书籍")
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }.buttonStyle(.plain).foregroundStyle(palette.accent)
            }
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(alignment: .top, spacing: 20) {
                    ForEach(books.prefix(14)) { book in
                        Button {
                            appVM.selectedBook = book
                            appVM.selectedNote = recent.first { $0.book?.id == book.id }
                            appVM.selectedSidebarItem = .books
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                BookCoverView(book: book, size: .custom(width: 92, height: 126))
                                Text(book.title).font(.system(size: 12, weight: .medium))
                                    .lineLimit(1).frame(width: 92, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(book.title)
                    }
                }.padding(.bottom, 10)
            }
        }
    }

    private var library: some View {
        let stats = appVM.libraryStats
        return HStack(spacing: 16) {
            metric("书籍", stats.bookCount, .books)
            Divider()
            metric("笔记", stats.noteCount, .allNotes)
            Divider()
            metric("想法", stats.thoughtCount, .allNotes, thoughtsOnly: true)
            Divider()
            metric("未复习", stats.unreviewedCount, .unreviewed)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 18)
        .overlay(alignment: .top) { Divider() }
    }

    private func metric(_ title: String, _ number: Int, _ item: SidebarItem, thoughtsOnly: Bool = false) -> some View {
        Button {
            appVM.searchText = ""
            appVM.searchThoughtsOnly = thoughtsOnly
            appVM.selectedSidebarItem = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.callout).foregroundStyle(palette.textSecondary)
                Text(number.formatted()).font(.system(size: 21, weight: .semibold)).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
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
