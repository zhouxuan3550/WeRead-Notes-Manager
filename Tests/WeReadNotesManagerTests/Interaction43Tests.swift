import SwiftData
import XCTest
@testable import WeReadNotesManager

final class Interaction43Tests: XCTestCase {
    func testPersonalMaterialRequiresOptInAndKeepsReferenceNumbers() throws {
        let notes = [
            ReadingNote(highlight: "私密书评", noteKind: "review"),
            ReadingNote(highlight: "公开原文", userNote: "我的批注"),
            ReadingNote(highlight: "私人草稿", source: "ai-writing-draft"),
            ReadingNote(highlight: "纯想法", userNote: "纯想法"),
            ReadingNote(highlight: "", userNote: "无划线")
        ]
        var draft = WritingDocument()
        draft.sources = notes.compactMap(BookPassage.init)
        let limited = draft.materials(includeThoughts: false)
        XCTAssertTrue(limited.contains("[笔记 2]"))
        XCTAssertTrue(limited.contains("公开原文"))
        let batch = try AINoteContext.build(notes, includeThoughts: false)
        for secret in ["私密书评", "我的批注", "私人草稿", "纯想法", "无划线"] {
            XCTAssertFalse(limited.contains(secret))
            XCTAssertFalse(batch.contains(secret))
            XCTAssertTrue(draft.materials(includeThoughts: true).contains(secret))
        }
        XCTAssertThrowsError(try AINoteContext.build([notes[0]], includeThoughts: false))
    }

    func testFollowReconcilesAfterStreamingWithoutMovingPinnedScope() {
        let ai = ReadingAssistant()
        let first = ReadingNote(highlight: "甲"), second = ReadingNote(highlight: "乙")
        ai.start(notes: [first], question: "问题")
        ai.busy = true
        ai.follow(second)
        XCTAssertEqual(ai.thread.scope, [first.id])
        ai.busy = false
        ai.follow(second)
        XCTAssertEqual(ai.thread.scope, [second.id])
        XCTAssertEqual(ai.input, "问题")
        ai.mode = .pinned
        ai.follow(first)
        XCTAssertEqual(ai.thread.scope, [second.id])
    }

    @MainActor func testDetailUsesChapterAndPositionOrder() async {
        let notes = [
            ReadingNote(chapter: "第十一章", highlight: "三"),
            ReadingNote(chapter: "第二章", highlight: "二", location: "10"),
            ReadingNote(chapter: "第二章", highlight: "一", location: "2"),
            ReadingNote(highlight: "四")
        ]
        XCTAssertEqual(BookNotesView.groupedNotes(notes).flatMap(\.notes).map(\.highlight), ["一","二","三","四"])
    }

    @MainActor func testAddBookAndNoteInTemporaryLibrary() async throws {
        let container = try ModelContainer(for: LibraryStore.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let vm = AppViewModel()
        XCTAssertTrue(vm.addBook(title: "测试书籍", author: nil, context: context))
        let book = try XCTUnwrap(context.fetch(FetchDescriptor<Book>()).first)
        XCTAssertTrue(vm.addNote(to: book, highlight: "测试", userNote: nil, chapter: nil, location: nil, context: context))
        XCTAssertEqual(book.notes.count, 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingNote>()), 1)
        XCTAssertFalse(context.hasChanges)
    }
}
