import SwiftUI
import SwiftData
import AppKit

/// AI 助手视图 - 提供实用的笔记处理功能，跨书问答基于 RAG 检索。
struct CrossNoteAskView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @Query(sort: \Book.updatedAt, order: .reverse) private var allBooks: [Book]

    @State private var selectedBook: Book?
    @State private var selectedNoteIDs: Set<UUID> = []
    @State private var isProcessing = false
    @State private var resultText = ""
    @State private var errorMessage: String?
    @State private var citations: [Citation] = []
    @State private var question = ""

    enum QuickAction {
        case summarize
        case extractKeyPoints
        case generateTags
        case translate
        case rewrite
        case createFlashcards
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            HStack(spacing: 0) {
                noteSelectionPanel
                    .frame(width: 264)

                Divider()

                aiProcessingPanel
            }
        }
        .frame(minWidth: 680, minHeight: 560)
        .background(palette.background)
    }

    private var header: some View {
        HStack {
            Label("AI 助手", systemImage: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("多轮对话", systemImage: "text.bubble") {
                appVM.assistant.start(notes: selectedNotes.isEmpty ? (selectedBook?.activeNotes ?? []) : selectedNotes,
                                      title: selectedBook?.title ?? "跨书问答", question: question)
            }.flatActionButton(height: 30).disabled(isProcessing || availableNotes.isEmpty)
            if isProcessing {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("处理中...")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var noteSelectionPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("选择书籍")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)

                Picker("选择书籍", selection: Binding(
                    get: { selectedBook },
                    set: { selectedBook = $0; selectedNoteIDs.removeAll() }
                )) {
                    Text("全部书籍").tag(Book?.none)
                    if !allBooks.isEmpty {
                        Divider()
                        ForEach(allBooks.filter { !$0.isDemoOnly }) { book in
                            Text(book.title).tag(book as Book?)
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .padding(.horizontal, 12)
            }

            Divider().padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("选择笔记 (\(selectedNoteIDs.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    if !selectedNoteIDs.isEmpty {
                        Button("清空") {
                            selectedNoteIDs.removeAll()
                        }
                        .flatActionButton(height: 32)
                        .controlSize(.mini)
                    }
                }
                .frame(height: 32)
                .padding(.horizontal, 16)

                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(availableNotes) { note in
                            NoteSelectionRow(
                                note: note,
                                isSelected: selectedNoteIDs.contains(note.id)
                            ) {
                                if selectedNoteIDs.contains(note.id) {
                                    selectedNoteIDs.remove(note.id)
                                } else {
                                    selectedNoteIDs.insert(note.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            Divider().padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 8) {
                Text("快捷选择")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)

                HStack(spacing: 8) {
                    Button("全部") {
                        selectedNoteIDs = Set(availableNotes.map { $0.id })
                    }
                    Button("收藏") {
                        selectedNoteIDs = Set(availableNotes.filter { $0.isFavorite }.map { $0.id })
                    }
                    Button("未复习") {
                        selectedNoteIDs = Set(availableNotes.filter { !$0.isReviewed }.map { $0.id })
                    }
                }
                .flatActionButton(height: 32)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(palette.surface)
    }

    private var aiProcessingPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("快捷功能")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 8)], spacing: 8) {
                quickAction("总结笔记", "doc.text.magnifyingglass", .summarize)
                quickAction("提取要点", "list.bullet", .extractKeyPoints)
                quickAction("生成标签", "tag", .generateTags)
                quickAction("中英互译", "globe", .translate)
                quickAction("润色改写", "wand.and.stars", .rewrite)
                quickAction("制作闪卡", "rectangle.on.rectangle", .createFlashcards)
            }
            .disabled(isProcessing || selectedNoteIDs.isEmpty)

            Divider()

            HStack {
                Text("跨书问答")
                    .font(.headline)
                Spacer()
                Text("基于已选的 \(selectedNoteIDs.count) 条笔记")
                    .font(.callout)
                    .foregroundStyle(palette.textSecondary)
            }
            HStack(alignment: .bottom) {
                TextEditor(text: $question)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 70)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel("跨书问题")
                Button {
                    Task { await askWithRAG() }
                } label: {
                    Label(isProcessing ? "思考中..." : "提问", systemImage: "paperplane")
                }
                .flatActionButton(.accent, height: 32)
                .disabled(isProcessing || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedNoteIDs.isEmpty)
            }

            Divider()
            HStack {
                Text("结果")
                    .font(.headline)
                Spacer()
                if !resultText.isEmpty {
                    Button("复制", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(resultText, forType: .string)
                    }
                    .help("复制结果")
                    Button("清空", systemImage: "xmark.circle") {
                        resultText = ""
                        citations = []
                    }
                    .help("清空结果")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(palette.error)
                            .textSelection(.enabled)
                    } else if resultText.isEmpty && !isProcessing {
                        Text(selectedNoteIDs.isEmpty ? "尚未选择笔记" : "暂无结果")
                            .foregroundStyle(palette.textSecondary)
                    }
                    if !resultText.isEmpty {
                        Text(resultText)
                            .font(.system(size: 14))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                    if !citations.isEmpty {
                        Text("引用片段")
                            .font(.headline)
                        ForEach(citations) { citation in
                            Button {
                                jumpTo(citation: citation)
                            } label: {
                                HStack {
                                    Text("[片段 \(citation.index)]")
                                        .foregroundStyle(palette.accent)
                                    Text(citation.preview)
                                        .lineLimit(1)
                                }
                                .font(.callout)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
    }

    private func quickAction(_ title: String, _ icon: String, _ action: QuickAction) -> some View {
        Button {
            performAction(action)
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
        }
        .flatActionButton(height: 32)
    }

    private var availableNotes: [ReadingNote] {
        (selectedBook?.activeNotes ?? appVM.allNotes).filter { !$0.isInTrash }
    }

    private var selectedNotes: [ReadingNote] {
        availableNotes.filter { selectedNoteIDs.contains($0.id) }
    }

    private func performAction(_ action: QuickAction) {
        guard !isProcessing else { return }

        isProcessing = true
        errorMessage = nil
        resultText = ""
        citations = []

        Task {
            defer { isProcessing = false }
            do {
                let notes = selectedNotes
                guard !notes.isEmpty else {
                    errorMessage = "没有可发送的笔记"
                    return
                }
                let service = try AIChatService.configured()
                let prompt = buildPrompt(for: action, notes: notes)
                var text = ""
                for try await delta in service.askStream(input: prompt) {
                    text += delta
                resultText = text
                }
                resultText = text
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func askWithRAG() async {
        guard !isProcessing else { return }
        let notesArray = selectedNotes
        guard !notesArray.isEmpty else {
            errorMessage = "请先选择笔记"
            return
        }

        isProcessing = true
        errorMessage = nil
        resultText = ""
        citations = []
        defer { isProcessing = false }

        do {
            let service = try AIChatService.configured()
            let top = try await LibrarySearch.matches(notesArray, query: question, limit: 8)
            guard !top.isEmpty else { errorMessage = "所选笔记里没有匹配内容，请调整问题或选取范围。"; return }
            let context = try top.enumerated().map { i, note in
                "[片段 \(i+1)] " + (try AINoteContext.build([note]))
            }.joined(separator: "\n\n")
            let citationMap = Dictionary(uniqueKeysWithValues: top.enumerated().map { ($0.offset + 1, $0.element) })
            var text = ""
            for try await delta in service.askWithContext(question: question, context: context) {
                text += delta
            }
            resultText = text
            citations = extractCitations(from: text, noteMap: citationMap)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func extractCitations(from text: String, noteMap: [Int: ReadingNote]) -> [Citation] {
        let pattern = #"\[片段\s*(\d+)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: nsRange)

        var seen: Set<Int> = []
        var result: [Citation] = []
        for match in matches {
            guard let numberRange = Range(match.range(at: 1), in: text) else { continue }
            guard let index = Int(text[numberRange]) else { continue }
            guard !seen.contains(index), let note = noteMap[index] else { continue }
            seen.insert(index)
            let preview = String(note.highlight.prefix(60))
            result.append(Citation(index: index, noteID: note.id, preview: preview, note: note))
        }
        return result
    }

    private func buildPrompt(for action: QuickAction, notes: [ReadingNote]) -> String {
        let notesText = notes.map { note in
            var text = note.highlight
            if let userNote = note.userNote, !userNote.isEmpty {
                text += "\n\n我的想法：\(userNote)"
            }
            return text
        }.joined(separator: "\n\n---\n\n")

        switch action {
        case .summarize:
            return "请总结以下笔记内容，提炼核心观点：\n\n\(notesText)"
        case .extractKeyPoints:
            return "请提取以下笔记中的关键要点，用清晰的列表呈现：\n\n\(notesText)"
        case .generateTags:
            return "请为以下笔记推荐 3-5 个合适的标签，用中文：\n\n\(notesText)"
        case .translate:
            return "请将以下内容翻译为中文（如果是中文则翻译为英文）：\n\n\(notesText)"
        case .rewrite:
            return "请润色和改写以下内容，让它更清晰流畅：\n\n\(notesText)"
        case .createFlashcards:
            return "请将以下内容制作成 Anki 闪卡格式（正面问题，背面答案）：\n\n\(notesText)"
        }
    }

    private func jumpTo(citation: Citation) {
        let note = citation.note
        appVM.selectedBook = note.book
        appVM.selectedNote = note
        appVM.selectedSidebarItem = .books
    }
}

// MARK: - 引用

struct Citation: Identifiable {
    let id = UUID()
    let index: Int
    let noteID: UUID
    let preview: String
    let note: ReadingNote
}

private struct NoteSelectionRow: View {
    @Environment(\.themePalette) private var palette
    let note: ReadingNote
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 3) {
                    Text(note.highlight)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                    Text(note.book?.title ?? "未知书籍")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isSelected ? palette.selectionBackground : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .buttonStyle(.plain)
    }
}
