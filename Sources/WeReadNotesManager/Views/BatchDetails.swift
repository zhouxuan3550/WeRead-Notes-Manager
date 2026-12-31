import SwiftUI
import SwiftData

struct BatchButton: View {
    let id: UUID
    @Query private var records: [ImportRecord]
    init(id: UUID) {
        self.id = id
        _records = Query(filter: #Predicate<ImportRecord> { $0.id == id })
    }
    @State private var open = false
    var body: some View {
        let label = records.first.map { "新增 \($0.notesCreated) · 更新 \($0.notesUpdated) · 查看变化" } ?? "查看本次变化"
        Button(label, systemImage: "list.bullet") { open = true }
            .flatActionButton(height: 30)
            .sheet(isPresented: $open) { BatchDetails(id: id) }
    }
}

struct BatchDetails: View {
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppViewModel.self) private var vm
    @State private var entries = [BatchEntry]()
    @State private var kind = BatchEntry.Kind.added
    @State private var exceptions = BookRule.exceptions
    @State private var message = "读取中…"
    @State private var groups = [(key: String, entries: [BatchEntry])]()
    @State private var counts = [BatchEntry.Kind: Int]()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("本次变化").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(message).foregroundStyle(.secondary).lineLimit(3)
            Picker("类型", selection: $kind) {
                ForEach(BatchEntry.Kind.allCases, id: \.self) { k in
                    Text("\(k.rawValue) \(counts[k, default: 0])").tag(k)
                }
            }.labelsHidden().pickerStyle(.segmented)
            if kind == .filtered {
                Text("设置例外后请重新同步或导入。取消例外不会删除本地笔记。").foregroundStyle(.secondary)
            }
            List {
                ForEach(groups, id: \.key) { group in
                    Section {
                        if kind == .filtered {
                            Toggle("仍然保留这本", isOn: Binding(get: { exceptions.contains(group.key) }, set: { value in
                                var all = BookRule.exceptions
                                if value { all.insert(group.key) } else { all.remove(group.key) }
                                BookRule.exceptions = all
                                exceptions = all
                                vm.noteChanged()
                            }))
                        } else {
                            ForEach(group.entries.indices, id: \.self) { i in
                                let item = group.entries[i]
                                if let uuid = item.noteID {
                                    if let n = vm.activeNoteMap[uuid], !n.isInTrash {
                                        DisclosureGroup(String(n.highlight.prefix(42))) {
                                            Text(n.highlight).textSelection(.enabled)
                                            if let thought = n.userNote { Text(thought).foregroundStyle(.secondary) }
                                            if !item.detail.isEmpty { Text(item.detail) }
                                        }
                                    } else { Text("书摘已不可用") }
                                } else { Text(item.detail) }
                            }
                        }
                    } header: {
                        Text((group.entries.first?.title ?? "") + " · \(group.entries.count) 条" +
                             (group.key.hasPrefix("weread:") ? " · " + group.key : ""))
                    }
                }
            }.scrollContentBackground(.hidden).overlay { if groups.isEmpty { Text("没有此类记录") } }
        }.padding(20).frame(width: 740, height: 500)
        .task {
            do {
                let key = id
                guard let record = try context.fetch(FetchDescriptor<ImportRecord>(predicate: #Predicate { $0.id == key })).first,
                      let data = record.changes else { message = "此批次没有明细"; return }
                message = record.message ?? record.fileName
                entries = try await Task.detached { try JSONDecoder().decode([BatchEntry].self, from: data) }.value
                counts = Dictionary(grouping: entries, by: \.kind).mapValues(\.count)
                kind = BatchEntry.Kind.allCases.first { counts[$0] != nil } ?? .added
                regroup()
            } catch { message = error.localizedDescription }
        }.onChange(of: kind) { regroup() }
    }

    private func regroup() {
        groups = Dictionary(grouping: entries.filter { $0.kind == kind }, by: \.key)
            .map { ($0.key, $0.value) }.sorted { ($0.1.first?.title ?? "") < ($1.1.first?.title ?? "") }
    }
}
