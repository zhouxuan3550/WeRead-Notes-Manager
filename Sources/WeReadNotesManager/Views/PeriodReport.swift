import SwiftUI
import UniformTypeIdentifiers

struct PeriodStats {
    let label: String
    let entries: [ReadingNote]
    let bars: [Int]
    let favorites: Int
    let reviewed: Int
    let books: Int
    let previous: Int
    init(notes:[ReadingNote],date:Date,year:Bool) {
        let cal = Calendar.current
        let unit: Calendar.Component = year ? .year : .month
        let start = cal.dateInterval(of:unit,for:date)!.start
        let prior = cal.date(byAdding:unit,value:-1,to:start)!
        let end = cal.date(byAdding:unit,value:1,to:start)!
        label = "\(cal.component(.year,from:start)) 年" + (year ? "" : " \(cal.component(.month,from:start)) 月")
        var list = [ReadingNote]()
        var counts = Array(repeating:0,count:year ? 12 : cal.range(of:.day,in:.month,for:date)!.count)
        var old = 0
        for n in notes where !n.isInTrash && !n.isDemo {
            let d = n.createdAt ?? n.importedAt
            if d >= prior && d < start { old += 1 }
            if d >= start && d < end {
                list.append(n)
                let i = cal.component(year ? .month : .day,from:d) - 1
                if counts.indices.contains(i) { counts[i] += 1 }
            }
        }
        previous = old
        entries = list.sorted { ($0.createdAt ?? $0.importedAt) > ($1.createdAt ?? $1.importedAt) }
        bars = counts
        favorites = list.filter(\.isFavorite).count
        reviewed = list.filter { $0.isReviewed || $0.reviewCount > 0 }.count
        books = Set(list.compactMap { $0.book?.id }).count
    }
    func excerpts(original:Bool,thoughts:Bool) -> [String] {
        entries.prefix(3).flatMap { n -> [String] in
            var parts = [String]()
            if original { parts.append("《\(n.book?.title ?? "书摘")》\n" + String(n.highlight.prefix(140))) }
            if thoughts, let idea = n.userNote, !idea.isEmpty { parts.append("批注 · " + String(idea.prefix(100))) }
            return parts
        }
    }
}

struct PeriodReport: View {
    @Environment(AppViewModel.self) var vm
    @Environment(\.themePalette) private var p
    @State private var showExport = false
    @State private var date = Date.now
    @State private var year = false
    @State private var topics = [String]()
    @State private var original = false
    @State private var thoughts = false
    @State private var failed = false

