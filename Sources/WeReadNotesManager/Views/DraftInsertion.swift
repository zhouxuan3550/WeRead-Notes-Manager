import SwiftData
import SwiftUI

struct DraftInsertion: View {
    let title: String
    let ids: [UUID]
    var judgment = ""
    var answer: String?
    var versions: [UUID: Data]?
    var current: WritingDocument?
    var apply: ((WritingDocument) -> Void)?
    var close: () -> Void = {}
    @Environment(AppViewModel.self) private var vm
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<AIGeneratedResult> { $0.taskID == "writing.32" }, sort: \AIGeneratedResult.createdAt, order: .reverse)
    private var drafts: [AIGeneratedResult]
    @State private var destination: UUID?
    @State private var include = false
    @State private var error = ""
    @State private var omitted = Set<UUID>()

    var body: some View {
        let options = drafts.compactMap { try? JSONDecoder().decode(WritingDocument.self, from: Data($0.rawJSON.utf8)) }
        let target = current ?? options.first { $0.id == destination }
        let rows = ids.filter { !omitted.contains($0) }.compactMap { id -> BookPassage? in
            guard let note = vm.activeNoteMap[id] else { return nil }
            if let versions {
                guard let expected = versions[id], (try? HashService.contentDigest(note)) == expected else { return nil }
            }
            return BookPassage(note)
        }
        let map = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first,_ in first })
        let block = answer.map { "AI 归纳（待核对）\n" + DraftCredits.resolve($0, order: ids, map: map) }
            ?? (rows.map(\.quotation) + (include ? ["我的判断：" + judgment] : [])).joined(separator: "\n\n")
        let conflicts = target?.sources.filter { old in map[old.id].map { $0 != old } ?? false } ?? []
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("带出处插入").font(.title2.bold())
                Spacer()
                Button("关闭") { close() }.keyboardShortcut(.cancelAction)
            }
            if current == nil {
                Picker("写入", selection: $destination) {
                    Text("新稿 · " + title).tag(UUID?.none)
                    ForEach(options) { d in Text(d.topic + " · " + d.modified.formatted()).tag(Optional(d.id)) }
                }
            }
            if !judgment.isEmpty { Toggle("附上我的判断", isOn: $include) }
            HStack {
                Text("可用 \(rows.count) / \(ids.count) 条 · 新增来源 \(Set(map.keys).subtracting(target?.sources.map(\.id) ?? []).count)")
                if answer == nil {
                    Menu("选择原文") {
                        ForEach(ids, id: \.self) { id in
                            Toggle(String(map[id]?.text.prefix(30) ?? vm.activeNoteMap[id].flatMap(BookPassage.init)?.text.prefix(30) ?? "不可用"), isOn: Binding(
                                get: { !omitted.contains(id) }, set: { if $0 { omitted.remove(id) } else { omitted.insert(id) } }))
                        }
                    }.fixedSize()
                }
            }
            if !conflicts.isEmpty { Text("目标稿已有不同版本的同一书摘，请另选新稿。").foregroundStyle(.red) }
            if versions != nil && rows.count < ids.count { Text("旧会话无来源版本、原文已变化或已移除，相关来源未附入。") }
            if block.contains("出处待确认") { Text("有无法匹配的编号，已标为待确认。").foregroundStyle(.orange) }
            ScrollView { Text(block).textSelection(.enabled).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading) }
            HStack {
                Text(error).foregroundStyle(.red)
                Spacer()
                Button(current == nil ? "写入草稿" : "插入当前稿") {
                    var document = target ?? WritingDocument(topic: title)
                    document.insert(block, rows: rows)
                    if let apply { apply(document); close() }
                    else {
                        do {
                            try document.persist(in: context)
                            close()
                            vm.openDraft(document)
                            vm.notice = WorkspaceNotice("已写入草稿，出处已保留")
                        }
                        catch { self.error = error.localizedDescription }
                    }
                }.flatActionButton(.accent, height: 34).disabled(block.isEmpty || !conflicts.isEmpty || (destination != nil && target == nil))
            }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
