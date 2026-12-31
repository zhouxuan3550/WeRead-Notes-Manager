import AppKit
import SwiftUI

struct BookNotesView: View {
    let book: Book
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette
    @State private var selectedChapter = "全部"
    @State private var selectedNote: ReadingNote?
    @State private var cardTemplate: ReadingCardTemplate = .dark
    @State private var exportError: String?
    @State private var showBookSummary = false

    @State private var inspect: Bool?
    @State private var chapters: Bool?

    var body: some View {
        let notes = filteredNotes
        let index = notes.firstIndex { $0.id == selectedNote?.id }
        GeometryReader { geo in
            let wide = geo.size.width >= 1100
            let showInfo = inspect ?? wide
            let showIndex = chapters ?? (geo.size.width >= 800)
            let inlineInfo = showInfo && geo.size.width >= (showIndex ? 960 : 740)
            VStack(spacing: 0) {
                toolbar(notes: notes, index: index, showInfo: showInfo, showIndex: showIndex)
                Divider()
                HStack(spacing: 0) {
                    if showIndex && geo.size.width >= 650 {
                        chapterSidebar.frame(width: min(230, max(172, geo.size.width * 0.21))).clipped()
                        Divider()
                    }
                    noteStream(notes).frame(minWidth: 0, maxWidth: .infinity).clipped()
                    if inlineInfo {
                        Divider()
                        inspector.frame(width: min(348, max(296, geo.size.width * 0.3))).clipped()
                    }
                }
                .overlay(alignment: .leading) {
                    if showIndex && geo.size.width < 650 {
                        Color.black.opacity(0.2).onTapGesture { chapters = false }
                        chapterSidebar.frame(width: 210).background(palette.surface)
                            .onChange(of: selectedChapter) { chapters = false }
                    }
                }
                .overlay(alignment: .trailing) {
                    if showInfo && !inlineInfo {
                        Color.black.opacity(0.2).onTapGesture { inspect = false }
                        inspector.frame(width: 320).background(palette.surface).clipped()
                    }
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
        .tint(palette.accent)
        .onAppear {
            restoreReadingPosition()
        }
        .onChange(of: selectedChapter) { _, _ in
            if !notes.contains(where: { $0.id == selectedNote?.id }) {
                selectedNote = notes.first
            }
            saveReadingPosition()
        }
        .onChange(of: selectedNote?.id, initial: true) { _, _ in
            appVM.readingFocus = selectedNote
            if let selectedNote { appVM.plan.visit(selectedNote) }
            saveReadingPosition()
        }
        .onChange(of: selectedNote?.isInTrash) { _, deleted in
            guard deleted == true else { return }
            if filteredNotes.isEmpty { selectedChapter = "全部" }
            selectedNote = filteredNotes.first
        }
        .onDisappear { appVM.readingFocus = nil }
        .sheet(isPresented: $showBookSummary) {
            BookSummaryView(book: book)
        }
        .alert("导出失败", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(exportError ?? "")
        }
    }

    private func toolbar(notes: [ReadingNote], index: Int?, showInfo: Bool, showIndex: Bool) -> some View {
        HStack(spacing: 8) {
            BookNotesIconButton(systemImage: "chevron.left", title: "返回书架") {
                appVM.selectedBook = nil
                appVM.selectedSidebarItem = .books
            }
            BookNotesIconButton(systemImage: "list.bullet", title: showIndex ? "隐藏目录" : "显示目录") {
                chapters = !showIndex
            }
            BookCoverView(book: book, size: .custom(width: 28, height: 38))
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Text(book.author ?? "未知作者")
                    .font(.callout)
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(1)
            .help(book.title)
            Spacer(minLength: 4)
            if let index {
                Text("\(index + 1) / \(notes.count)")
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
                BookNotesIconButton(systemImage: "chevron.up", title: "上一条") {
                    if index > 0 { selectedNote = notes[index - 1] }
                }
                .disabled(index == 0)
                BookNotesIconButton(systemImage: "chevron.down", title: "下一条") {
                    if index + 1 < notes.count { selectedNote = notes[index + 1] }
                }
                .disabled(index + 1 == notes.count)
            }
            BookNotesIconButton(systemImage: "sidebar.right", title: showInfo ? "隐藏摘录详情" : "显示摘录详情") {
                inspect = !showInfo
            }.disabled(notes.isEmpty)
            Menu {
                if let url = firstOpenURL {
                    Button("打开微信读书", systemImage: "arrow.up.forward.app") {
                        NSWorkspace.shared.open(url)
                    }
                    Divider()
                }
                Button("询问当前书摘", systemImage: "sparkles") {
                    if let selectedNote { appVM.assistant.start(notes: [selectedNote]) }
                }.disabled(selectedNote == nil)
                Button(selectedChapter == "全部" ? "总结全书核心要点" : "总结本章核心要点",
                       systemImage: "sparkles") {
                    appVM.assistant.start(.summary, notes: notes, title: selectedChapter == "全部" ? book.title : selectedChapter)
                }
                .disabled(notes.isEmpty)
                Button("批量对比追问", systemImage: "text.bubble") {
                    appVM.assistant.start(.ask, notes: notes, title: book.title, question: "对比这些观点，指出共同问题和分歧。")
                }
                .disabled(notes.isEmpty)
                AssistantActions(actions: [.map, .topics, .debate, .otherBooks], notes: book.activeNotes, title: book.title)
                Button("生成全书深度报告", systemImage: "doc.text.image") {
                    showBookSummary = true
                }
                Divider()
                Picker("书摘图片模板", selection: $cardTemplate) {
                    ForEach(ReadingCardTemplate.allCases) { template in
                        Text(template.label).tag(template)
                    }
                }
                .pickerStyle(.menu)
                if let note = selectedNote, !note.isInTrash {
                    Button("导出当前书摘图片", systemImage: "photo") {
                        do {
                            try ReadingCardExporter.export(note: note, template: cardTemplate)
                        } catch {
                            exportError = error.localizedDescription
                        }
                    }
                }
                Button("导出卡片组（前 9 条）", systemImage: "square.grid.3x3") {
                    do {
                        try ReadingCardExporter.exportBatch(notes: Array(notes.prefix(9)), template: cardTemplate)
                    } catch {
                        exportError = error.localizedDescription
                    }
                }
                .disabled(notes.isEmpty)
                Menu("同步到外部") {
                    ForEach(ExternalSyncService.Destination.allCases) { dest in
                        Button {
                            ExternalSyncService.saveToFile(book: book, destination: dest)
                        } label: {
                            Label("导出为 \(dest.label)", systemImage: dest.systemImage)
                        }
                        Button {
                            ExternalSyncService.copyToClipboard(book: book, destination: dest)
                        } label: {
                            Label("复制 \(dest.label) 格式", systemImage: "doc.on.doc")
                        }
                    }
                }
            } label: {
                Label("更多书籍操作", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
            .help("AI 总结、导出与同步")
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
    }

    private var chapterSidebar: some View {
        let notes = book.activeNotes
        let thoughts = notes.lazy.filter {
            $0.userNote?.isEmpty == false || $0.noteKind == "thought" || $0.noteKind == "review"
        }.count
        return VStack(alignment: .leading, spacing: 0) {
            columnTitle("章节目录")
            ScrollView {
                LazyVStack(spacing: 2) {
                    chapterButton(title: "全部", count: notes.count)
                    ForEach(chapterGroups, id: \.title) { group in
                        chapterButton(title: group.title, count: group.notes.count)
                    }
                }
                .padding(.horizontal, 8)
            }
            Text("\(notes.count) 摘录 · \(thoughts) 想法")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .padding(12)
        }
        .background(palette.surface.opacity(0.45))
    }

    private func columnTitle(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.semibold))
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
            .help(title)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func noteStream(_ notes: [ReadingNote]) -> some View {
        VStack(spacing: 0) {
            columnTitle(selectedChapter == "全部" ? "全书摘录" : selectedChapter)
            if notes.isEmpty {
                ContentUnavailableView("暂无摘录", systemImage: "note.text")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(notes) { note in
                                Button {
                                    if selectedNote?.id == note.id { appVM.openNote(note, in: filteredNotes) }
                                    else { selectedNote = note }
                                } label: {
                                    BookReaderRow(note: note, isSelected: selectedNote?.id == note.id)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selectedNote?.id == note.id ? .isSelected : [])
                                .draggable(note.id.uuidString)
                                .contextMenu {
                                    AssistantActions(actions: [.ask, .explain, .links, .reflect], notes: [note])
                                    Button(note.isFavorite ? "取消收藏" : "收藏") { appVM.toggleFavorite(note) }
                                    Button("打开详情") {
                                        appVM.openNote(note, in: filteredNotes)
                                        appVM.selectedBook = book
                                    }
                                }
                                .id(note.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 12)
                    }
                    .onChange(of: selectedNote?.id, initial: true) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var inspector: some View {
        if let note = selectedNote, !note.isInTrash {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    columnTitle("当前摘录")
                    BookNotesIconButton(systemImage: note.isFavorite ? "star.fill" : "star",
                                        title: note.isFavorite ? "取消收藏" : "加入收藏") {
                        appVM.toggleFavorite(note)
                    }
                    BookNotesIconButton(systemImage: "doc.on.doc", title: "复制原文摘录") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(note.highlight, forType: .string)
                        appVM.notice = WorkspaceNotice("已复制原文")
                    }
                }
                .padding(.trailing, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(note.chapter ?? "未分章")
                            .font(.callout)
                            .foregroundStyle(palette.textSecondary)
                        SelectableExcerpt(note: note, size: 16)
                        if let thought = note.userNote, !thought.isEmpty {
                            Label(thought.contains("AI · ") ? "批注与 AI 解读" : "我的想法", systemImage: "bubble.left")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(palette.accent)
                            Text(thought)
                                .lineSpacing(4)
                                .foregroundStyle(palette.textPrimary)
                                .textSelection(.enabled)
                        }
                        Divider()
                        inspectorRow("位置", note.location ?? "-")
                        if let createdAt = note.createdAt {
                            inspectorRow("记录时间", createdAt.shortString)
                        }
                        inspectorRow("复习次数", "\(note.reviewCount) 次")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .id(note.id)
                Divider()
                HStack {
                    Button {
                        appVM.selectedBook = book
                        appVM.openNote(note, in: filteredNotes)
                    } label: {
                        Label("详情", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.plain)
                    if selectedNote?.id == orderedNotes.last?.id {
                        Button("总结本书", systemImage: "sparkles") {
                            appVM.assistant.start(.summary, notes: book.activeNotes, title: book.title)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 12)
            }
        } else {
            ContentUnavailableView("选择一条摘录", systemImage: "text.quote")
        }
    }

    private func chapterButton(title: String, count: Int) -> some View {
        ChapterRowButton(
            title: title,
            count: count,
            isSelected: selectedChapter == title
        ) {
            selectedChapter = title
        }
    }

    private func inspectorRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
    }

    private var filteredNotes: [ReadingNote] {
        if selectedChapter == "全部" {
            return orderedNotes
        }
        return orderedNotes.filter { ($0.chapter?.isEmpty == false ? $0.chapter! : "未分章") == selectedChapter }
    }

    private var orderedNotes: [ReadingNote] {
        chapterGroups.flatMap(\.notes)
    }

    private var chapterGroups: [(title: String, notes: [ReadingNote])] {
        Self.groupedNotes(book.activeNotes)
    }

    static func groupedNotes(_ input: [ReadingNote]) -> [(title: String, notes: [ReadingNote])] {
        let grouped = Dictionary(grouping: input) { note in
            guard let title = note.chapter, !title.isEmpty else { return "未分章" }
            return title
        }
        return Self.orderedChapters(Array(grouped.keys)).map { title in
            let notes = (grouped[title] ?? []).sorted { lhs, rhs in
                let position = (lhs.location ?? "").localizedStandardCompare(rhs.location ?? "")
                if position != .orderedSame { return position == .orderedAscending }
                return (lhs.createdAt ?? lhs.importedAt) < (rhs.createdAt ?? rhs.importedAt)
            }
            return (title, notes)
        }
    }

    static func orderedChapters(_ titles: [String]) -> [String] {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .spellOut
        // 只转换章节编号，保留标题原文。排序键按章节生成，避免逐条笔记解析。
        func key(_ title: String) -> String {
            guard title.first == "第",
                  let end = title.firstIndex(where: { "章回节卷部篇".contains($0) }) else { return title }
            let digits = String(title[title.index(after: title.startIndex)..<end])
            guard let number = Int(digits) ?? formatter.number(from: digits)?.intValue else { return title }
            return "第\(number)" + title[end...]
        }
        return titles.map { (title: $0, key: key($0)) }.sorted {
            if $0.title == "未分章" { return false }
            if $1.title == "未分章" { return true }
            let order = $0.key.localizedStandardCompare($1.key)
            return order == .orderedSame ? $0.title < $1.title : order == .orderedAscending
        }.map(\.title)
    }

    private var firstOpenURL: URL? {
        if let sourceURL = book.activeNotes.first(where: { $0.sourceURL != nil })?.sourceURL {
            return URL(string: sourceURL)
        }
        return nil
    }

    private var readingPositionKey: String {
        "bookReaderPosition.\(book.id.uuidString)"
    }

    private var readingChapterKey: String {
        "bookReaderChapter.\(book.id.uuidString)"
    }

    private func restoreReadingPosition() {
        let savedChapter = UserDefaults.standard.string(forKey: readingChapterKey)
        if let savedChapter, savedChapter == "全部" || chapterGroups.contains(where: { $0.title == savedChapter }) {
            selectedChapter = savedChapter
        }
        if let noteIDString = UserDefaults.standard.string(forKey: readingPositionKey),
           let noteID = UUID(uuidString: noteIDString),
           let note = orderedNotes.first(where: { $0.id == noteID }) {
            if !filteredNotes.contains(where: { $0.id == noteID }) { selectedChapter = "全部" }
            selectedNote = note
        } else if selectedNote == nil || selectedNote?.isInTrash == true {
            selectedNote = filteredNotes.first
        }
    }

    private func saveReadingPosition() {
        UserDefaults.standard.set(selectedChapter, forKey: readingChapterKey)
        if let selectedNote {
            UserDefaults.standard.set(selectedNote.id.uuidString, forKey: readingPositionKey)
        }
    }

}

private struct BookReaderRow: View {
    let note: ReadingNote
    let isSelected: Bool
    @Environment(\.themePalette) private var palette
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(note.chapter?.isEmpty == false ? note.chapter! : "未分章")
                    .lineLimit(1)
                Spacer(minLength: 0)
                if note.isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(palette.accent)
                        .accessibilityLabel("已收藏")
                }
            }
            .font(.caption)
            .foregroundStyle(palette.textSecondary)
            Text(note.highlight)
                .font(.system(size: 14))
                .lineSpacing(4)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(4)
            if let thought = note.userNote, !thought.isEmpty {
                Label(thought, systemImage: "bubble.left")
                    .font(.callout)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? palette.selectionBackground : (isHovering ? palette.surfaceElevated : .clear),
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

private struct ChapterRowButton: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.themePalette) private var palette
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text("\(count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? palette.accent : palette.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? palette.selectionBackground : (isHovering ? palette.surfaceElevated.opacity(0.6) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { isHovering = $0 }
    }
}

private struct BookNotesIconButton: View {
    let systemImage: String
    let title: String
    let action: () -> Void

    @Environment(\.themePalette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(systemImage == "star.fill" ? palette.accent : palette.textSecondary)
                .frame(width: 28, height: 28)
                .background(hovering && isEnabled ? palette.surfaceElevated : .clear,
                            in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
        .onHover { hovering = $0 }
    }
}
