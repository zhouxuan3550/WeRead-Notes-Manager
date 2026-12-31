import AppKit
import SwiftData
import SwiftUI

struct NoteDetailView: View {
    let note: ReadingNote
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @State private var editFailure: String?
    @State private var isEditing = false
    @State private var editHighlight = ""
    @State private var editUserNote = ""
    @State private var editChapter = ""
    @State private var editLocation = ""
    @State private var exportError: String?
    @State private var statusMessage: String?
    @State private var showWritingCard = false
    @State private var showDeleteConfirmation = false
    @AppStorage("reader.size") private var size = 19.0
    @AppStorage("reader.width") private var width = 800.0
    @AppStorage("reader.spacing") private var spacing = 8.0
    @AppStorage("reader.paragraph") private var paragraph = 12.0
    @AppStorage("reader.serif") private var serif = true
    @State private var typeSettings = false
    @State private var copiedQuote = false

    var body: some View {
        VStack(spacing: 0) {
            navigationBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    highlightSection
                    userNoteSection
                    Divider()
                    if !appVM.focusMode { metadataAndTagsSection }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .frame(maxWidth: width)
                .frame(maxWidth: .infinity, alignment: .top)
                .background { ReadingAnchor(id:note.id) }
            }
            .id(note.id)
        }
        .tint(palette.accent)
        .sheet(isPresented: $isEditing) {
            editSheet
        }
        .sheet(isPresented: $showWritingCard) {
            WritingCardGeneratorView(note: note)
        }
        .alert("导出失败", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(exportError ?? "")
        }
        .safeAreaInset(edge: .bottom) {
            if let statusMessage {
                Text(statusMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .background(palette.surfaceElevated)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: statusMessage)
    }

    // MARK: - Sharing helpers (Feature 8)

    private func renderShareText() -> String {
        let bookTitle = note.book?.title ?? "未知书籍"
        let author = note.book?.author.map { " · \($0)" } ?? ""
        var text = "> \(note.highlight)\n>\n> ——《\(bookTitle)》\(author)"
        if let userNote = note.userNote, !userNote.isEmpty {
            text += "\n\n我的想法：\(userNote)"
        }
        return text
    }

    private func renderMarkdownQuote() -> String {
        let bookTitle = note.book?.title ?? "未知书籍"
        let author = note.book?.author.map { "_\($0)_" } ?? ""
        var md = "> \(note.highlight)\n>\n> ——《\(bookTitle)》\(author)"
        if let userNote = note.userNote, !userNote.isEmpty {
            md += "\n\n**我的想法**：\(userNote)"
        }
        return md
    }

    private var navigationBar: some View {
        let notes = orderedNotes
        let index = notes.firstIndex { $0.id == note.id }
        let previous = index.flatMap { $0 > 0 ? notes[$0 - 1] : nil }
        let next = index.flatMap { $0 + 1 < notes.count ? notes[$0 + 1] : nil }
        return HStack(spacing: 10) {
            Button(action: returnToBook) {
                Label(appVM.selectedSidebarItem == .books ? "返回本书" : "返回", systemImage: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: [.command])
            Divider().frame(height: 16)
            Button {
                navigate(to: previous)
            } label: {
                Label("上一条笔记", systemImage: "arrow.left")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
            }
            .disabled(previous == nil)
            .help(previous.map { "上一条：\(shortTitle(for: $0))" } ?? "已经是第一条")
            .keyboardShortcut(.leftArrow, modifiers: [])
            if let index {
                Text("\(index + 1) / \(notes.count)")
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            Button {
                navigate(to: next)
            } label: {
                Label("下一条笔记", systemImage: "arrow.right")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
            }
            .disabled(next == nil)
            .help(next.map { "下一条：\(shortTitle(for: $0))" } ?? "已经是最后一条")
            .keyboardShortcut(.rightArrow, modifiers: [])
            Spacer()
            actionButtons
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .frame(height: 60)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = note.book?.title {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            let details = [note.book?.author, note.chapter].compactMap { $0 }.filter { !$0.isEmpty }
            if !details.isEmpty {
                Text(details.joined(separator: " · "))
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var highlightSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("原文摘录", systemImage: "quote.opening")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(palette.accent)
                Spacer()
                Button("专注阅读",systemImage:appVM.focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    appVM.focusMode.toggle()
                }.keyboardShortcut("f",modifiers:[.command,.shift]).help(appVM.focusMode ? "退出专注" : "专注阅读").labelStyle(.iconOnly)
                Button("对照阅读",systemImage:"macwindow.on.rectangle") { compare() }.labelStyle(.iconOnly).help("在独立窗口对照")
                Button("阅读排版",systemImage:"textformat.size") { typeSettings.toggle() }.labelStyle(.iconOnly).help("阅读排版")
                    .popover(isPresented:$typeSettings) {
                        Grid(alignment:.leading,verticalSpacing:12) {
                            GridRow { Text("字号"); Slider(value:$size,in:15...32,step:1) }
                            GridRow { Text("行距"); Slider(value:$spacing,in:2...20,step:1) }
                            GridRow { Text("段距"); Slider(value:$paragraph,in:0...32,step:1) }
                            GridRow { Text("宽度"); Slider(value:$width,in:480...1200,step:20) }
                            Toggle("衬线字体",isOn:$serif)
                        }.padding().frame(width:260)
                    }
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(note.highlight, forType: .string)
                    copiedQuote = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        copiedQuote = false
                    }
                } label: {
                    Label(copiedQuote ? "已复制" : "复制原文", systemImage: copiedQuote ? "checkmark" : "doc.on.doc")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(copiedQuote ? palette.accent : palette.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("复制原文")
            }
            SelectableExcerpt(note: note, size: size, spacing: spacing, paragraph: paragraph, serif: serif)
                .draggable(note.id.uuidString)
        }
    }

    private func compare() {
        let content = ScrollView {
            VStack(alignment:.leading, spacing:18) {
                Text(note.book?.title ?? "书摘").font(.headline)
                Text(note.highlight).font(.system(size:size,design:serif ? .serif : .default)).lineSpacing(spacing)
                if let thought = note.userNote { Divider(); Text(thought).foregroundStyle(.secondary) }
            }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(28)
        }.frame(minWidth:340,minHeight:300)
        let window = NSWindow(contentViewController:NSHostingController(rootView:content))
        window.title = note.book?.title ?? "对照阅读"
        window.setContentSize(NSSize(width:540,height:640))
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    @ViewBuilder
    private var userNoteSection: some View {
        if let thought = note.userNote, !thought.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                let blocks = thought.components(separatedBy:"\n\n")
                ForEach(blocks.indices,id:\.self) { i in
                    let ai = blocks[i].hasPrefix("AI · ")
                    Text(ai ? "AI 解读" : "我的想法").font(.callout.bold()).foregroundStyle(palette.accent)
                    Text(ai ? String(blocks[i].dropFirst(5)) : blocks[i])
                        .font(.system(size:15)).lineSpacing(6).textSelection(.enabled)
                }
            }
            .simultaneousGesture(TapGesture(count:2).onEnded { startEditing() })
            .padding(.leading, 16)
            .overlay(alignment: .leading) {
                Rectangle().fill(palette.accent.opacity(0.5)).frame(width: 2)
            }
        } else {
            Button(action: startEditing) {
                Label("添加想法", systemImage: "square.and.pencil")
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
        }
    }

    private var metadataAndTagsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 8) {
                if let createdAt = note.createdAt {
                    metaBadge(icon: "calendar", text: "创建于 \(createdAt.shortString)")
                }

                metaBadge(icon: "clock", text: "导入于 \(note.importedAt.shortString)")

                metaBadge(icon: "character.book.closed", text: "\(note.highlight.count) 字")

                if note.reviewCount > 0 {
                    metaBadge(icon: "arrow.clockwise", text: "已复习 \(note.reviewCount) 次")
                }

                if let lastReviewed = note.lastReviewedAt {
                    metaBadge(icon: "checkmark.circle", text: "上次复习 \(lastReviewed.shortString)")
                }

                if let location = note.location, !location.isEmpty {
                    metaBadge(icon: "mappin.and.ellipse", text: location)
                        .frame(maxWidth: 280, alignment: .leading)
                        .help(location)
                }
            }

            TagChipEditor(note: note)
        }
    }

    private func metaBadge(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textTertiary)
            Text(text)
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                appVM.toggleFavorite(note)
            } label: {
                Label(note.isFavorite ? "取消收藏" : "收藏", systemImage: note.isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(note.isFavorite ? palette.accent : palette.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .help(note.isFavorite ? "取消收藏" : "收藏")
            Button {
                appVM.markReviewed(note)
            } label: {
                Label(note.isReviewed ? "已复习" : "标记复习", systemImage: note.isReviewed ? "checkmark.circle.fill" : "checkmark.circle")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(note.isReviewed ? palette.accent : palette.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .help(note.isReviewed ? "已复习" : "标记复习")
            Button(action: startEditing) {
                Label("编辑", systemImage: "pencil")
            }
            Button {
                appVM.assistant.start(notes: [note])
            } label: {
                Label("问 AI", systemImage: "sparkles")
            }
            .foregroundStyle(palette.accent)
            .disabled(note.isInTrash)

            Menu {
                Menu("生成卡片") {
                    ForEach(ReadingCardTemplate.allCases) { template in
                        Button(template.label, systemImage: "photo") {
                            do {
                                try ReadingCardExporter.export(note: note, template: template)
                            } catch {
                                exportError = error.localizedDescription
                            }
                        }
                    }
                }
                Button {
                    showWritingCard = true
                } label: {
                    Label("生成素材卡", systemImage: "rectangle.stack")
                }
                .disabled(note.isInTrash)

                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(renderMarkdownQuote(), forType: .string)
                    statusMessage = "已复制 Markdown 引用"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        statusMessage = nil
                    }
                } label: {
                    Label("复制 Markdown 引用", systemImage: "doc.on.doc")
                }

                if let sourceURL = note.sourceURL, let url = URL(string: sourceURL) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("打开微信读书", systemImage: "arrow.up.forward.app")
                    }
                }

                Button {
                    exportToAnki()
                } label: {
                    Label("导出 Anki", systemImage: "rectangle.on.rectangle")
                }

                ShareLink(
                    item: renderShareText(),
                    subject: Text(note.book?.title ?? "书摘"),
                    message: Text(note.highlight),
                    preview: SharePreview(
                        note.book?.title ?? "书摘",
                        image: Image(systemName: "book")
                    )
                ) {
                    Label("系统分享...", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("移到回收站", systemImage: "trash")
                }
            } label: {
                Label("更多操作", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
            .help("生成卡片、分享、导出与删除")
            .confirmationDialog(
                "确认删除此条笔记？",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("删除笔记", role: .destructive) {
                    appVM.deleteNote(note, context: modelContext)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("移到回收站后，可在清理前恢复。")
            }
        }
    }

    private func startEditing() {
        editFailure = nil
        editHighlight = note.highlight
        editUserNote = note.userNote ?? ""
        editChapter = note.chapter ?? ""
        editLocation = note.location ?? ""
        isEditing = true
    }

    private var orderedNotes: [ReadingNote] {
        guard let book = note.book else {
            return []
        }
        return book.activeNotes.sorted {
            let left = "\($0.chapter ?? "未分章")|\($0.location ?? "")|\($0.createdAt?.timeIntervalSince1970 ?? 0)"
            let right = "\($1.chapter ?? "未分章")|\($1.location ?? "")|\($1.createdAt?.timeIntervalSince1970 ?? 0)"
            return left.localizedStandardCompare(right) == .orderedAscending
        }
    }

    private func shortTitle(for note: ReadingNote) -> String {
        let text = note.highlight.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 22 else {
            return text
        }
        return String(text.prefix(22)) + "..."
    }

    private func returnToBook() {
        if appVM.selectedSidebarItem != .books { appVM.selectedBook = nil }
        else if let book = note.book {
            appVM.selectedBook = book
            appVM.selectedSidebarItem = .books
        }
        appVM.selectedNote = nil
    }

    private func navigate(to destination: ReadingNote?) {
        guard let destination, !destination.isInTrash else { return }
        appVM.selectedBook = destination.book
        appVM.selectedNote = destination
    }

    private var editSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let editFailure { Text(editFailure).foregroundStyle(.red).lineLimit(2) }
            Text("编辑笔记与划线")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            VStack(alignment: .leading, spacing: 6) {
                Text("划线原文")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                ThemedTextEditor(text: $editHighlight, minHeight: 90)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("我的想法与批注")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                ThemedTextEditor(text: $editUserNote, minHeight: 70)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("章节")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    TextField("章节名称", text: $editChapter)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("位置 / 页码")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    TextField("例如：第42页 或 35%", text: $editLocation)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Button("取消") { isEditing = false }
                    .keyboardShortcut(.cancelAction)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button("保存修改") {
                    let old = (note.highlight, note.userNote, note.chapter, note.location, note.updatedAt)
                    note.highlight = editHighlight.trimmingCharacters(in: .whitespaces)
                    let un = editUserNote.trimmingCharacters(in: .whitespaces)
                    note.userNote = un.isEmpty ? nil : un
                    let ch = editChapter.trimmingCharacters(in: .whitespaces)
                    note.chapter = ch.isEmpty ? nil : ch
                    let loc = editLocation.trimmingCharacters(in: .whitespaces)
                    note.location = loc.isEmpty ? nil : loc
                    note.updatedAt = Date()
                    do {
                        try modelContext.save()
                        appVM.noteChanged()
                        NotificationCenter.default.post(name: .libraryContentChanged, object: nil)
                        isEditing = false
                    } catch {
                        (note.highlight, note.userNote, note.chapter, note.location, note.updatedAt) = old
                        editFailure = error.localizedDescription
                    }
                }
                .flatActionButton(.accent, height: 32)
                .disabled(editHighlight.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 480, height: 460)
        .background(palette.background)
    }

    private struct ThemedTextEditor: View {
        @Binding var text: String
        var minHeight: CGFloat
        @Environment(\.themePalette) private var palette

        var body: some View {
            TextEditor(text: $text)
                .font(.system(size: 14))
                .foregroundStyle(palette.textPrimary)
                .scrollContentBackground(.hidden)
                .frame(minHeight: minHeight)
                .padding(4)
                .background(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(palette.borderMedium, lineWidth: 1)
                )
        }
    }
    
    // MARK: - Anki 导出
    
    private func exportToAnki() {
        let csv = AnkiExporter.exportToCSV(notes: [note])
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "weread-note-\(note.id.uuidString.prefix(8)).txt"
        panel.prompt = "导出"
        
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                statusMessage = "已导出 Anki 卡片"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    statusMessage = nil
                }
            } catch {
                exportError = error.localizedDescription
            }
        }
    }
}
