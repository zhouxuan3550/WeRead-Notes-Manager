import SwiftUI

struct ScopedAsk: View {
    let ids: [UUID]
    let judgment: String
    @Environment(AppViewModel.self) private var vm
    @State private var picked: Set<UUID>
    @State private var question: String
    @State private var thoughts = false
    @State private var previous: (ScopedRequest, String)?
    @State private var answer = ""
    @State private var last = ""
    @State private var error = ""
    @State private var request: Task<Void, Never>?
    @State private var writing = false
    @State private var preview = false
    @State private var follow = false
    @AppStorage(AIProvider.selectionKey) private var provider = AIProvider.openAI

    init(ids: [UUID], seed: String, judgment: String = "") {
        self.judgment = judgment
        self.ids = ids
        _picked = State(initialValue: ids.count <= 16 ? Set(ids) : [])
        _question = State(initialValue: seed)
    }

    private var scope: ScopedRequest? {
        ScopedRequest(ids: ids.filter(picked.contains), map: vm.activeNoteMap, thoughts: thoughts,
                      provider: provider, model: provider.savedModel)
    }

    var body: some View {
        let current = scope
        VStack(alignment: .leading, spacing: 12) {
            if writing, let current {
                DraftInsertion(title: last, ids: current.ids, answer: answer, close: { writing = false })
            } else {
            HStack {
                Label("只问所选", systemImage: "sparkles").font(.headline)
                Text("已选 \(picked.count) / \(ids.count) · 发送 \(current?.ids.count ?? 0) 条")
                Spacer()
                Button("关闭") { stop(); if vm.scoped == nil { vm.study = nil }; vm.scoped = nil }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Toggle("附带想法", isOn: $thoughts)
                Spacer()
                Button(preview ? "返回选材" : "核对发送内容") { preview.toggle() }.disabled(current == nil)
            }.disabled(request != nil)
            if current == nil {
                Text("请勾选 1 至 16 条可用材料。纯想法须开启「附带想法」或取消勾选。").foregroundStyle(.secondary)
            }
            if preview, let current {
                ScrollView { Text(current.prompt(question, prior: follow ? previous : nil)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading) }
            } else if !answer.isEmpty {
                ScrollView {
                    Text(answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                Toggle("追问时附上轮对话", isOn: $follow).disabled(request != nil)
                HStack {
                    Button("返回选材") { reset() }
                    Spacer()
                    Button("重新生成") { question = last; follow = false; send(current) }
                    Button("带出处插入…") { writing = true }
                }.disabled(request != nil)
            } else {
                List(ids, id: \.self) { id in
                    let n = vm.activeNoteMap[id]
                    Toggle(isOn: Binding(get: { picked.contains(id) }, set: {
                        if $0 { picked.insert(id) } else { picked.remove(id) }
                    })) {
                        if let n, let row = BookPassage(n) {
                            Text(row.label + (n.noteKind == "review" ? " · 纯想法" : "") + "  " + row.text).lineLimit(2)
                        } else { Text("来源不可用") }
                    }.disabled(!picked.contains(id) && (picked.count >= 16 || n == nil))
                }.disabled(request != nil)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).lineLimit(3) }
                if !judgment.isEmpty, !question.contains(judgment) {
                    Button("填入我的判断") { question += "\n" + judgment }.disabled(request != nil)
                }
            AssistantComposer(question: $question, busy: request != nil, enabled: current != nil,
                              retry: !error.isEmpty, stop: stop, send: { send(current) })
            }
        }.scrollContentBackground(.hidden)
        .onChange(of: current) { stop() }.onDisappear { stop() }

    }

    private func reset() {
        writing = false; answer = ""; error = ""; previous = nil; follow = false; preview = false
    }
    private func stop() { request?.cancel(); request = nil; reset() }

    private func send(_ current: ScopedRequest?) {
        guard let current, current == scope else { return }
        let prompt = current.prompt(question, prior: follow ? previous : nil)
        last = question
        preview = false
        error = ""
        answer = ""
        request = Task { @MainActor in
            defer { if !Task.isCancelled { request = nil } }
            do {
                try Task.checkCancellation()
                let service = try AIChatService.configured()
                guard service.provider == current.provider, service.model == current.model, scope == current else {
                    throw AIChatServiceError.requestFailed("材料或模型已变化，请重新核对。")
                }
                for try await delta in service.askStream(input: prompt) {
                    try Task.checkCancellation()
                    guard scope == current else { reset(); return }
                    answer += delta
                }
                try Task.checkCancellation()
                guard current == scope else { reset(); return }
                guard !answer.isEmpty else { throw AIChatServiceError.emptyResponse }
                previous = (current, last + "\n" + answer)
                question = ""
                follow = false
            } catch {
                if !Task.isCancelled { answer = ""; self.error = error.localizedDescription }
            }
        }
    }
}
