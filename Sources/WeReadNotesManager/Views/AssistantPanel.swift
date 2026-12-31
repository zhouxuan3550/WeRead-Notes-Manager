import SwiftUI
import SwiftData

struct AssistantWorkspace<Content: View>: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduce
    @ViewBuilder let content: Content

    @ViewBuilder private func panel(_ compact: Bool) -> some View {
        if let scope = vm.scoped {
            ScopedAsk(ids: scope.ids, seed: scope.seed, judgment: scope.judgment)
                .id(scope.id).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.surface)
        } else {
            AssistantPanel(compact: compact)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let minimum: CGFloat = [.allNotes, .projects, .books, .dashboard].contains(vm.selectedSidebarItem) ? 560 : 680
            let width = WorkspaceLayout.panelWidth(geometry.size.width, minimum: minimum)
            let wide = width != nil
            let open = vm.assistant.visible || vm.scoped != nil
            // 两种宽度复用同一面板，拖动窗口时不重置输入或中断流式回答。
            ZStack(alignment: .trailing) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    .padding(.trailing, open ? (width ?? 0) : 0)
                    .accessibilityHidden(open && !wide)
                if open && !wide {
                    Color.black.opacity(0.22).onTapGesture {
                        if vm.scoped != nil { vm.scoped = nil }
                        else { vm.assistant.toggle(vm) }
                    }
                }
                if open {
                    panel(!wide)
                        .frame(width: width ?? min(geometry.size.width, 392))
                        .overlay(alignment: .leading) { Divider() }
                        .transition(.move(edge: .trailing))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .animation(reduce ? nil : .easeOut(duration: 0.18), value: open)
            .onChange(of: vm.assistant.visible) { if vm.assistant.visible { vm.scoped = nil } }
        }
    }
}

struct AssistantActions: View {
    @Environment(AppViewModel.self) private var vm
    let actions: [ReadingAction]
    let notes: [ReadingNote]
    var title: String? = nil

    var body: some View {
        ForEach(actions) { action in
            Button(action.rawValue, systemImage: "sparkles") {
                vm.assistant.start(action, notes: notes, title: title)
            }.disabled(notes.isEmpty)
        }
    }
}

struct DailyInsightStrip: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var palette
    @Environment(\.modelContext) private var context
    private var ai: ReadingAssistant { vm.assistant }

    var body: some View {
        let item = ai.history.first { $0.day == Date.now.quotaDayString && $0.available(in: Set(vm.activeNoteMap.keys)) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("每日洞察", systemImage: "sparkles").font(.headline)
                    .foregroundStyle(palette.textPrimary, palette.accent)
                Spacer()
                if ai.busy && ai.thread.action == .daily {
                    Button("查看进度") { ai.visible = true }.flatActionButton(height: 30)
                } else {
                    Button(item == nil ? "生成洞察" : "继续思考") {
                        ai.daily(vm, context: context)
                    }.flatActionButton(height: 30).disabled(ai.busy)
                }
                Menu {
                    ForEach([ReadingAction.debate, .question]) { action in
                        Button(action.rawValue) {
                            ai.start(action, notes: AssistantLibrary.daily(vm.allNotes), title: action.rawValue)
                        }
                    }
                } label: { Image(systemName: "ellipsis").frame(width: 23) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("观点碰撞与今日思考题")
            }
            if let answer = item?.turns.first?.answer {
                Text(answer).lineSpacing(4).lineLimit(4).textSelection(.enabled)
            } else if ai.thread.action == .daily, let message = ai.message {
                Text(message).foregroundStyle(palette.textSecondary)
            }
        }
    }
}

