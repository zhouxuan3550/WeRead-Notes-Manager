import SwiftUI
import SwiftData

/// 回收站：显示最近 30 天内被软删除的笔记，可恢复或永久删除。
struct TrashView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<ReadingNote> { $0.isDeleted || $0.deletedAt != nil },
           sort: \ReadingNote.deletedAt, order: .reverse)
    private var trashedNotes: [ReadingNote]
    @State private var showEmptyAllConfirm = false

    @State private var pendingDeletion: ReadingNote?
    @Environment(\.themePalette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ReadingHeader("回收站", detail: trashedNotes.isEmpty ? "" : "\(trashedNotes.count) 条") {
                if !trashedNotes.isEmpty {
                    Button("清空回收站", role: .destructive) { showEmptyAllConfirm = true }
                }
            }.readingColumn()

            HStack(spacing: 8) {
                Image(systemName: "clock").accessibilityHidden(true)
                Text(trashedNotes.isEmpty ? "暂无已删除的笔记。删除后可在这里恢复，保留 30 天。" : "笔记删除后保留 30 天，到期自动清理。")
            }
            .foregroundStyle(palette.textSecondary).font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10).readingColumn()

            if !trashedNotes.isEmpty {
                Divider().readingColumn()
                List(trashedNotes) { note in
                    row(note)
                        .readingColumn()
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("永久删除", systemImage: "trash", role: .destructive) { pendingDeletion = note }
                            Button("恢复", systemImage: "arrow.uturn.backward") {
                                appVM.restoreNote(note, context: modelContext)
                            }.tint(palette.accent)
                        }
                }.listStyle(.plain).scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("确认清空回收站？", isPresented: $showEmptyAllConfirm, titleVisibility: .visible) {
            Button("永久删除 \(trashedNotes.count) 条", role: .destructive) {
                for note in trashedNotes { appVM.purgeNote(note, context: modelContext) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("此操作不可撤销。") }
        .confirmationDialog("永久删除这条笔记？", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible, presenting: pendingDeletion) { note in
            Button("永久删除", role: .destructive) { appVM.purgeNote(note, context: modelContext) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("此操作不可撤销。") }
    }

    private func row(_ note: ReadingNote) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Text(note.highlight.isEmpty ? (note.userNote ?? "") : note.highlight)
                    .font(.system(size: 16, design: .serif)).lineLimit(2).lineSpacing(4)
                    .foregroundStyle(palette.textPrimary)
                if let thought = note.userNote, !thought.isEmpty, !note.highlight.isEmpty, thought != note.highlight {
                    Text(thought).lineLimit(1).foregroundStyle(palette.textSecondary)
                }
                Text([note.book?.title, note.deletedAt.map { $0.shortString + " 删除" }]
                    .compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.caption).lineLimit(1).foregroundStyle(palette.textSecondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button("恢复", systemImage: "arrow.uturn.backward") {
                appVM.restoreNote(note, context: modelContext)
            }.buttonStyle(.link).fixedSize()
            Button("永久删除", systemImage: "trash", role: .destructive) { pendingDeletion = note }
                .buttonStyle(.plain).readingIcon("永久删除").foregroundStyle(palette.textSecondary)
        }.padding(.vertical, 18).overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }
}
