import SwiftUI

struct ReadingReportView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette

    var body: some View {
        let books = appVM.books.map { (book: $0, count: $0.activeNotes.count) }
            .filter { $0.count > 0 }.sorted { $0.count > $1.count }
        VStack(spacing: 0) {
            ReadingHeader("阅读报告") {
                Button("分析全库阅读轨迹", systemImage: "sparkles") {
                    let notes = appVM.allNotes.sorted { ($0.createdAt ?? $0.importedAt) < ($1.createdAt ?? $1.importedAt) }
                    appVM.assistant.start(.report, notes: notes, title: "阅读轨迹 · 全库统计与摘录")
                }.disabled(books.isEmpty)
            }.readingColumn()
            if books.isEmpty {
                ReadingEmpty(title: "还没有可生成报告的书摘", icon: "chart.bar")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        PeriodReport()
                        Divider()
                        HStack {
                            Text("全库书籍").font(WorkspaceLayout.section).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Text("\(books.count) 本  ·  按摘录数排序").font(.callout).foregroundStyle(palette.textSecondary)
                        }.padding(.top, 24).padding(.bottom, 6)
                        ForEach(books, id: \.book.id) { row in
                            BookReportRow(book: row.book, count: row.count)
                        }
                    }.readingColumn().padding(.bottom, 28)
                }
            }
        }.foregroundStyle(palette.textPrimary)
    }
}

private struct BookReportRow: View {
    let book: Book
    let count: Int
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var p
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 14) {
                    BookCoverView(book: book, size: .small).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(book.title).font(.headline).lineLimit(2)
                        if let author = book.author { Text(author).font(.callout).lineLimit(1).foregroundStyle(p.textSecondary) }
                    }
                    Spacer()
                    Text("\(count) 条摘录").monospacedDigit().foregroundStyle(p.textSecondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundStyle(p.textSecondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityValue(expanded ? "已展开" : "已折叠")
            if expanded {
                details(ReadingInsightService.bookReport(for: book)).padding(.leading, 50)
            }
        }.padding(.vertical, 14).overlay(alignment: .bottom) { Divider().opacity(0.55) }
    }

    private func details(_ report: BookReadingReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(report.thoughtCount) 条想法  ·  \(report.favoriteCount) 条收藏").foregroundStyle(p.textSecondary)
                Spacer()
                Button("打开书籍") { vm.selectedBook = book }.buttonStyle(.link)
            }
            if !report.themes.isEmpty { Text(report.themes.joined(separator: "  ·  ")).foregroundStyle(p.brandBrown) }
            if !report.topChapters.isEmpty {
                Text("摘录最多的章节").font(.callout).foregroundStyle(p.textSecondary)
                ForEach(report.topChapters, id: \.title) { item in
                    HStack {
                        Text(item.title).lineLimit(1)
                        Spacer()
                        Text("\(item.count) 条").foregroundStyle(p.textSecondary)
                    }
                }
            }
            if let note = report.featuredNotes.first {
                Button { vm.selectedNote = note } label: {
                    Text(note.highlight).font(.system(size: 17, design: .serif)).lineSpacing(5)
                        .lineLimit(4).multilineTextAlignment(.leading)
                }.buttonStyle(.plain).help("查看精选摘录")
            }
        }
    }
}
