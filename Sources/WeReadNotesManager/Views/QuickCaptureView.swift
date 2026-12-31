import SwiftUI
import SwiftData

/// 菜单栏 Quick Capture 弹窗。
/// 用户在菜单栏图标点击或按 ⌥Space 唤起，快速记一条笔记到指定书。
struct QuickCaptureView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.updatedAt, order: .reverse) private var books: [Book]
    @State private var highlight: String = ""
    @State private var userNote: String = ""
    @State private var chapter: String = ""
    @State private var selectedBookID: UUID?
    @State private var newBookTitle: String = ""
    @State private var showNewBookField: Bool = false
    @State private var saving = false
    @State private var bookQuery = ""
    @State private var savedFeedback: String?
    @Environment(\.dismiss) private var dismiss

    // 订阅 Shortcuts 通知，把传入的内容预填
    private let shortcutObserver = NotificationCenter.default.publisher(for: .quickCaptureRequested)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("快速记录")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    saveAndDismiss()
                } label: {
                    Text("保存 (⌘↩)")
                        .font(.system(size: 12))
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(!canSave || saving)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                // 书籍选择
                HStack(spacing: 8) {
                    if showNewBookField {
                        TextField("新书名", text: $newBookTitle)
                            .textFieldStyle(.roundedBorder)
                        Button("选择已有") {
                            showNewBookField = false
                            newBookTitle = ""
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                    } else {
                        TextField("搜索书名或作者", text: $bookQuery).frame(width: 135)
                        Picker("书", selection: $selectedBookID) {
                            Text("选择书籍...").tag(UUID?.none)
                            ForEach(books.filter { !$0.isDemoOnly && (bookQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(bookQuery) || ($0.author ?? "").localizedCaseInsensitiveContains(bookQuery)) }) { book in
                                Text(book.title).tag(Optional(book.id))
                            }

                        }
                        .labelsHidden().frame(maxWidth: 150).onChange(of: bookQuery) { selectedBookID = nil }
                        Button("新建书") { showNewBookField = true; selectedBookID = nil }
                    }
                }

                if !showNewBookField {
                    HStack(spacing: 6) {
                        TextField("章节（可选）", text: $chapter)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("划线 / 内容")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $highlight)
                        .font(.system(size: 13))
                        .frame(minHeight: 60)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .appFieldSurface(cornerRadius: 6)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("我的想法（可选）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $userNote)
                        .font(.system(size: 12))
                        .frame(minHeight: 40)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .appFieldSurface(cornerRadius: 6)
                }

                if let savedFeedback {
                    Text(savedFeedback)
                        .font(.system(size: 11))
                        .foregroundStyle(saving ? Color.green : Color.red)
                }
            }
            .padding(14)
        }
        .frame(width: 440, height: 360)
        .disabled(saving)
        .onReceive(shortcutObserver) { notification in
            // Shortcuts / Siri 触发：预填内容
            if let content = notification.userInfo?["content"] as? String, !content.isEmpty {
                highlight = content
            }
        }
    }

    private var canSave: Bool {
        let textOK = !highlight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let bookOK = showNewBookField ? !newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : selectedBookID != nil
        return textOK && bookOK
    }

    private func saveAndDismiss() {
        guard canSave, !saving else { return }
        let book = books.first { $0.id == selectedBookID }
        guard showNewBookField || book != nil else { savedFeedback = "请重新选择书籍"; return }
        saving = true
        do {
            let target = try NotebookEdits.capture(book: showNewBookField ? nil : book,
                newTitle: newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                highlight: highlight.trimmingCharacters(in: .whitespacesAndNewlines),
                thought: userNote.trimmingCharacters(in: .whitespacesAndNewlines),
                chapter: chapter.trimmingCharacters(in: .whitespacesAndNewlines),
                context: modelContext) { try modelContext.save() }
            savedFeedback = "已保存到《\(target.title)》"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                highlight = ""; userNote = ""; chapter = ""; saving = false; savedFeedback = nil
                dismiss()
            }
        } catch {
            saving = false
            savedFeedback = "保存失败，请重试：" + error.localizedDescription
        }
    }
}
