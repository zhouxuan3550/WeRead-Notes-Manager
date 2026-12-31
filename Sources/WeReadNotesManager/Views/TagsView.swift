import SwiftUI
import SwiftData

/// 标签管理视图：列出所有标签，可新建 / 重命名 / 删除。
struct TagsView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @State private var newTagName: String = ""
    @State private var renameTarget: Tag?
    @State private var renameDraft: String = ""
    @State private var showAutoTag = false
    @State private var selected: String?
    @State private var deleting: Tag?
    @Environment(\.themePalette) private var p

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            HStack(spacing: 0) {
                tagList
                    .frame(width: 210)
                Divider()
                tagDetail
                    .frame(maxWidth: .infinity)
            }
        }.readingColumn()
        .foregroundStyle(p.textPrimary)
        .onChange(of: allTags.map(\.id), initial: true) {
            if !allTags.contains(where: { $0.id == selected }) { selected = allTags.first?.id }
        }
        .confirmationDialog("删除标签「" + (deleting?.name ?? "") + "」？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { tag in
            Button("删除标签", role: .destructive) { appVM.deleteTag(tag, context: modelContext) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("书摘会保留，标签关联将移除。") }
        .sheet(isPresented: $showAutoTag) {
            AutoTagView()
                .frame(width: 600, height: 520)
        }
    }

    private var header: some View {
        ReadingHeader("标签", detail: "\(allTags.count) 个") {
            ReadingField(title: "新标签名", text: $newTagName, search: false).frame(width: 160)
                    .onSubmit(createTag)
                Button("新建") { createTag() }
                    .flatActionButton(.accent, height: 32)
                    .disabled(Tag.normalize(name: newTagName).isEmpty)

                Button {
                    showAutoTag = true
                } label: {
                    Label("AI 推荐", systemImage: "sparkles")
                }
                .flatActionButton(.secondary, height: 32)
            }
    }

    private var tagList: some View {
        List(selection: $selected) {
            ForEach(allTags) { tag in
                HStack(spacing: 10) {
                    Circle().fill(colorFor(tag)).frame(width: 9, height: 9)
                    Text(tag.name).lineLimit(1)
                    Spacer()
                    Text("\(tag.activeNotes.count)").monospacedDigit().foregroundStyle(p.textSecondary)
                }
                .padding(.vertical, 9).readingSelection(selected == tag.id).tag(tag.id)
                .contextMenu { tagActions(tag) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .sheet(item: $renameTarget) { tag in
            renameSheet(for: tag)
        }
    }

    @ViewBuilder private func tagActions(_ tag: Tag) -> some View {
        Button("重命名", systemImage: "pencil") { renameDraft = tag.name; renameTarget = tag }
        Button("删除标签", systemImage: "trash", role: .destructive) { deleting = tag }
    }

    @ViewBuilder private var tagDetail: some View {
        if let tag = allTags.first(where: { $0.id == selected }) ?? allTags.first {
            ScrollView {
                TagDetailSection(tag: tag, color: colorFor(tag))
                    .overlay(alignment: .topTrailing) {
                        Menu { tagActions(tag) } label: { Label("标签操作", systemImage: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).readingIcon("标签操作")
                    }
                    .padding(20)
            }.id(tag.id)
        } else { ReadingEmpty(title: "还没有标签", icon: "tag") }
    }

    private func createTag() {
        let normalized = Tag.normalize(name: newTagName)
        guard !normalized.isEmpty else { return }
        if let tag = appVM.findOrCreateTag(name: normalized, context: modelContext) {
            guard SafePersistence.save(modelContext, label: "createTag") else {
                modelContext.rollback()
                appVM.notice = WorkspaceNotice("标签未保存，请重试")
                return
            }
            selected = tag.id
            newTagName = ""
        }
    }

    private func renameSheet(for tag: Tag) -> some View {
        VStack(spacing: 16) {
            Text("重命名标签")
                .font(.system(size: 16, weight: .semibold))
            TextField("新名称", text: $renameDraft)
                .textFieldStyle(.plain).padding(10).appFieldSurface()
            HStack {
                Button("取消") { renameTarget = nil }
                Spacer()
                Button("保存") {
                    appVM.renameTag(tag, to: renameDraft, context: modelContext)
                    selected = Tag.normalize(name: renameDraft)
                    renameTarget = nil
                }
                .flatActionButton(.accent, height: 32)
                .disabled(Tag.normalize(name: renameDraft).isEmpty || allTags.contains { $0.id == Tag.normalize(name: renameDraft) })
            }
            if allTags.contains(where: { $0.id != tag.id && $0.id == Tag.normalize(name: renameDraft) }) {
                Text("已有同名标签，请换个名称。").foregroundStyle(p.error)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

/// 工具：取 Tag 的 SwiftUI Color，避免在 @Model 实例上访问计算属性触发 binding 推断。
func colorFor(_ tag: Tag) -> Color {
    guard let hex = tag.colorHex else { return .accentColor }
    return Color(hex: hex) ?? .accentColor
}

private extension Tag {
    var activeNotes: [ReadingNote] { notes.filter { !$0.isInTrash } }
}

private struct TagDetailSection: View {
    let tag: Tag
    let color: Color
    @Environment(AppViewModel.self) private var appVM

    var body: some View {
        let notes = tag.activeNotes
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 12, height: 12)
                Text(tag.name).lineLimit(1)
                    .font(.system(size: 16, weight: .semibold))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("\(notes.count) 条笔记")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }.padding(.trailing, 44)
            Divider()

            if notes.isEmpty { ReadingEmpty(title: "这个标签下暂无书摘", icon: "text.book.closed") }
            ForEach(notes) { note in
                NoteSummaryRow(note: note)
            }
            }
    }
}

private struct NoteSummaryRow: View {
    let note: ReadingNote
    @Environment(AppViewModel.self) private var appVM

    var body: some View {
        Button {
            appVM.selectedNote = note
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                if let bookTitle = note.book?.title {
                    Text(bookTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Text(note.highlight)
                    .font(.system(size: 12))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

/// 标签 chip 编辑器（用于在 NoteDetailView 嵌入）。
struct TagChipEditor: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    let note: ReadingNote
    @State private var newTagName: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("标签")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if !note.tags.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(note.tags) { tag in
                        let color = colorFor(tag)
                        Button {
                            appVM.removeTag(tag, from: note, context: modelContext)
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(color)
                                    .frame(width: 6, height: 6)
                                Text(tag.name)
                                    .font(.system(size: 11))
                                Image(systemName: "xmark")
                                    .font(.system(size: 8))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(color.opacity(0.18)))
                            .overlay(Capsule().stroke(color.opacity(0.4), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("添加标签...", text: $newTagName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 180)
                    .onSubmit { addTag() }
                Button("添加") { addTag() }
                    .flatActionButton(height: 28)
                    .disabled(Tag.normalize(name: newTagName).isEmpty)
                Spacer()
            }
        }
    }

    private func addTag() {
        let normalized = Tag.normalize(name: newTagName)
        guard !normalized.isEmpty,
              let tag = appVM.findOrCreateTag(name: normalized, context: modelContext) else {
            return
        }
        appVM.addTag(tag, to: note, context: modelContext)
        newTagName = ""
    }
}

/// 简单 Flow 布局（chip 用）。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let result = arrange(subviews: subviews, in: maxWidth)
        return CGSize(width: maxWidth == .infinity ? result.width : maxWidth, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews: subviews, in: bounds.width)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(subviews: Subviews, in maxWidth: CGFloat) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxRowWidth = max(maxRowWidth, x)
        }
        return (frames, maxRowWidth, y + rowHeight)
    }
}
