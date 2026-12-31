import SwiftUI
import SwiftData

struct ProjectReader: View {
    let project: ReadingProject
    let back: () -> Void
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var palette
    @Environment(\.modelContext) private var context
    @State private var content: ProjectContent
    @State private var title: String
    @State private var version: Date
    @State private var error = ""
    @State private var undo: ([ProjectSource], UUID?)?
    @State private var top: UUID?
    @State private var writing = false
    @State private var compare = false
    @State private var keyword = ""
    @State private var panel = 0
    @State private var incoming = [UUID]()
    @Query(sort: \ImportRecord.importedAt, order: .reverse) private var records: [ImportRecord]

    init(project: ReadingProject, initial: ProjectContent, back: @escaping () -> Void) {
        self.project = project
        self.back = back
        _content = State(initialValue: initial)
        _version = State(initialValue: project.modified)
        _top = State(initialValue: initial.position)
        _title = State(initialValue: project.title)
        _keyword = State(initialValue: initial.keyword)
    }

    private var ids: [UUID] { content.sources.map(\.id) }
    private var candidates: [ReadingNote] {
        content.candidates(incoming, in: vm.activeNoteMap).filter { !vm.plan.state.hidden.contains($0.id) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if writing {
                DraftInsertion(title: title, ids: ids, judgment: content.judgment, close: { writing = false })
            } else if compare {
                JudgmentComparison(content: $content) { compare = false }
            } else {
                article
            }
        }
        .frame(maxWidth: 920, maxHeight: .infinity).frame(maxWidth: .infinity)
        .onChange(of: content) { _ = save() }
        .onChange(of: title) { if !title.isEmpty { _ = save() } }
        .onChange(of: top) { if let top, ids.contains(top) { content.position = top } }
        .task(id: "\(content.since?.timeIntervalSince1970 ?? 0)-\(records.first?.id.uuidString ?? "")") {
            incoming = []
            guard let since = content.since else { return }
            let batches = records.prefix { $0.importedAt >= since }.compactMap(\.changes)
            let found = await Task.detached { BatchEntry.newIDs(batches) }.value
            if !Task.isCancelled { incoming = found }
        }
    }

    @ViewBuilder private var article: some View {
        HStack {
            Button("已存问题", systemImage: "chevron.left") { if save() { vm.scoped = nil; back() } }
                .buttonStyle(.plain).foregroundStyle(palette.accent).help("返回已存问题")
            Spacer()
            Text("\(Set(ids.compactMap { vm.activeNoteMap[$0]?.book?.id }).count) 本书 · \(ids.count) 条书摘 · \(content.history.count) 次记录")
                .font(WorkspaceLayout.caption).foregroundStyle(palette.textSecondary)
        }.padding(.top, 22)
        TextField("问题", text: $title, axis: .vertical).font(WorkspaceLayout.page)
            .lineLimit(1...2).textFieldStyle(.plain)
        if !error.isEmpty {
            HStack {
                Text(error).foregroundStyle(.red)
                Button("重试") { _ = save() }
                Button("另存副本") { fork() }
                Button("放弃更改") { back() }
            }
        }
        ReadingTabs(options: [0, 1, 2], selection: $panel) { index in
            ["继续阅读", "过往看法 \(content.history.count)", "相关书摘 \(candidates.count)"][index]
        }
        Divider()
        if panel == 0 { reading }
        else if panel == 1 { history }
        else { subscriptions }
        Divider()
        HStack {
            Button("添加书摘", systemImage: "plus") {
                guard save() else { return }
                vm.beginAdding(to: project.id)
            }.flatActionButton(height: 30)
            Button("重读三条") { vm.scoped = nil; compare = true }.disabled(ids.isEmpty)
            Button("找反例") {
                vm.ask(ids, seed: "请只从所选书摘寻找反例，列出来源编号与理由。没有证据就回答暂无证据，不得编造。我的判断：", judgment: content.judgment)
            }.disabled(ids.isEmpty).help("在预览中选择是否附上个人判断")
            Spacer()
            Button("只问这些书摘") { vm.ask(ids, seed: title, judgment: content.judgment) }.disabled(ids.isEmpty)
            Button("写成札记") { if save() { vm.scoped = nil; writing = true } }.flatActionButton(.accent, height: 30)
        }
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("我现在的看法").font(WorkspaceLayout.section)
            TextField("写下现在的看法，读完再回头看…", text: $content.judgment, axis: .vertical)
                .lineLimit(2...4).font(WorkspaceLayout.body).textFieldStyle(.plain)
                .padding(12).background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                let i = content.index
                Text(ids.isEmpty ? "暂无材料" : "书摘 \(i + 1) / \(ids.count)").monospacedDigit()
                Button("上一条", systemImage: "chevron.up") { top = ids[i - 1] }.disabled(i == 0)
                Button("下一条", systemImage: "chevron.down") { top = ids[i + 1] }.disabled(i + 1 >= ids.count)
                Spacer()
                if undo != nil { undoButton.labelStyle(.titleOnly) }
            }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.vertical, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(content.sources) { source in
                        passage(source).id(source.id)
                    }
                }.scrollTargetLayout().padding(.trailing, 12)
            }.scrollPosition(id: $top, anchor: .top)
        }
    }

    private func passage(_ source: ProjectSource) -> some View {
        let id = source.id
        let i = ids.firstIndex(of: id) ?? 0
        let row = vm.activeNoteMap[id].flatMap(BookPassage.init)
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text(String(format: "%02d", i + 1)).monospacedDigit().foregroundStyle(palette.accent)
                if let row { Text("《\(row.label)》 \(row.author)").font(.headline).lineLimit(2) }
                Spacer()
                SourceButtons(index: i, count: ids.count, move: { content.sources.swapAt(i, $0) }) {
                    undo = (content.sources, content.position)
                    content.sources.removeAll { $0.id == id }
                    if content.position == id {
                        content.position = ids.isEmpty ? nil : ids[min(i, ids.count - 1)]
                        top = content.position
                    }
                }
            }
            if let row, let note = vm.activeNoteMap[id] {
                if (try? HashService.contentDigest(note)) != source.digest {
                    Button("有更新 · 标为已读") {
                        if let digest = try? HashService.contentDigest(note), let idx = ids.firstIndex(of: id) {
                            content.sources[idx].digest = digest
                        }
                    }
                }
                Text(row.text).font(WorkspaceLayout.reading).lineSpacing(6).textSelection(.enabled)
                if !row.thought.isEmpty { Text("我的想法：\(row.thought)").foregroundStyle(palette.textSecondary) }
            } else { Text(unavailable(id)) }
            SourceReason(source: Binding(get: {
                content.sources.first { $0.id == id } ?? source
            }, set: { value in
                if let idx = ids.firstIndex(of: id) { content.sources[idx] = value }
            }), judgment: content.judgment)
        }.padding(.vertical, 4)
    }

    private var undoButton: some View {
        Button("撤销移除") {
            if let undo { (content.sources, content.position) = undo; top = content.position; self.undo = nil }
        }.disabled(undo == nil).keyboardShortcut("z")
    }

    private func unavailable(_ id: UUID) -> String {
        if vm.books.contains(where: { $0.notes.contains { $0.id == id && $0.isInTrash } }) { return "书摘在回收站，恢复后可继续阅读。" }
        return "原书摘已删除或不可用。"
    }

    private var history: some View {
        List(content.history.reversed()) { h in
            VStack(alignment: .leading) {
                Text(h.date.formatted() + " · " + h.verdict).font(.headline)
                Text("之前：" + h.previous)
                Text("之后：" + h.current)
                Button("恢复之前的判断") { content.decide(h.previous, "恢复历史判断") }
            }
        }.overlay { if content.history.isEmpty { Text("重读并保存后，可在这里回看判断。") } }
    }

    @ViewBuilder private var subscriptions: some View {
        HStack {
            TextField("新书摘包含的关键词", text: $keyword)
            Button("从现在开始订阅") {
                content.keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                content.since = Date()
            }.disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || keyword == content.keyword)
            if content.since != nil {
                Button("取消订阅") { content.since = nil; content.keyword = ""; keyword = "" }
            }
        }
        if let since = content.since { Text("「\(content.keyword)」· 仅匹配 \(since.formatted()) 以后导入的新笔记") }
        List(candidates) { note in
            HStack {
                Text(note.book?.title ?? "").font(.headline)
                Text(note.highlight).lineLimit(3)
                Spacer()
                Button("收下") {
                    do { try content.append([note]); undo = nil; content.position = note.id; top = note.id; panel = 0 }
                    catch { self.error = error.localizedDescription }
                }
                Button("略过") { content.ignored.insert(note.id) }
            }
        }.buttonStyle(.borderless).overlay { if candidates.isEmpty { Text("暂无新的相关书摘") } }
    }

    private func save() -> Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "请填写问题"; return false }
        do {
            try project.write(content, title: title, expected: version, in: context)
            version = project.modified
            error = ""
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    private func fork() {
        do {
            let copy = try ReadingProject(title: title + " · 副本", content: content)
            context.insert(copy)
            do { try context.save(); back() } catch { context.delete(copy); throw error }
        } catch { self.error = error.localizedDescription }
    }
}

