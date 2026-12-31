import SwiftUI

struct MemoryLane: View {
    @Environment(AppViewModel.self) private var vm
    @State private var query = ""
    @State private var filter = "历年想法"
    @State private var selection: UUID?
    private func date(_ n: ReadingNote) -> Date { n.createdAt ?? n.importedAt }
    var body: some View {
        let calendar = Calendar.current
        let notes = vm.allNotes.filter { n in
            if filter == "往年今日" {
                let d = date(n)
                guard calendar.component(.year, from: d) < calendar.component(.year, from: .now),
                      calendar.dateComponents([.month, .day], from: d) == calendar.dateComponents([.month, .day], from: .now) else { return false }
            } else if filter == "历年想法", (n.userNote ?? "").isEmpty { return false }
            return query.isEmpty || [n.highlight,n.userNote ?? "",n.book?.title ?? ""].contains { $0.localizedCaseInsensitiveContains(query) }
        }.sorted { date($0) < date($1) }
        VStack(alignment: .leading, spacing: 16) {
            Text("时光回顾").font(.title2.bold())
            HStack {
                Picker("回顾", selection: $filter) {
                    ForEach(["历年想法","往年今日","最早摘录"],id: \.self) { Text($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                TextField("对照同一主题、书名或想法", text: $query)
            }
            if let first = notes.first {
                HStack(spacing: 20) {
                    List(selection: $selection) {
                        ForEach(notes) { n in
                            VStack(alignment: .leading) {
                                Text(date(n),style: .date).font(.caption).foregroundStyle(.secondary)
                                Text(n.book?.title ?? "未归类").bold().lineLimit(1)
                                Text(n.userNote ?? n.highlight).lineLimit(2)
                            }.padding(.vertical,6).tag(n.id)
                        }
                    }.scrollContentBackground(.hidden).frame(minWidth: 160, idealWidth: 210, maxWidth: 260)
                    ScrollView {
                        let n = notes.first { $0.id == selection } ?? first
                        VStack(alignment: .leading,spacing: 16) {
                            entry(n)
                            if let last = notes.last, last.id != n.id {
                                Divider()
                                Text("最近一次").font(.headline)
                                entry(last)
                            }
                            ReflectionEditor(note: n).id(n.id)
                        }.frame(maxWidth: .infinity,alignment: .leading).padding(6)
                    }
                }
            } else { ContentUnavailableView("没有符合条件的书摘",systemImage: "clock") }
        }.padding(24)
    }
    private func entry(_ n: ReadingNote) -> some View {
        VStack(alignment: .leading,spacing: 10) {
            Button("\(date(n).formatted(date: .numeric,time: .omitted)) · \(n.book?.title ?? "原文")") { vm.selectedNote = n }.buttonStyle(.link)
            Text(n.highlight).font(.system(size: 17,design: .serif)).lineSpacing(6).textSelection(.enabled)
            if let thought = n.userNote {
                let parts = thought.components(separatedBy:"\n\n")
                ForEach(parts.indices,id:\.self) { index in
                    let ai = parts[index].hasPrefix("AI · ")
                    Text(ai ? "AI 解读" : "我的想法").bold()
                    Text(ai ? String(parts[index].dropFirst(5)) : parts[index]).textSelection(.enabled)
                }
            }
        }
    }
}

struct ReflectionEditor: View {
    let note: ReadingNote
    @Environment(AppViewModel.self) private var vm
    @Environment(\.modelContext) private var context
    @State private var newThought = ""
    @State private var error = false
    var body: some View {
        VStack(alignment: .leading) {
            TextField("今天再读，你怎么想？",text: $newThought,axis: .vertical).lineLimit(1...6)
            HStack {
                Button("追加想法") {
                    let old = (note.userNote,note.updatedAt)
                    let stamp = Date.now.formatted(date: .numeric,time: .shortened)
                    note.userNote = [old.0,"【\(stamp)】\(newThought)"].compactMap { $0 }.joined(separator: "\n\n")
                    note.updatedAt = .now
                    do {
                        try context.save()
                        newThought = ""
                        NotificationCenter.default.post(name: .libraryContentChanged,object: nil)
                    } catch { (note.userNote,note.updatedAt) = old; self.error = true }
                }.flatActionButton(.accent,height: 28).disabled(newThought.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("过去的我",systemImage: "sparkles") { vm.assistant.start(.reflect,notes: [note]) }.flatActionButton(height: 28)
                Button("关联书摘") { vm.assistant.start(.links,notes: [note]) }.flatActionButton(height: 28)
            }
        }.alert("保存失败，文字已保留",isPresented: $error) { Button("好") {} }
    }
}