    var body: some View {
        let stats = PeriodStats(notes:vm.allNotes,date:date,year:year)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                ReadingTabs(options: [false, true], selection: $year) { $0 ? "年报" : "月报" }
                Spacer()
                Button("上一期", systemImage: "chevron.left") { move(-1) }.readingIcon("上一期")
                Text(stats.label).monospacedDigit().fixedSize()
                Button("下一期", systemImage: "chevron.right") { move(1) }.readingIcon("下一期")
                    .disabled(Calendar.current.isDate(date, equalTo: .now, toGranularity: year ? .year : .month))
                Spacer()
                Button("导出长图", systemImage: "square.and.arrow.up") { showExport = true }
                    .disabled(stats.entries.isEmpty)
                    .popover(isPresented: $showExport) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("导出 " + stats.label + " 报告").font(.headline)
                            Toggle("附上最近 3 条原文和书名", isOn: $original)
                            Toggle("附上最近 3 条批注", isOn: $thoughts)
                            Button("导出 PNG") { showExport = false; export(stats) }.flatActionButton(.accent)
                        }.padding(20).background(p.surface)
                    }
            }.buttonStyle(.plain).foregroundStyle(p.textSecondary)
            Divider()
            HStack(spacing: 0) {
                metric("书籍", stats.books)
                metric("摘录", stats.entries.count)
                metric("收藏", stats.favorites)
                metric("复习过", stats.reviewed)
            }.padding(.vertical, 24)
            HStack {
                Text(year ? "每月摘录" : "每日摘录").font(.headline)
                Spacer()
                Text("上期 \(stats.previous) 条").font(.callout).foregroundStyle(p.textSecondary)
            }
            if stats.entries.isEmpty {
                Text("本期没有摘录").foregroundStyle(p.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                Self.chart(stats, color: p.accent).padding(.top, 12)
                HStack(spacing: 5) {
                    ForEach(stats.bars.indices, id: \.self) { i in
                        let tick = year || i == 0 || (i + 1).isMultiple(of: 5)
                        Text(tick ? "\(i + 1)" : "").font(.system(size: 10)).fixedSize().frame(maxWidth: .infinity)
                    }
                }.foregroundStyle(p.textSecondary).padding(.top, 6)
                if !topics.isEmpty {
                    Text("本期主题   " + topics.joined(separator: "  ·  ")).lineLimit(2)
                        .foregroundStyle(p.textSecondary).padding(.top, 18)
                }
            }
        }.padding(.bottom, 24)
        .task(id:stats.label + String(vm.booksVersion)) {
            original = false; thoughts = false; topics = []
            let result = await KnowledgeIndex.shared.digest(stats.entries.compactMap(BookPassage.init))
            if !Task.isCancelled { topics = result.topics }
        }
        .alert("导出失败，请检查写入权限和磁盘空间",isPresented:$failed) { Button("好") {} }
    }

    private func metric(_ name: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count.formatted()).font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Text(name).font(.callout).foregroundStyle(p.textSecondary)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func move(_ delta:Int) {
        date = min(.now, Calendar.current.date(byAdding: year ? .year : .month, value: delta, to: date) ?? date)
    }
    static func chart(_ stats:PeriodStats, color: Color = Color(red:0.22,green:0.60,blue:0.83)) -> some View {
        let maxCount = max(1,stats.bars.max() ?? 0)
        return HStack(alignment:.bottom,spacing:5) {
            ForEach(stats.bars.indices,id:\.self) { i in
                RoundedRectangle(cornerRadius:3).fill(color)
                    .opacity(stats.bars[i] == 0 ? 0.22 : 1)
                    .frame(height:max(2,90 * CGFloat(stats.bars[i]) / CGFloat(maxCount)))
                    .help("第 \(i+1) \(stats.bars.count == 12 ? "月" : "日") · \(stats.bars[i]) 条")
                    .accessibilityLabel("第 \(i+1) 期：\(stats.bars[i]) 条")
            }
        }.frame(height:92,alignment:.bottom)
    }
    @MainActor static func png(_ stats:PeriodStats,original:Bool = false,thoughts:Bool = false) -> Data? {
        let lines = stats.excerpts(original:original,thoughts:thoughts)
        let poster = VStack(alignment:.leading,spacing:34) {
            Text("树懒书摘   /   阅读报告").font(.title3.bold())
            Text(stats.label).font(.system(size:44,weight:.bold))
            Divider()
            Text("\(stats.entries.count) 条书摘").font(.system(size:52,weight:.bold,design:.rounded))
            Text((stats.books > 0 ? "来自 \(stats.books) 本书，" : "") + "收藏 \(stats.favorites) 条，复习过 \(stats.reviewed) 条。").font(.title2)
            Self.chart(stats)
            Text("摘录趋势 · 上期 \(stats.previous) 条").font(.headline)
            ForEach(lines.indices,id:\.self) { i in
                Divider()
                Text(lines[i]).font(.system(size:20,design:.serif)).lineSpacing(8).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(44).frame(width:540).frame(minHeight:720).background(Color(red:0.93,green:0.96,blue:0.99))
            .foregroundStyle(Color(red:0.09,green:0.15,blue:0.23)).environment(\.colorScheme,.light)
        let renderer = ImageRenderer(content:poster)
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
    }
    private func export(_ stats:PeriodStats) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "阅读报告-" + stats.label + ".png"
        guard panel.runModal() == .OK,let url = panel.url else { return }
        guard let data = Self.png(stats,original:original,thoughts:thoughts) else { failed = true; return }
        do { try data.write(to:url,options:.atomic); original = false; thoughts = false }
        catch { failed = true }
    }
}
