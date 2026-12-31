import SwiftUI
import SwiftData

struct NoteListView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @State private var showAddNote = false
    @State var isMultiSelectMode: Bool = false
    @State var selectedIDs: Set<UUID> = []
    @State private var practice: [UUID]?
    @State private var anchor: UUID?

    var body: some View {
        let notes = appVM.filteredNotes
        if let practice {
            ReviewView(selection: practice, finish: { self.practice = nil })
        } else {
            noteList(notes)
        }
    }

    private func noteList(_ notes: [ReadingNote]) -> some View {
        VStack(spacing: 0) {
            toolbar(noteCount: notes.count)
            Divider().readingColumn()

            if notes.isEmpty {
                VStack(spacing: 12) {
                    ReadingEmpty(title: emptyTitle, icon: emptyIcon).frame(height: 130)
                    if !appVM.searchText.isEmpty || appVM.noteKindFilter != .all {
                        Button("清除筛选") { appVM.searchText = ""; appVM.noteKindFilter = .all }
                    } else {
                        Button("打开书架") { appVM.selectedSidebarItem = .books }
                    }
                }.flatActionButton().frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(notes) { note in
                        Button {
                            if isMultiSelectMode || NSEvent.modifierFlags.contains(.command) {
                                isMultiSelectMode = true
                                if NSEvent.modifierFlags.contains(.shift), let anchor,
                                   let from = notes.firstIndex(where: { $0.id == anchor }),
                                   let to = notes.firstIndex(where: { $0.id == note.id }) {
                                    selectedIDs.formUnion(notes[min(from, to)...max(from, to)].map(\.id))
                                } else {
                                    anchor = note.id
                                    if !selectedIDs.insert(note.id).inserted { selectedIDs.remove(note.id) }
                                }
                            } else { appVM.openNote(note, in: notes) }
                        } label: {
                            HStack {
                                if isMultiSelectMode {
                                    Image(systemName: selectedIDs.contains(note.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(palette.accent).accessibilityHidden(true)
                                }
                                NoteRow(note: note)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(selectedIDs.contains(note.id) ? .isSelected : [])
                            .readingColumn()
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .contextMenu {
                                AssistantActions(actions: [.ask, .explain, .counter, .links], notes: [note])
                                Divider()
                                Button(note.isFavorite ? "取消收藏" : "收藏") {
                                    appVM.toggleFavorite(note)
                                }
                                Button("标记为已复习") {
                                    appVM.markReviewed(note)
                                }.disabled(note.isReviewed && !SpacedRepetitionService.currentState(of: note).isDue)
                                Divider()
                                Button("删除", role: .destructive) {
                                    appVM.deleteNote(note, context: modelContext)
                                }
                            }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
            }
            if isMultiSelectMode {
                let selected = notes.filter { selectedIDs.contains($0.id) }
                Divider().readingColumn()
                BatchOperationToolbar(selectedNotes: selected, onClear: { selectedIDs.removeAll(); anchor = nil }, start: {
                    practice = selected.map(\.id)
                    selectedIDs.removeAll(); anchor = nil
                    isMultiSelectMode = false
                }).readingColumn()
            }
        }
        .onChange(of: appVM.selectedSidebarItem) { selectedIDs.removeAll(); anchor = nil; isMultiSelectMode = false; practice = nil }
        .sheet(isPresented: $showAddNote) {
            if let book = appVM.selectedBook ?? appVM.books.first {
                AddNoteSheet(book: book)
            }
        }
    }

    private var emptyTitle: String {
        if !appVM.searchText.isEmpty || appVM.noteKindFilter != .all { return "未找到匹配笔记" }
        switch appVM.selectedSidebarItem {
        case .favorites: return "暂无收藏"
        case .unreviewed: return "所有笔记都已复习"
        default: return "暂无笔记"
        }
    }

    private var emptyIcon: String {
        switch appVM.selectedSidebarItem {
        case .favorites: return "star"
        case .unreviewed: return "checkmark.circle"
        default: return "note.text"
        }
    }

    private func toolbar(noteCount: Int) -> some View {
        @Bindable var vm = appVM
        return VStack(spacing: 0) {
            ReadingHeader(appVM.selectedSidebarItem?.label ?? "书摘", detail: "\(noteCount) 条") {
                if appVM.selectedSidebarItem == .favorites {
                    Menu {
                        let scope = appVM.filteredNotes.filter { selectedIDs.isEmpty || selectedIDs.contains($0.id) }
                        AssistantActions(actions: [.organize, .repeatIdeas, .topics], notes: scope, title: "收藏")
                    } label: { Label("整理收藏", systemImage: "sparkles") }
                    .readingIcon("整理收藏").disabled(noteCount == 0)
                }
                Button("添加笔记", systemImage: "plus") { showAddNote = true }
                    .readingIcon("添加笔记").disabled(appVM.books.isEmpty)
                Button(isMultiSelectMode ? "退出多选" : "多选", systemImage: isMultiSelectMode ? "checkmark.circle.fill" : "checkmark.circle") {
                    isMultiSelectMode.toggle()
                    if !isMultiSelectMode { selectedIDs.removeAll(); anchor = nil }
                }.fixedSize()
            }
            HStack {
                ReadingTabs(options: NoteKindFilter.allCases, selection: $vm.noteKindFilter, label: \.label)
                Spacer()
                Menu {
                    Picker("排序", selection: $vm.noteSortMode) {
                        ForEach(NoteSortMode.allCases) { mode in Text(mode.label).tag(mode) }
                    }
                } label: { Label(appVM.noteSortMode.label, systemImage: "arrow.up.arrow.down") }
                .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
                .foregroundStyle(palette.textSecondary).help("排序")
            }
        }.readingColumn()
        .onChange(of: appVM.noteKindFilter) { selectedIDs.removeAll(); anchor = nil }
    }
}

struct NoteRow: View {
    let note: ReadingNote
    @Environment(\.themePalette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let book = note.book { BookCoverView(book: book, size: .small).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 8) {
                Text(note.highlight.isEmpty ? note.userNote ?? "" : note.highlight)
                    .font(.system(size: 17, design: .serif)).lineSpacing(5)
                    .foregroundStyle(palette.textPrimary).lineLimit(3)
                if let thought = note.userNote, !thought.isEmpty, !note.highlight.isEmpty, thought != note.highlight {
                    Text(thought).font(.body).lineLimit(2).foregroundStyle(palette.textSecondary)
                }
                Text([note.book?.title, note.chapter].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if note.isReviewed { Image(systemName: "checkmark.circle").foregroundStyle(palette.success).accessibilityLabel("已复习") }
            if note.isFavorite { Image(systemName: "star.fill").foregroundStyle(palette.accent).accessibilityLabel("已收藏") }
        }
        .padding(.vertical, 20)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }
}

struct AddNoteSheet: View {
    @State private var saveFailed = false
    let book: Book
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var palette

    @State private var highlight = ""
    @State private var userNote = ""
    @State private var chapter = ""
    @State private var location = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("添加笔记 — \(book.title)")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
            TextField("章节（可选）", text: $chapter)
                .textFieldStyle(.plain).padding(9).appFieldSurface()
            VStack(alignment: .leading, spacing: 4) {
                Text("划线内容")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                ThemedTextEditor(text: $highlight, minHeight: 80)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("我的想法（可选）")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                ThemedTextEditor(text: $userNote, minHeight: 60)
            }
            TextField("位置 / 页码（可选）", text: $location)
                .textFieldStyle(.plain).padding(9).appFieldSurface()
            HStack {
                Button("取消") { dismiss() }
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button("添加") {
                    let ch = chapter.trimmingCharacters(in: .whitespaces)
                    let loc = location.trimmingCharacters(in: .whitespaces)
                    let un = userNote.trimmingCharacters(in: .whitespaces)
                    guard appVM.addNote(
                        to: book,
                        highlight: highlight.trimmingCharacters(in: .whitespaces),
                        userNote: un.isEmpty ? nil : un,
                        chapter: ch.isEmpty ? nil : ch,
                        location: loc.isEmpty ? nil : loc,
                        context: modelContext
                    ) else {
                        saveFailed = true
                        return
                    }
                    dismiss()
                }
                .flatActionButton(.accent, height: 32)
                .disabled(highlight.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
        .background(palette.background)
        .alert("书摘未保存，输入已保留", isPresented: $saveFailed) { Button("返回重试") {} }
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
}
