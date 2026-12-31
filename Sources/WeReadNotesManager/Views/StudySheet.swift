import SwiftUI
import SwiftData

struct ResumeProject: View {
    @Environment(AppViewModel.self) private var vm
    @Query(filter: #Predicate<ReadingProject> { !$0.archived }, sort: \ReadingProject.modified, order: .reverse)
    private var projects: [ReadingProject]

    var body: some View {
        if let project = projects.first {
            HStack {
                Label("继续思考", systemImage: "bookmark").foregroundStyle(.tint)
                Text(project.title).font(.headline).lineLimit(1)
                Spacer()
                Button("打开问题") { vm.openStudy(.project(project.id)) }.flatActionButton(height: 30)
            }
        }
    }
}

struct StudySheet: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.modelContext) private var context
    @Query(sort: \ReadingProject.modified, order: .reverse) private var projects: [ReadingProject]
    @State var route: StudyRoute
    @State private var title = ""
    @State private var undo: [UUID]?
    @State private var deleting: ReadingProject?
    @State private var error = ""
    @State private var archived = false
    @State private var selected: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            switch route {
            case .library: library
            case .selection: selection
            case .ask(let ids): ScopedAsk(ids: ids, seed: vm.searchText)
            case .project(let id):
                if let p = projects.first(where: { $0.id == id }), let content = try? p.decode() {
                    ProjectReader(project: p, initial: content) { route = .library }.id(id)
                } else {
                    Text("此问题已删除或无法读取。")
                    Button("返回列表") { route = .library }
                }
            }
        }
        .readingColumn().frame(maxHeight: .infinity, alignment: .topLeading)
        .scrollContentBackground(.hidden)
        .onAppear { title = vm.searchText }
    }

    private func header(_ name: String) -> some View {
        HStack {
            Button("返回搜索", systemImage: "chevron.left") {
                vm.study = nil
                vm.selectedSidebarItem = .allNotes
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            Text(name).font(WorkspaceLayout.page)
            Spacer()
        }.padding(.top, 22)
    }

    @ViewBuilder private var library: some View {
        header("已存问题")
        Toggle("显示归档", isOn: $archived)
        let filtered = projects.filter { $0.archived == archived }
        List(filtered, selection: $selected) { p in
            HStack {
                Button(p.title) { route = .project(p.id) }.buttonStyle(.plain).lineLimit(2)
                if !archived, let value = try? p.decode(), let since = value.since {
                    CandidateBadge(content: value, since: since)
                }
                Spacer()
                Text(p.modified.formatted()).font(.caption).foregroundStyle(.secondary)
                Button(archived ? "恢复" : "归档") {
                    p.archived.toggle()
                    do { try context.save() } catch { p.archived.toggle(); self.error = error.localizedDescription }
                }
                Button("删除", role: .destructive) { deleting = p }
            }.padding(.vertical, 6).tag(p.id).buttonStyle(.borderless)
        }.overlay {
            if filtered.isEmpty { ContentUnavailableView(archived ? "没有归档问题" : "还没有保存问题", systemImage: "bookmark") }
        }
        .onKeyPress(.return) {
            guard let selected, filtered.contains(where: { $0.id == selected }) else { return .ignored }
            route = .project(selected)
            return .handled
        }
        .alert("删除问题及判断历史？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { item in
            Button("删除", role: .destructive) {
                let isolated = ModelContext(context.container)
                if let copy = isolated.model(for: item.persistentModelID) as? ReadingProject {
                    isolated.delete(copy)
                    do { try isolated.save() } catch { self.error = error.localizedDescription }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("原书摘、已写入的草稿和导出文件不会被删除。") }
    }

    @ViewBuilder private var selection: some View {
        header("已选 \(vm.picks.count) 条")
        if let target = projects.first(where: { $0.id == vm.addingTo && !$0.archived }) {
            Text("补充到：" + target.title).font(.headline).lineLimit(2)
        } else {
            ReadingField(title: "用一句话记下想弄清的问题", text: $title, search: false)
        }
        let map = vm.activeNoteMap
        List(vm.picks, id: \.self) { id in
            HStack {
                if let n = map[id], let row = BookPassage(n) {
                    VStack(alignment: .leading) {
                        Text(row.label).font(.headline)
                        Text(row.text).lineLimit(2)
                    }
                } else { Text("来源不可用，请移除后再保存") }
                Spacer()
                if let i = vm.picks.firstIndex(of: id) {
                    SourceButtons(index: i, count: vm.picks.count, move: { vm.picks.swapAt(i, $0) }) {
                        undo = vm.picks
                        vm.picks.removeAll { $0 == id }
                    }
                }
            }.padding(.vertical, 4)
        }
        HStack {
            Button("清空") { undo = vm.picks; vm.picks = [] }.disabled(vm.picks.isEmpty)
            Button("撤销移除") { if let undo { vm.picks = undo; self.undo = nil } }
                .disabled(undo == nil).keyboardShortcut("z")
            Spacer()
            let active = projects.filter { !$0.archived }
            if let target = active.first(where: { $0.id == vm.addingTo }) {
                Button("加入原问题") { save(target) }.keyboardShortcut(.defaultAction).flatActionButton(.accent, height: 30).disabled(vm.picks.isEmpty)
            } else if !active.isEmpty {
                Menu("补充到已有问题") {
                    ForEach(active) { p in Button(p.title) { save(p) } }
                }.fixedSize().disabled(vm.picks.isEmpty)
            }
            if !active.contains(where: { $0.id == vm.addingTo }) {
                Button("保存并阅读") { save(nil) }.keyboardShortcut(.defaultAction).flatActionButton(.accent, height: 30)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.picks.isEmpty)
            }
        }.padding(.bottom, 16)
    }

    private func save(_ existing: ReadingProject?) {
        let notes = vm.picks.compactMap { vm.activeNoteMap[$0] }.filter { !$0.isInTrash && !$0.isDemo }
        guard notes.count == vm.picks.count, !notes.isEmpty else { error = "请先移除不可用的书摘"; return }
        do {
            var content = try existing?.decode() ?? ProjectContent()
            try content.append(notes)
            let project: ReadingProject
            if let existing {
                try existing.write(content, title: existing.title, expected: existing.modified, in: context)
                project = existing
            } else {
                project = try ReadingProject(title: title, content: content)
                context.insert(project)
                do { try context.save() } catch { context.delete(project); throw error }
            }
            error = ""
            vm.picks = []
            vm.openStudy(.project(project.id))
            vm.notice = WorkspaceNotice(existing == nil ? "问题已保存" : "已补充书摘")
        } catch { self.error = error.localizedDescription }
    }
}

struct SourceButtons: View {
    let index: Int
    let count: Int
    let move: (Int) -> Void
    let remove: () -> Void
    var body: some View {
        HStack {
            Button("上移", systemImage: "arrow.up") { move(index - 1) }.disabled(index == 0).help("上移")
            Button("下移", systemImage: "arrow.down") { move(index + 1) }.disabled(index + 1 >= count).help("下移")
            Button("移除", systemImage: "minus.circle", action: remove).help("移除")
        }.labelStyle(.iconOnly).buttonStyle(.borderless)
    }
}


private struct CandidateBadge: View {
    let content: ProjectContent
    let since: Date
    @Environment(AppViewModel.self) private var vm
    @Query(sort: \ImportRecord.importedAt, order: .reverse) private var records: [ImportRecord]
    @State private var count = 0

    var body: some View {
        Text(count == 0 ? "" : "\(count) 条候选").foregroundStyle(.tint)
            .task(id: "\(since)-\(vm.booksVersion)-\(records.first?.id.uuidString ?? "")") {
                let batches = records.prefix { $0.importedAt >= since }.compactMap(\.changes)
                let ids = await Task.detached { BatchEntry.newIDs(batches) }.value
                guard !Task.isCancelled else { return }
                count = content.candidates(ids, in: vm.activeNoteMap).filter { !vm.plan.state.hidden.contains($0.id) }.count
            }
    }
}
