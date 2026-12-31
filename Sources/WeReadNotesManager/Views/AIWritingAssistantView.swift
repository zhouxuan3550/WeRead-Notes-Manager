import SwiftUI
import SwiftData

// MARK: - AI 写作助手
//
// 基于笔记库，让 AI 生成：
// - 📝 读书札记：把零散划线整理成一篇博客/公众号文章
// - 💡 主题文章：围绕某一主题输出长文
// - 🎯 行动清单：把笔记里的"启发"转化为可执行行动
// - ✍️ 读书卡片：单条笔记的扩展评注
//
// 复用 AIChatService，复用 NoteEmbeddingService 做相关笔记检索。

struct AIWritingAssistantView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext

    @State private var selectedGenre: WritingGenre = .essay
    @State private var topic: String = ""
    @State private var output: String = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var relatedNotes: [ReadingNote] = []
    @State private var expandedNoteIDs: Set<UUID> = []
    @State private var saveStatus: String?

    @Environment(\.themePalette) private var palette

    enum WritingGenre: String, CaseIterable, Identifiable {
        case essay = "读书札记"
        case article = "主题长文"
        case actions = "行动清单"
        case review = "书评"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .essay: return "doc.text"
            case .article: return "text.book.closed"
            case .actions: return "checkmark.square"
            case .review: return "star.bubble"
            }
        }

        var subtitle: String {
            switch self {
            case .essay: return "把零散划线整理成一篇长文"
            case .article: return "围绕一个主题输出深度文章"
            case .actions: return "把笔记里的启发转化为行动"
            case .review: return "为某本书生成完整书评"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Label("AI 写作助手", systemImage: "square.and.pencil")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            HSplitView {
                configPanel
                    .frame(minWidth: 276, idealWidth: 300, maxWidth: 420)
                outputPanel
                    .frame(minWidth: 340)
            }
        }
        .frame(minWidth: 680, minHeight: 560)
        .background(palette.background)
    }

    // MARK: - 左侧配置

    private var configPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("文章类型")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(WritingGenre.allCases) { genre in
                        let selected = selectedGenre == genre
                        Button {
                            selectedGenre = genre
                        } label: {
                            Label(genre.rawValue, systemImage: genre.systemImage)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(selected ? palette.selectionBackground : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(genre.subtitle)
                    }
                }
            }

            // 主题输入
            VStack(alignment: .leading, spacing: 6) {
                Text(topicLabel)
                    .font(.headline)
                TextField(topicPlaceholder, text: $topic, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...4)
                    .padding(8)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel(topicLabel)
                    .onChange(of: topic) { _, _ in
                        refreshRelatedNotes()
                    }
            }

            // 相关笔记
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("引用笔记")
                        .font(.headline)
                    Spacer()
                    Text("\(relatedNotes.count) 条")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(relatedNotes.prefix(30)) { note in
                            RelatedNoteRow(
                                note: note,
                                expanded: expandedNoteIDs.contains(note.id),
                                toggle: { toggleExpand(note) }
                            )
                        }
                        if relatedNotes.isEmpty {
                            Text(topic.isEmpty ? "暂无引用笔记" : "没有匹配的笔记")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .padding(.vertical, 20)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }

            // 生成按钮
            Button {
                Task { await generate() }
            } label: {
                HStack(spacing: 8) {
                    if isGenerating {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(isGenerating ? "生成中..." : "开始生成")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TactileButtonStyle(isAccent: true, cornerRadius: 8, minHeight: 36))
            .disabled(isGenerating || topic.isEmpty || relatedNotes.isEmpty)
        }
        .padding(16)
        .background(palette.surface)
    }

    private var topicLabel: String {
        switch selectedGenre {
        case .essay: return "写作主题"
        case .article: return "文章主题"
        case .actions: return "关注的方向"
        case .review: return "书名"
        }
    }

    private var topicPlaceholder: String {
        switch selectedGenre {
        case .essay: return "例如：不确定性"
        case .article: return "例如：成长与自我欺骗"
        case .actions: return "例如：时间管理"
        case .review: return "例如：思考，快与慢"
        }
    }

    // MARK: - 右侧输出

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("生成结果")
                    .font(.headline)
                Spacer()
                if !output.isEmpty && !isGenerating {
                    Button {
                        copyToClipboard()
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("复制到剪贴板")

                    Menu {
                        Button {
                            copyAsMarkdown()
                        } label: {
                            Label("复制为 Markdown", systemImage: "doc.richtext")
                        }
                        Button {
                            copyAsHTML()
                        } label: {
                            Label("复制为 HTML", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        Button {
                            shareViaEmail()
                        } label: {
                            Label("发送邮件", systemImage: "envelope")
                        }
                        Button {
                            shareToSocial()
                        } label: {
                            Label("分享到社交", systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle")
                    }
                    .labelStyle(.iconOnly)
                    .help("更多操作")
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 32)

                    Button {
                        saveAsNote()
                    } label: {
                        Label("存为笔记", systemImage: "tray.and.arrow.down")
                    }
                    .flatActionButton(.accent, height: 32)

                    Button {
                        exportMarkdown()
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("导出 Markdown")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(palette.error)
                        .textSelection(.enabled)
                        .padding(20)
                } else if output.isEmpty && !isGenerating {
                    ContentUnavailableView("等待生成", systemImage: "wand.and.stars")
                } else {
                    Text(output.isEmpty ? "正在生成..." : output)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(20)
                }
            }

            if let saveStatus {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.success)
                    Text(saveStatus)
                        .font(.caption)
                }
                .padding(12)
            }
        }
    }

    // MARK: - 动作

    private func toggleExpand(_ note: ReadingNote) {
        if expandedNoteIDs.contains(note.id) {
            expandedNoteIDs.remove(note.id)
        } else {
            expandedNoteIDs.insert(note.id)
        }
    }

    private func refreshRelatedNotes() {
        let query = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            relatedNotes = []
            return
        }
        // 先用 embedding 找相关的 10 条
        let allNotes = appVM.allNotes.filter { !$0.isInTrash }
        let retriever = NoteRetriever(notes: allNotes)
        let semanticMatches = retriever.topK(query: query, k: 10).map(\.note)
        // 再补一个关键词匹配
        let lower = query.lowercased()
        let keywordMatches = allNotes.filter { note in
            note.highlight.lowercased().contains(lower)
                || (note.userNote?.lowercased().contains(lower) ?? false)
                || (note.chapter?.lowercased().contains(lower) ?? false)
        }
        // 合并去重
        var seen = Set<UUID>()
        relatedNotes = (semanticMatches + keywordMatches).filter { note in
            if seen.contains(note.id) { return false }
            seen.insert(note.id)
            return true
        }.prefix(30).map { $0 }
    }

    private func generate() async {
        errorMessage = nil
        output = ""
        isGenerating = true
        defer { isGenerating = false }

        do {
            let context = try AINoteContext.build(relatedNotes)
            let service = try AIChatService.configured()
            for try await chunk in service.askStream(input: buildPrompt(notes: context)) {
                output += chunk
            }
        } catch {
            output = ""
            errorMessage = error.localizedDescription
        }
    }

    private func buildPrompt(notes: String) -> String {
        switch selectedGenre {
        case .essay:
            return """
            基于以下用户笔记，写一篇 800-1200 字的读书札记。
            主题：\(topic)

            要求：
            - 开篇用一个具体场景或反问引入
            - 中段 3-5 个段落，每段一个核心观点
            - 引用具体笔记内容（标注 [笔记 N]）
            - 结尾呼应开头，给出开放式思考
            - 文风自然、有个人视角，不要 AI 套话

            笔记：
            \(notes)
            """
        case .article:
            return """
            围绕「\(topic)」写一篇 1500-2500 字的深度文章。
            用用户笔记里的素材作为论据。

            要求：
            - 大标题 + 副标题
            - 引言 / 主体（3-5 节，每节有小标题） / 结论
            - 每节要有具体论据，引用笔记（标注 [笔记 N]）
            - 加入你自己的判断和延伸思考
            - 避免空洞总结，多用具体场景和反直觉观点

            笔记：
            \(notes)
            """
        case .actions:
            return """
            从以下笔记里提取"可执行行动清单"。
            关注方向：\(topic)

            要求：
            - 输出 8-15 条具体行动，每条一句话
            - 行动必须可立即开始（不是"多读书"这种空话）
            - 按优先级分组：立刻 / 本周 / 长期
            - 标注触发该行动的笔记编号

            笔记：
            \(notes)
            """
        case .review:
            return """
            为《\(topic)》写一篇 1000-1500 字的书评。

            要求：
            - 这本书讲了什么（用 3 段说清楚）
            - 最值得读的 3 个观点
            - 这本书的局限是什么
            - 推荐给谁、不推荐给谁
            - 用"普通读者"口吻，不要营销腔

            用户笔记（来自该书）：
            \(notes)
            """
        }
    }

    private func copyToClipboard() {
        #if canImport(AppKit)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(output, forType: .string)
        saveStatus = "已复制到剪贴板"
        #endif
    }

    private func saveAsNote() {
        let book = appVM.books.first ?? Book(title: "AI 写作")
        modelContext.insert(book)
        let note = ReadingNote(
            book: book,
            chapter: "AI 生成 · \(selectedGenre.rawValue)",
            highlight: String(output.prefix(200)),
            userNote: output,
            source: "ai-writing"
        )
        modelContext.insert(note)
        do {
            try modelContext.save()
            saveStatus = "已存为笔记"
        } catch {
            saveStatus = "保存失败：\(error.localizedDescription)"
        }
    }

    private func exportMarkdown() {
        #if canImport(AppKit)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .text]
        panel.nameFieldStringValue = "AI-写作-\(Date().shortString).md"
        if panel.runModal() == .OK, let url = panel.url {
            try? output.write(to: url, atomically: true, encoding: .utf8)
            saveStatus = "已导出到 \(url.lastPathComponent)"
        }
        #endif
    }

    private func copyAsMarkdown() {
        #if canImport(AppKit)
        let md = renderAsMarkdown()
        let pb = NSPasteboard.general
        pb.clearContents()
        // 同时设置纯文本和 markdown 类型
        pb.setString(md, forType: .string)
        if #available(macOS 11.0, *) {
            pb.setString(md, forType: .init("public.markdown"))
        }
        saveStatus = "已复制为 Markdown"
        #endif
    }

    private func copyAsHTML() {
        #if canImport(AppKit)
        let html = renderAsHTML()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(html, forType: .html)
        pb.setString(stripMarkdown(output), forType: .string)
        saveStatus = "已复制为 HTML"
        #endif
    }

    private func shareViaEmail() {
        #if canImport(AppKit)
        let subject = "【树懒书摘】\(selectedGenre.rawValue) · \(topic)"
        let body = renderAsMarkdown()
        let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedBody = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "mailto:?subject=\(encodedSubject)&body=\(encodedBody)") else { return }
        NSWorkspace.shared.open(url)
        saveStatus = "已唤起邮件客户端"
        #endif
    }

    private func shareToSocial() {
        #if canImport(AppKit)
        let summary = String(output.prefix(200))
        let twitterURL = "https://twitter.com/intent/tweet?text=\(summary.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
        let weiboURL = "https://service.weibo.com/share/share.php?title=\(summary.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"

        let panel = NSAlert()
        panel.messageText = "分享到社交平台"
        panel.informativeText = "选择平台"
        panel.addButton(withTitle: "𝕏 (Twitter)")
        panel.addButton(withTitle: "微博")
        panel.addButton(withTitle: "取消")

        let response = panel.runModal()
        let urlString: String?
        switch response {
        case .alertFirstButtonReturn: urlString = twitterURL
        case .alertSecondButtonReturn: urlString = weiboURL
        default: urlString = nil
        }
        if let str = urlString, let url = URL(string: str) {
            NSWorkspace.shared.open(url)
            saveStatus = "已打开分享页面"
        }
        #endif
    }

    // MARK: - 渲染辅助

    private func renderAsMarkdown() -> String {
        let date = Date().shortString
        var md = "# \(selectedGenre.rawValue) · \(topic)\n\n"
        md += "_生成于 \(date) · 树懒书摘_\n\n"
        md += "---\n\n"
        md += output
        md += "\n\n---\n\n"
        md += "## 参考笔记\n\n"
        for (i, note) in relatedNotes.filter({ !$0.isInTrash }).prefix(10).enumerated() {
            let book = note.book?.title ?? "未知"
            md += "[\(i + 1)] 《\(book)》\(note.chapter.map { " · \($0)" } ?? "")\n"
            md += "> \(note.highlight)\n\n"
        }
        return md
    }

    private func renderAsHTML() -> String {
        let escaped = output
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "<br/>")
        return """
        <html><body style="font-family: -apple-system, sans-serif; line-height: 1.7; padding: 24px;">
        <h1>\(selectedGenre.rawValue) · \(topic)</h1>
        <p><em>生成于树懒书摘</em></p>
        <hr/>
        <p>\(escaped)</p>
        </body></html>
        """
    }

    private func stripMarkdown(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "##", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "> ", with: "")
    }
}

// MARK: - 相关笔记行

struct RelatedNoteRow: View {
    let note: ReadingNote
    let expanded: Bool
    let toggle: () -> Void

    @Environment(\.themePalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(palette.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.book?.title ?? "未知书")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text(note.highlight)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(expanded ? 6 : 1)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .accessibilityValue(expanded ? "已展开" : "已折叠")
    }
}
