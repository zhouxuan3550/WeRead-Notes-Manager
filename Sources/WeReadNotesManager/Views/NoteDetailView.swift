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
    @State private var selectedText = ""
    @State private var showTools = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var copiedQuote = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                navigationBar
                    .opacity(!appVM.focusMode || showTools ? 1 : 0)
                    .allowsHitTesting(!appVM.focusMode || showTools)
                if appVM.focusMode {
                    Button("退出专注") { appVM.focusMode = false }.keyboardShortcut("f", modifiers: [.command,.shift]).hidden()
                }
                if appVM.focusMode && !showTools {
                    HStack {
                        Label("专注阅读", systemImage: "book")
                            .buttonStyle(.plain).foregroundStyle(palette.textSecondary)
                        Spacer()
                    }.padding(.horizontal, 20)
                }
            }
            .contentShape(Rectangle()).onHover { showTools = $0 }
            .animation(reduce ? nil : .easeOut(duration: 0.14), value: showTools)
            if !appVM.focusMode { Divider() }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    highlightSection
                    userNoteSection
                    if !appVM.focusMode {
                        DisclosureGroup("标签与摘录信息") {
                            metadataAndTagsSection.padding(.top, 12)
                        }.foregroundStyle(palette.textSecondary)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .frame(maxWidth: width)
                .frame(maxWidth: .infinity, alignment: .top)
                .background { ReadingAnchor(id:note.id) }
            }
            .id(note.id)
        }
        .onChange(of: note.id) { selectedText = ""; copiedQuote = false }
        .onExitCommand {
            if !selectedText.isEmpty { selectedText = "" }
            else if appVM.focusMode { appVM.focusMode = false }
        }
        .safeAreaInset(edge: .bottom) {
            if !selectedText.isEmpty { selectionActions }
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
        .animation(reduce ? nil : .easeInOut(duration: 0.2), value: statusMessage)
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
            Button(action: { if appVM.focusMode { appVM.focusMode = false } else { returnToBook() } }) {
                Label(appVM.focusMode ? "退出专注" : (appVM.selectedSidebarItem == .books ? "返回本书" : "返回"), systemImage: "chevron.left")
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
                    .foregroundStyle(palette.brandBrown)
                    .draggable(note.id.uuidString)
                Spacer()
                if !appVM.focusMode {
                Button("专注阅读", systemImage: "arrow.up.left.and.arrow.down.right") {
                    appVM.focusMode = true
                }.keyboardShortcut("f",modifiers:[.command,.shift]).help("专注阅读").labelStyle(.iconOnly)
                }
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
            }.buttonStyle(.plain).foregroundStyle(palette.textSecondary)
            SelectableExcerpt(note: note, size: size, spacing: spacing, paragraph: paragraph, serif: serif) { selectedText = $0 }
        }
    }

    private var selectionActions: some View {
        HStack(spacing: 8) {
            Button("复制", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                if NSPasteboard.general.setString(selectedText, forType: .string) {
                    appVM.notice = WorkspaceNotice("已复制所选文字")
                }
            }
            Button(note.isFavorite ? "已收藏" : "收藏", systemImage: note.isFavorite ? "star.fill" : "star") {
                appVM.toggleFavorite(note)
            }.modifier(FavoriteFeedback(active: note.isFavorite)).help("收藏整条书摘")
            Button("解释") { askSelection(.explain, "结合原文解释") }
            Button("找关联") { askSelection(.links, "找出与这段文字相关的书摘，并标注出处") }
            Button("问 AI", systemImage: "sparkles") { askSelection(.ask, "关于这段话") }
                .foregroundStyle(palette.accent)
            Button("收起", systemImage: "xmark") { selectedText = "" }.labelStyle(.iconOnly)
        }
        .buttonStyle(.plain).font(WorkspaceLayout.body)
        .padding(12).background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle))
        .padding(.bottom, 16)
    }

    private func askSelection(_ action: ReadingAction, _ instruction: String) {
        appVM.assistant.start(action, notes: [note], title: "所选文字与原摘录",
                              question: "\(instruction)：「\(selectedText)」")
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
                    .modifier(FavoriteFeedback(active: note.isFavorite))
                    .foregroundStyle(note.isFavorite ? palette.accent : palette.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .help(note.isFavorite ? "取消收藏" : "收藏")
            Button(action: startEditing) {
                Label("编辑", systemImage: "pencil")
            }.labelStyle(.iconOnly).help("编辑书摘和想法")
            Menu {
                Button("标记为已复习", systemImage: "checkmark.circle") {
                    appVM.markReviewed(note)
                }.disabled(note.isReviewed && !SpacedRepetitionService.currentState(of: note).isDue)
                Button("对照阅读", systemImage: "macwindow.on.rectangle") { compare() }
                Button("问 AI", systemImage: "sparkles") { appVM.assistant.start(notes: [note]) }
                    .disabled(note.isInTrash)
                Divider()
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
        if appVM.readingOrder.contains(note.id) {
            let map = appVM.activeNoteMap
            return appVM.readingOrder.compactMap { map[$0] }
        }
        return BookNotesView.groupedNotes(note.book?.activeNotes ?? []).flatMap(\.notes)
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
                        appVM.notice = WorkspaceNotice("笔记已保存")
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
