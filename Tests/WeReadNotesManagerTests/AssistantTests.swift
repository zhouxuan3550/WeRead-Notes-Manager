import XCTest
import SwiftData
import AppKit
@testable import WeReadNotesManager

final class AssistantTests: XCTestCase {
    @MainActor
    private func setupLibrary() throws -> (ModelContainer, AppViewModel, ReadingNote) {
        let container = try ModelContainer(for: LibraryStore.schema,
                                           configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let book = Book(title: "时间与选择")
        let note = ReadingNote(highlight: "规划休息有助于缓解不安。", userNote: "散步后更专注。")
        container.mainContext.insert(book)
        book.notes.append(note)
        try container.mainContext.save()
        let vm = AppViewModel()
        vm.updateBooks([book])
        return (container, vm, note)
    }

    @MainActor
    private func waitForAnswer(_ ai: ReadingAssistant) async throws {
        for _ in 0..<300 where ai.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(ai.busy)
    }

    @MainActor
    func testConversationCacheRegenerationHistoryAndSaving() async throws {
        let (container, vm, note) = try setupLibrary()
        let ai = vm.assistant
        let context = container.mainContext
        vm.selectedNote = note
        ai.toggle(vm)
        XCTAssertEqual(ai.thread.scope, [note.id])
        ai.input = "如何休息？"
        ai.send(vm, context: context) { prompt in
            XCTAssertTrue(prompt.contains("散步后更专注"))
            return AsyncThrowingStream { $0.yield("安排"); $0.yield("休息 [1] [1] [9] [0]"); $0.finish() }
        }
        try await waitForAnswer(ai)
        let answer = try XCTUnwrap(ai.thread.turns.first)
        XCTAssertEqual(answer.references, [1])
        ai.start(notes: [note], question: answer.question)
        ai.send(vm, context: context) { _ in XCTFail("缓存未命中"); return .init { $0.finish() } }
        try await waitForAnswer(ai)
        XCTAssertEqual(ai.thread.turns.first?.answer, answer.answer)
        ai.input = "还有呢？"
        ai.send(vm, context: context) { text in
            XCTAssertTrue(text.contains(answer.answer))
            return .init { $0.yield("第二轮"); $0.finish() }
        }
        try await waitForAnswer(ai)
        ai.send(vm, context: context, regenerate: true) { text in
            XCTAssertFalse(text.contains("第二轮"))
            return .init { $0.yield("第二轮修订"); $0.finish() }
        }
        try await waitForAnswer(ai)
        XCTAssertEqual(ai.thread.turns.count, 2)
        ai.pin(ai.thread, context: context)
        let restored = ReadingAssistant()
        restored.load(context: context)
        XCTAssertEqual(restored.history.first?.turns.last?.answer, "第二轮修订")
        XCTAssertEqual(restored.history.first?.pinned, true)
        ai.store(answer, note: note, asCard: false, context: context, vm: vm)
        XCTAssertTrue(note.userNote?.hasPrefix("散步后更专注。") == true)
        XCTAssertTrue(note.userNote?.contains(answer.answer) == true)
        ai.store(answer, note: note, asCard: true, context: context, vm: vm)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WritingCard>()).first?.coreIdea, answer.answer)
        note.deletedAt = .now
        vm.updateBooks(vm.books)
        XCTAssertFalse(ai.thread.available(in: Set(vm.activeNoteMap.keys)))
        ai.input = "继续"
        ai.send(vm, context: context) { _ in XCTFail("不应发送已删除的书摘"); return .init { $0.finish() } }
        try await waitForAnswer(ai)
        XCTAssertNotNil(ai.message)
        ai.forget(nil, context: context)
        XCTAssertTrue(AssistantLibrary.load(context).isEmpty)
    }

    @MainActor
    func testStopAndErrorRetainDraftNoPartialHistory() async throws {
        let (container, vm, note) = try setupLibrary()
        let ai = vm.assistant
        ai.start(.quiz, notes: [note])
        ai.send(vm, context: container.mainContext) { prompt in
            XCTAssertFalse(prompt.contains("散步后更专注"))
            return .init { $0.yield("未完成") }
        }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(ai.streaming, "未完成")
        ai.stop()
        ai.send(vm, context: container.mainContext) { _ in
            .init { $0.finish(throwing: AIChatServiceError.requestFailed("测试断线")) }
        }
        try await waitForAnswer(ai)
        XCTAssertTrue(ai.history.isEmpty)
        XCTAssertTrue(ai.streaming.isEmpty)
        XCTAssertEqual(ai.input, ReadingAction.quiz.instruction)
        XCTAssertTrue(ai.message?.contains("测试断线") == true)
    }

    @MainActor
    func testSearchFallbackAndPrivacy() async throws {
        let (container, _, note) = try setupLibrary()
        defer { withExtendedLifetime(container) {} }
        let trash = ReadingNote(highlight: "焦虑")
        trash.deletedAt = .now
        let other = ReadingNote(highlight: "现代建筑")
        let rows = [note, trash, other].compactMap(BookPassage.init)
        XCTAssertEqual(rows.count, 2)
        let ranker = LibrarySearch(useVectors: false)
        let hits = try await ranker.rank(rows, query: "我以前有哪些关于焦虑的笔记", limit: 5)
        XCTAssertEqual(hits.map(\.id), [note.id])
        let empty = try await ranker.rank(rows, query: "外星探测", limit: 5)
        XCTAssertTrue(empty.isEmpty)
        let excluding = try await ranker.rank(rows, query: "不安", limit: 5, excluding: note.id)
        XCTAssertTrue(excluding.isEmpty)
        XCTAssertEqual(LibrarySearch.cosine([1, 0], [1, 0]), 1)
        XCTAssertEqual(LibrarySearch.cosine([0], [1]), 0)
        XCTAssertEqual(AssistantLibrary.daily([note, trash]).map(\.id), [note.id])
    }

    func testBudgetReservesOnceAndLocalCostsNothing() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(5.0, forKey: "ai.monthLimit")
        let meter = AIUsageMeter(suite: suite)
        do { _ = try await meter.reserve("1", provider: .openAI); XCTFail() } catch {}
        defaults.set(1.0, forKey: "ai.rate.openAI")
        let ticket = try await meter.reserve("2", provider: .openAI)
        do { _ = try await meter.reserve("3", provider: .openAI); XCTFail() } catch {}
        let local = try await meter.reserve("4", provider: .ollama)
        await meter.finish(local, output: "本机", reported: 30)
        await meter.finish(ticket, output: "测试", reported: 100)
        await meter.finish(ticket, output: "测试", reported: 100)
        XCTAssertEqual(defaults.integer(forKey: "ai.tokens." + ticket.month), 130)
        XCTAssertEqual(defaults.double(forKey: "ai.cost." + ticket.month), 0.1, accuracy: 0.0001)
        XCTAssertEqual(defaults.integer(forKey: "ai.calls." + ticket.month), 2)
    }

    @MainActor
    func testSelectionHandlesUTF16() async {
        _ = NSApplication.shared
        let view = SelectableExcerpt.ExcerptView()
        view.string = "𠮷：读书不急。"
        view.setSelectedRange((view.string as NSString).range(of: "读书"))
        var result = ""
        view.ask = { result = $0 }
        view.askAboutSelection()
        XCTAssertEqual(result, "读书")
    }

    @MainActor
    func testClassificationRequiresConfirmationAndValidFavorite() async throws {
        let (container, vm, note) = try setupLibrary()
        note.isFavorite = true
        let context = container.mainContext
        let ai = vm.assistant
        ai.start(.organize, notes: [note])
        ai.send(vm, context: context) { _ in
            .init { $0.yield("#休息 [1] [0] [7]\n#重复 [1]\n#越界 [2]"); $0.finish() }
        }
        try await waitForAnswer(ai)
        let result = try XCTUnwrap(ai.thread.turns.first)
        XCTAssertEqual(result.categories, ["休息": [note.id]])
        XCTAssertTrue(note.tags.isEmpty)
        note.isFavorite = false
        ai.applyCategories(result, context: context, vm: vm)
        XCTAssertTrue(note.tags.isEmpty)
        note.isFavorite = true
        ai.applyCategories(result, context: context, vm: vm)
        ai.applyCategories(result, context: context, vm: vm)
        XCTAssertEqual(note.tags.map(\.name), ["休息"])
    }

    @MainActor
    func testDebatePreservesChosenBooks() async throws {
        let (container, vm, note) = try setupLibrary()
        let other = Book(title: "第二本")
        container.mainContext.insert(other)
        let second = ReadingNote(highlight: "专注当下。")
        other.notes.append(second)
        try container.mainContext.save()
        vm.updateBooks(vm.books + [other])
        let ai = vm.assistant
        ai.start(.debate, notes: [note, second])
        ai.send(vm, context: container.mainContext) { prompt in
            XCTAssertTrue(prompt.contains("专注当下"))
            XCTAssertTrue(prompt.contains("规划休息"))
            return .init { $0.yield("对比 [1] [2]"); $0.finish() }
        }
        try await waitForAnswer(ai)
        XCTAssertEqual(ai.thread.turns.first?.sources, [note.id, second.id])
    }

    func testLocalOllama() async throws {
        guard ProcessInfo.processInfo.environment["SLOTH_OLLAMA_TEST"] == "1" else { throw XCTSkip("仅本机集成测试启用") }
        let service = AIChatService(provider: .ollama, apiKey: "", model: "gemma4:31b")
        var answer = ""
        for try await part in service.askStream(input: "示例材料：[1] 小明在周三去图书馆。请问小明周几去图书馆？仅回复星期几并标注[1]。") {
            answer += part
        }
        XCTAssertTrue(answer.contains("三"), answer)
        print("[AI3] 本机流式回答：" + String(answer.prefix(70)))
    }
}