private struct AssistantPanel: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var p
    @Environment(\.modelContext) private var context
    @AppStorage(AIProvider.selectionKey) private var provider = AIProvider.openAI
    @FocusState private var focused: Bool
    @State private var insertTurn: AssistantTurn?
    @State private var historyOpen = false
    @State private var clearAll = false
    @State private var applyTags = false
    let compact: Bool
    private var ai: ReadingAssistant { vm.assistant }
    private var thread: AssistantThread { ai.thread }
    private var active: Bool {
        thread.turns.allSatisfy { $0.sources.allSatisfy { vm.activeNoteMap[$0] != nil } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            if historyOpen {
                history
            } else if let turn = insertTurn {
                DraftInsertion(title: turn.question, ids: turn.sources, answer: turn.answer, versions: turn.sourceVersions ?? [:], close: { insertTurn = nil })
            } else if active {
                conversation
                Divider()
                composer.padding(14)
            } else {
                ContentUnavailableView("书摘已移除", systemImage: "text.book.closed")
                Button("新建对话") { ai.openCurrent(vm) }.flatActionButton().padding()
            }
        }
        .foregroundStyle(p.textPrimary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.surface)
        .dropDestination(for: String.self) { ids,_ in
            let notes = ids.compactMap { UUID(uuidString:$0) }.compactMap { vm.activeNoteMap[$0] }
            guard !ai.busy, !notes.isEmpty else { return false }
            setScope(thread.scope + notes.map(\.id))
            return true
        }
        .onChange(of: (vm.selectedNote ?? vm.readingFocus)?.id, initial: true) { _, _ in followCurrent() }
        .onChange(of: ai.busy) { _, _ in followCurrent() }
        .onChange(of: thread.id) { insertTurn = nil; historyOpen = false }
        .onAppear { ai.history = AssistantLibrary.load(context) }
        .onChange(of: ai.focus, initial: true) { _, _ in focused = true }
        .confirmationDialog("清空本机所有助手对话，包括置顶的对话？", isPresented: $clearAll) {
            Button("清空所有对话", role: .destructive) { ai.forget(nil, context: context) }
        }
    }

    private func followCurrent() {
        ai.follow(vm.selectedNote ?? vm.readingFocus)
    }

    private func setScope(_ ids: [UUID], mode: ReadingAssistant.ScopeMode = .pinned) {
        let draft = ai.input
        var seen = Set<UUID>()
        let notes = ids.filter { seen.insert($0).inserted }.compactMap { vm.activeNoteMap[$0] }
        guard !notes.isEmpty || mode == .library else { return }
        ai.start(notes: notes,question: draft)
        ai.mode = mode
    }

    private var scopeControls: some View {
        HStack {
            let current = vm.selectedNote ?? vm.readingFocus
            Picker("助手范围",selection: Binding(get: { ai.mode },set: { mode in
                switch mode {
                case .follow: if let current { setScope([current.id],mode: .follow) }
                case .library: setScope([],mode: .library)
                case .pinned:
                    if thread.scope.isEmpty {
                        if let current { setScope([current.id]) }
                        else if let ids = thread.turns.last?.sources { setScope(ids) }
                    } else { ai.mode = .pinned }
                }
            })) {
                Text("跟随").tag(ReadingAssistant.ScopeMode.follow).disabled(current == nil)
                Text("固定").tag(ReadingAssistant.ScopeMode.pinned).disabled(current == nil && thread.scope.isEmpty && thread.turns.isEmpty)
                Text("全库").tag(ReadingAssistant.ScopeMode.library)
            }.pickerStyle(.segmented).labelsHidden()
            Menu {
                if let current, !thread.scope.contains(current.id) {
                    Button("加入当前书摘") { setScope(thread.scope + [current.id]) }
                }
                Section("最近阅读") {
                    ForEach(vm.plan.recent.prefix(10),id: \.self) { id in
                        if let n = vm.activeNoteMap[id], !thread.scope.contains(id) {
                            Button(String(n.highlight.prefix(18))) { setScope(thread.scope + [id]) }
                        }
                    }
                }
                Section("移除材料") {
                    ForEach(thread.scope.prefix(40),id: \.self) { id in
                        if let n = vm.activeNoteMap[id] {
                            Button(String(n.highlight.prefix(18))) {
                                let left = thread.scope.filter { $0 != id }
                                setScope(left,mode: left.isEmpty ? .library : .pinned)
                            }
                        }
                    }
                }
            } label: { Label("选材",systemImage: "text.badge.plus") }.fixedSize().menuStyle(.borderlessButton)
        }.disabled(ai.busy)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("阅读助手", systemImage: "sparkles").labelStyle(.titleAndIcon).font(.headline)
                    .foregroundStyle(p.textPrimary, p.accent)
                Spacer()
                if !thread.turns.isEmpty {
                    Button(thread.pinned ? "取消置顶" : "置顶", systemImage: thread.pinned ? "pin.fill" : "pin") {
                        ai.pin(thread, context: context)
                    }.help(thread.pinned ? "取消置顶" : "置顶对话").disabled(ai.busy)
                }
                Button("对话历史", systemImage: historyOpen ? "chevron.backward" : "clock.arrow.circlepath") {
                    historyOpen.toggle()
                }.help(historyOpen ? "返回对话" : "对话历史").disabled(ai.history.isEmpty && !historyOpen)
                Button("新建对话", systemImage: "plus") { ai.openCurrent(vm) }.help("用当前内容新建对话")
                Button("关闭", systemImage: "xmark") { ai.toggle(vm) }.help("关闭助手").keyboardShortcut(.cancelAction)
            }
            .buttonStyle(.plain).labelStyle(.iconOnly)
            scopeControls
            HStack {
                Menu {
                    Button("每日洞察") { ai.daily(vm, context: context) }.disabled(ai.busy)
                    Button("使用当前页面") { ai.openCurrent(vm) }
                    Button("在全部书摘中检索") { ai.start() }
                    if let book = vm.selectedBook ?? vm.selectedNote?.book {
                        Button("当前书籍") { ai.start(notes: book.activeNotes, title: book.title) }
                    }
                } label: {
                    Text(thread.title).lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton)
                Spacer(minLength: 8)
                let count = thread.scope.count
                Text(thread.action.needsRelated || thread.action == .otherBooks || thread.action == .debate ? "含关联书摘" : (count == 0 ? "本地检索" : (count > 16 ? "\(count) 条 · 最多 16 条原文" : "\(count) 条书摘")))
                    .font(.caption).foregroundStyle(p.textSecondary)
            }
        }
    }

    private var history: some View {
        let ids = Set(vm.activeNoteMap.keys)
        let items = ai.history.filter { $0.available(in: ids) }.sorted { $0.pinned && !$1.pinned }
        return VStack(alignment: .leading, spacing: 12) {
            Button("返回对话", systemImage: "chevron.left") { historyOpen = false }.buttonStyle(.plain)
            List(items) { item in
                Button {
                    ai.resume(item)
                    historyOpen = false
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text((item.pinned ? "置顶 · " : "") + item.title).font(.headline).lineLimit(1)
                        Text(item.turns.first?.question ?? "").lineLimit(2).foregroundStyle(p.textSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.listStyle(.plain).scrollContentBackground(.hidden)
            HStack {
                if !thread.turns.isEmpty {
                    Button("删除当前对话", role: .destructive) { ai.forget(thread.id, context: context); historyOpen = false }
                }
                Spacer()
                Button("清空所有对话…", role: .destructive) { clearAll = true }
            }.buttonStyle(.borderless)
        }.padding(16)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if thread.turns.isEmpty && !ai.busy { suggestions }
                    ForEach(thread.turns) { turn in
                        question(turn.question)
                        Text(turn.answer).textSelection(.enabled).lineSpacing(5)
                        if thread.action != .quiz || thread.turns.count > 1 {
                            sources(turn)
                        }
                        if thread.action == .organize && thread.turns.first?.id == turn.id && !turn.categories.isEmpty {
                            Button("将分类添加为标签…") { applyTags = true }
                                .flatActionButton(height: 30)
                                .confirmationDialog("为仍在收藏的书摘添加标签？已有标签将保留。", isPresented: $applyTags) {
                                    Button("添加标签") { ai.applyCategories(turn, context: context, vm: vm) }
                                } message: {
                                    Text(turn.categories.keys.sorted().joined(separator: "、"))
                                }
                        }
                        controls(turn)
                        Divider()
                    }
                    if ai.busy {
                        question(ai.pendingQuestion)
                        if ai.streaming.isEmpty { ProgressView().controlSize(.small) }
                        else { Text(ai.streaming).lineSpacing(5) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .onChange(of: ai.streaming.count / 60) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: thread.turns.last?.id, initial: true) { _, id in
                if id != nil { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    private func question(_ value: String) -> some View {
        Text(value).foregroundStyle(p.textPrimary).lineSpacing(3)
            .padding(10).background(p.accentSoft, in: RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var suggestions: some View {
        let note = thread.scope.count == 1 ? vm.activeNoteMap[thread.scope[0]] : nil
        let options: [ReadingAction] = note != nil
            ? [.explain, .example, .counter, .links, .reflect, .quiz]
            : [.summary, .topics, .debate, .pitches, .outline, .quotes]
        return VStack(alignment: .leading, spacing: 16) {
            if let note, thread.action != .quiz {
                Text(note.highlight).lineLimit(5).lineSpacing(4).foregroundStyle(p.textSecondary)
            }
            if thread.action == .ask {
                Text("从这里开始").font(.headline)
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 8) {
                    ForEach(options) { action in
                        Button {
                            let notes = thread.scope.isEmpty ? AssistantLibrary.sample(vm.allNotes, limit: 16, byBook: true)
                                : thread.scope.compactMap { vm.activeNoteMap[$0] }
                            ai.start(action, notes: notes, title: thread.title)
                        } label: { Text(action.rawValue).frame(maxWidth: .infinity) }
                        .flatActionButton(height: 32).disabled(vm.allNotes.isEmpty)
                    }
                }
            } else {
                Label(thread.action.rawValue, systemImage: "sparkles").foregroundStyle(p.accent).font(.headline)
            }
            if thread.action != .quiz && !ai.related.isEmpty {
                Text("相关书摘").font(.headline)
                ForEach(ai.related, id: \.self) { id in
                    if let other = vm.activeNoteMap[id] { link(other, prefix: "") }
                }
            }
        }.task(id: thread.id) {
            guard let note, thread.action != .quiz else { return }
            let matches = try? await LibrarySearch.matches(vm.allNotes, query: note.highlight, limit: 4, excluding: note.id)
            if !Task.isCancelled { ai.related = matches?.map(\.id) ?? [] }
        }
    }

    private func link(_ note: ReadingNote, prefix: String) -> some View {
        Button {
            if ai.mode == .follow { ai.mode = .pinned }
            vm.selectedBook = note.book
            vm.selectedNote = note
            if compact { ai.visible = false }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(prefix + (note.book?.title ?? "书摘")).foregroundStyle(p.accent).lineLimit(1)
                Text(note.highlight).foregroundStyle(p.textSecondary).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help("打开原文")
    }

    private func sources(_ turn: AssistantTurn) -> some View {
        let numbers = turn.references.isEmpty ? Array(1...max(1, turn.sources.count)) : turn.references
        return DisclosureGroup(turn.references.isEmpty ? "参考书摘 · \(numbers.count)" : "引用原文 · \(numbers.count)") {
            ForEach(numbers, id: \.self) { n in
                if n <= turn.sources.count, let note = vm.activeNoteMap[turn.sources[n - 1]] {
                    link(note, prefix: "[\(n)] ").padding(.vertical, 4)
                }
            }
        }.font(.callout)
    }

    private func controls(_ turn: AssistantTurn) -> some View {
        HStack(spacing: 12) {
            Text(turn.model).lineLimit(1).font(.caption)
            Spacer()
            Button("复制", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                if NSPasteboard.general.setString(turn.answer, forType: .string) { vm.notice = WorkspaceNotice("已复制回答") }
            }.help("复制回答")
            if turn.id == thread.turns.last?.id {
                Button("重新生成", systemImage: "arrow.clockwise") { ai.send(vm, context: context, regenerate: true) }
                    .disabled(ai.busy).help("重新生成")
            }
            Menu {
                Button("带出处插入…") { insertTurn = turn }
                ForEach(turn.sources, id: \.self) { id in
                    if let note = vm.activeNoteMap[id] {
                        Menu(String(note.highlight.prefix(22))) {
                            Button("追加到想法") { ai.store(turn, note: note, asCard: false, context: context, vm: vm) }
                            Button("保存为写作素材") { ai.store(turn, note: note, asCard: true, context: context, vm: vm) }
                        }
                    }
                }
            } label: { Label("保存", systemImage: "square.and.arrow.down") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("保存到想法或写作素材")
        }
        .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(p.textSecondary)
    }

    private var composer: some View {
        @Bindable var state = ai
        return VStack(alignment: .leading, spacing: 10) {
            if let message = ai.message { Text(message).font(.callout).textSelection(.enabled).lineLimit(4) }
            TextField(thread.action == .quiz && !thread.turns.isEmpty ? "写下你的回答…" : "向书摘提问…",
                      text: $state.input, axis: .vertical)
                .lineLimit(2...6).textFieldStyle(.plain).focused($focused).disabled(ai.busy)
                .onSubmit { ai.send(vm, context: context) }
                .padding(10).appFieldSurface(isActive: focused)
            HStack {
                Button {
                    ai.toggle(vm)
                    vm.selectedNote = nil
                    vm.selectedBook = nil
                    vm.showAISettings = true
                    vm.selectedSidebarItem = .settings
                } label: {
                    Label(provider.label + (provider == .ollama ? " · 本机" : " · 发送相关书摘"), systemImage: "gearshape")
                        .font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                }.buttonStyle(.plain).help(provider.savedModel)
                Spacer()
                AssistantSubmit(busy: ai.busy, ready: !ai.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                stop: { ai.stop() }, send: { ai.send(vm, context: context) })
            }
        }
    }
}
