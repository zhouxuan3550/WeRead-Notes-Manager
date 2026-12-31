import Foundation
import SwiftData
import Observation

@Observable
final class ReadingAssistant {
    enum ScopeMode: String, CaseIterable { case follow = "跟随", pinned = "固定", library = "全库" }
    var mode = ScopeMode.library
    var visible = false
    var thread = AssistantThread(title: "全部书摘", scope: [], action: .ask)
    var history: [AssistantThread] = []
    var input = ""
    var streaming = ""
    var pendingQuestion = ""
    var message: String?
    var busy = false
    var related: [UUID] = []
    var focus = UUID()
    private var requestID = UUID()
    private var work: Task<Void, Never>?
    private var loaded = false

    @MainActor func load(context: ModelContext) {
        guard !loaded else { return }
        history = AssistantLibrary.load(context)
        loaded = true
    }

    func stop() {
        work?.cancel()
        requestID = UUID()
        busy = false
        pendingQuestion = ""
        streaming = ""
        work = nil
    }

    func start(_ action: ReadingAction = .ask, notes: [ReadingNote] = [], title: String? = nil,
               question: String? = nil, reveal: Bool = true) {
        let active = notes.filter { !$0.isInTrash && !$0.isDemo }
        guard notes.isEmpty || !active.isEmpty else { return }
        stop()
        mode = active.isEmpty ? .library : (active.count == 1 && action == .ask ? .follow : .pinned)
        let name = title ?? (active.count == 1 ? active.first?.book?.title : nil)
        thread = AssistantThread(title: name ?? (notes.isEmpty ? "全部书摘" : "已选书摘"), scope: active.map(\.id), action: action)
        if action == .daily { thread.day = Date.now.quotaDayString }
        input = question ?? action.instruction
        related = []
        message = nil
        visible = reveal
        focus = UUID()
    }

    func follow(_ note: ReadingNote?) {
        guard visible, mode == .follow, !busy, let note, thread.scope != [note.id] else { return }
        start(notes: [note], question: input)
    }

    func resume(_ item: AssistantThread) {
        stop()
        mode = item.scope.isEmpty ? .library : .pinned
        thread = item
        input = ""
        message = nil
        related = []
        visible = true
        focus = UUID()
    }

    @MainActor func openCurrent(_ vm: AppViewModel) {
        if let note = vm.selectedNote ?? vm.readingFocus, !note.isInTrash {
            start(notes: [note])
        } else if let book = vm.selectedBook {
            start(notes: book.activeNotes, title: book.title)
        } else if vm.selectedSidebarItem == .favorites || vm.selectedSidebarItem == .unreviewed {
            start(notes: vm.filteredNotes, title: vm.selectedSidebarItem?.label)
        } else {
            start(question: vm.selectedSidebarItem == .allNotes ? vm.searchText : "")
        }
    }

    @MainActor func toggle(_ vm: AppViewModel) {
        if visible { visible = false; stop(); return }
        let current = (vm.selectedNote ?? vm.readingFocus)?.id
        let sameContext = current.map { thread.scope == [$0] } ?? (thread.scope.isEmpty && vm.selectedSidebarItem == .dashboard)
        if busy || mode == .pinned || (!thread.turns.isEmpty || !input.isEmpty) && sameContext {
            visible = true
            focus = UUID()
        } else {
            openCurrent(vm)
        }
    }