private struct SourceReason: View {
    @Binding var source: ProjectSource
    let judgment: String
    var body: some View {
        DisclosureGroup(source.reason.isEmpty ? "理由与关联" : source.reason) {
        TextField("留下它的理由", text: $source.reason, axis: .vertical).textFieldStyle(.plain).padding(8).appFieldSurface()
        HStack {
            Picker("与判断的关系", selection: Binding(get: { source.relation }, set: {
                source.relation = $0
                source.against = judgment
            })) {
                ForEach(["未标记", "反例", "只是话题相近", "暂无证据"], id: \.self) { r in
                    Text(r).tag(r == "未标记" ? "" : r)
                }
            }.fixedSize()
            if !source.relation.isEmpty {
                TextField("为什么这样判断", text: $source.explanation).textFieldStyle(.plain).padding(8).appFieldSurface()
            }
        }
        if !source.relation.isEmpty {
            HStack {
                Text("对照判断：" + source.against).font(.caption)
                if judgment != source.against { Button("改为对照现在的判断") { source.against = judgment } }
            }
        }
        }
    }
}

private struct JudgmentComparison: View {
    @Binding var content: ProjectContent
    @Environment(AppViewModel.self) private var vm
    let dismiss: () -> Void
    @State private var answer = ""
    @State private var verdict = "不表态"
    @State private var reveal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("从当前位置重读").font(.title2.bold())
            let start = content.index
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array((content.sources.dropFirst(start) + content.sources.prefix(start)).prefix(3))) { s in
                        if let note = vm.activeNoteMap[s.id], let row = BookPassage(note) {
                            Text(row.label).font(.headline)
                            Text(row.text).textSelection(.enabled)
                        } else { Text("来源不可用") }
                    }
                    if reveal { Divider(); Text("上次的判断：" + content.judgment) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField("这一次，我认为…", text: $answer, axis: .vertical).lineLimit(2...4)
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                if reveal {
                    Picker("对照", selection: $verdict) {
                        ForEach(["仍同意", "改主意了", "还不确定", "不表态"], id: \.self) { Text($0) }
                    }.fixedSize()
                    Button("保存对照") { content.decide(answer, verdict); dismiss() }
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("揭开上次的判断") { reveal = true }.disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