    @MainActor func changeHistory(_ items: [AssistantThread], context: ModelContext) {
        do {
            // 同一书库的多个窗口各自持有会话，提交时只改动本窗口编辑过的条目。
            let old = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) })
            let removed = Set(old.keys).subtracting(items.map(\.id))
            var latest = AssistantLibrary.load(context)
            latest.removeAll { removed.contains($0.id) }
            for item in items.reversed() {
                let before = old[item.id]
                guard before?.modified != item.modified || before?.pinned != item.pinned else { continue }
                var copy = item
                if let before {
                    guard let remote = latest.first(where: { $0.id == item.id }) else { continue }
                    if item.modified == before.modified {
                        copy = remote
                        copy.pinned = item.pinned
                    } else if remote.modified != before.modified {
                        copy.id = UUID()
                        copy.title += " · 分支"
                        if thread.id == item.id { thread = copy }
                    } else { copy.pinned = remote.pinned }
                }
                latest.removeAll { $0.id == copy.id }
                latest.insert(copy, at: 0)
            }
            try AssistantLibrary.save(latest, context: context)
            history = latest
        } catch { message = "无法保存对话：" + error.localizedDescription }
    }

    @MainActor func pin(_ item: AssistantThread, context: ModelContext) {
        var copy = item
        copy.pinned.toggle()
        changeHistory([copy] + history.filter { $0.id != item.id }, context: context)
        if thread.id == item.id { thread.pinned = copy.pinned }
    }

    @MainActor func forget(_ id: UUID?, context: ModelContext) {
        if id == nil { history = AssistantLibrary.load(context) }
        if id == nil || thread.id == id { start() }
        changeHistory(history.filter { id != nil && $0.id != id }, context: context)
    }

    @MainActor func daily(_ vm: AppViewModel, context: ModelContext, automatic: Bool = false) {
        load(context: context)
        let day = Date.now.quotaDayString
        let defaults = UserDefaults.standard
        if let item = history.first(where: { $0.day == day && $0.available(in: Set(vm.allNotes.map(\.id))) }) {
            if !automatic { resume(item) }
            return
        }
        if automatic {
            guard !busy, !visible, thread.turns.isEmpty, defaults.bool(forKey: "ai.dailyEnabled"),
                  defaults.string(forKey: "ai.dailyProvider") == AIProvider.selected.rawValue,
                  defaults.string(forKey: "ai.lastAttempt") != day else { return }
        }
        let notes = AssistantLibrary.daily(vm.allNotes)
        guard !notes.isEmpty else { return }
        start(.daily, notes: notes, title: "每日洞察", reveal: !automatic)
        defaults.set(day, forKey: "ai.lastAttempt")
        send(vm, context: context)
    }

    @MainActor func send(_ vm: AppViewModel, context: ModelContext, regenerate: Bool = false,
                         stream: ((String) -> AsyncThrowingStream<String, Error>)? = nil) {
        guard !busy else { return }
        load(context: context)
        var base = thread
        let previous = regenerate ? base.turns.popLast() : nil
        let question = (previous?.question ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        let token = UUID()
        requestID = token
        busy = true
        message = nil
        streaming = ""
        pendingQuestion = question
        work = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if requestID == token { busy = false; pendingQuestion = ""; streaming = ""; work = nil }
            }
            do {
                let current = vm.allNotes
                let lookup = vm.activeNoteMap
                guard base.available(in: Set(lookup.keys)) else {
                    throw AIChatServiceError.requestFailed("原始书摘已移除，请新建对话。")
                }
                let chosen = base.scope.compactMap { lookup[$0] }
                var sources: [ReadingNote]
                var overview = ""
                if [.summary,.map,.topics,.report,.repeatIdeas,.pitches].contains(base.action), !chosen.isEmpty {
                    let digest = await KnowledgeIndex.shared.digest(chosen.compactMap(BookPassage.init))
                    overview = digest.summary + "\n"
                    sources = digest.representatives.compactMap { lookup[$0] }
                } else if let ids = previous?.sources ?? (base.action == .quiz ? base.turns.last?.sources : nil) {
                    sources = ids.compactMap { lookup[$0] }
                } else if base.scope.isEmpty {
                    let hits = try await LibrarySearch.matches(current, query: question, limit: 10)
                    let last = base.turns.last?.sources.compactMap { lookup[$0] } ?? []
                    let matched = Set(hits.map(\.id))
                    sources = hits + last.filter { !matched.contains($0.id) }.prefix(hits.isEmpty ? 10 : 3)
                } else if base.action == .otherBooks || base.action == .debate {
                    let bookIDs = Set(chosen.compactMap { $0.book?.id })
                    if bookIDs.count > 1 && base.action == .debate {
                        sources = AssistantLibrary.sample(chosen, limit: 16, byBook: true)
                    } else {
                        let anchors = AssistantLibrary.sample(chosen, limit: 5)
                        let pool = current.filter { note in
                            guard let book = note.book else { return false }
                            return !bookIDs.contains(book.id)
                        }
                        let query = anchors.map { String($0.highlight.prefix(50)) }.joined(separator: " ")
                        let hits = try await LibrarySearch.matches(pool, query: query, limit: 30)
                        guard !hits.isEmpty else {
                            throw AIChatServiceError.requestFailed("没有找到其他书中的相关摘录。")
                        }
                        sources = anchors + AssistantLibrary.sample(hits, limit: 8, byBook: true)
                    }
                } else if base.action.needsRelated, let anchor = chosen.first {
                    let pool = base.action == .reflect ? current.filter {
                        $0.userNote?.isEmpty == false && ($0.createdAt ?? $0.importedAt) < (anchor.createdAt ?? anchor.importedAt)
                    } : current
                    let hits = try await LibrarySearch.matches(pool, query: anchor.highlight, limit: 10, excluding: anchor.id)
                    sources = [anchor] + hits
                } else if base.action == .ask && chosen.count > 16 {
                    sources = try await LibrarySearch.matches(chosen, query: question, limit: 12)
                } else {
                    sources = AssistantLibrary.sample(chosen, limit: 16)
                }
                try Task.checkCancellation()
                let rows = sources.compactMap(BookPassage.init)
                guard !rows.isEmpty else {
                    throw AIChatServiceError.requestFailed("没找到相关书摘。试试书名、短一些的关键词，或先导入笔记。")
                }
                let service = try stream == nil ? AIChatService.configured() : AIChatService(provider: .ollama, apiKey: "", model: "test")
                let prompt = overview + AssistantLibrary.prompt(rows, question: question, thread: base)
                let key = AssistantLibrary.key(service, input: prompt)
                let ids = rows.map(\.id)
                let cached = regenerate ? nil : history.lazy.flatMap(\.turns).first { $0.key == key && $0.sources == ids }
                var answer = ""
                if let cached {
                    answer = cached.answer
                    message = "已复用本地回答"
                } else {
                    for try await chunk in stream?(prompt) ?? service.askStream(input: prompt) {
                        try Task.checkCancellation()
                        guard token == requestID else { return }
                        answer += chunk
                        streaming = answer
                    }
                }
                try Task.checkCancellation()
                guard requestID == token, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                guard rows == ids.compactMap({ vm.activeNoteMap[$0] }).compactMap(BookPassage.init) else {
                    throw AIChatServiceError.requestFailed("书摘已变化，本次回答未保存。")
                }
                let versions = try Dictionary(sources.map { ($0.id, try HashService.contentDigest($0)) }, uniquingKeysWith: { a,_ in a })
                base.turns.append(AssistantTurn(question: question, answer: answer, sources: ids, sourceVersions: versions,
                                                model: service.model, key: key))
                base.modified = .now
                thread = base
                input = ""
                let others = history.filter { $0.id != base.id }
                changeHistory([base] + others.filter(\.pinned) + others.filter { !$0.pinned }.prefix(49), context: context)
                focus = UUID()
            } catch {
                if requestID == token, !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    @MainActor func applyCategories(_ turn: AssistantTurn, context: ModelContext, vm: AppViewModel) {
        guard thread.action == .organize, thread.turns.first?.id == turn.id else { return }
        var added = [(ReadingNote, Tag, Date)]()
        for (name, ids) in turn.categories {
            let notes = ids.compactMap { vm.activeNoteMap[$0] }.filter { $0.isFavorite && !$0.isInTrash }
            guard !notes.isEmpty, let tag = vm.findOrCreateTag(name: name, context: context) else { continue }
            for note in notes where !note.tags.contains(where: { $0.id == tag.id }) {
                added.append((note, tag, note.updatedAt))
                note.tags.append(tag)
                note.updatedAt = .now
            }
        }
        do {
            try context.save()
            vm.updateBooks(vm.books)
            message = added.isEmpty ? "没有需要更新的收藏" : "已为 \(added.count) 条收藏添加标签"
        } catch {
            for (note, tag, date) in added {
                note.tags.removeAll { $0.id == tag.id }
                note.updatedAt = date
            }
            message = "标签保存失败：" + error.localizedDescription
        }
    }

    @MainActor func store(_ turn: AssistantTurn, note: ReadingNote, asCard: Bool, context: ModelContext, vm: AppViewModel) {
        guard !note.isInTrash, turn.sources.contains(note.id) else { return }
        let previous = (note.userNote, note.updatedAt)
        var card: WritingCard?
        if asCard {
            let result = WritingCard(noteID: note.id, bookTitle: note.book?.title, highlight: note.highlight,
                                     coreIdea: turn.answer, scenarios: ["AI 阅读助手"], quote: note.highlight,
                                     extensions: [turn.question], counter: "", example: "")
            context.insert(result)
            card = result
        } else {
            note.userNote = [note.userNote ?? "", "AI · " + turn.answer].filter { !$0.isEmpty }.joined(separator: "\n\n")
            note.updatedAt = Date()
        }
        do {
            try context.save()
            vm.updateBooks(vm.books)
            message = asCard ? "已保存到写作素材" : "已追加到想法"
        } catch {
            if let card { context.delete(card) }
            else { (note.userNote, note.updatedAt) = previous }
            message = error.localizedDescription
        }
    }
}
