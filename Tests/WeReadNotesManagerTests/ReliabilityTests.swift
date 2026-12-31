import SwiftData
import XCTest
@testable import WeReadNotesManager

@MainActor
final class ReliabilityTests: XCTestCase {
    func database() throws -> ModelContainer {
        try ModelContainer(for: LibraryStore.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    }

    func testCaptureFailureAndManualBook() async throws {
        let db = try database()
        let context = db.mainContext
        let book = Book(title: "手建")
        context.insert(book)
        try context.save()
        XCTAssertThrowsError(try NotebookEdits.capture(book: book, newTitle: "", highlight: "失败", thought: "", chapter: "", context: context) {
            throw CocoaError(.fileWriteOutOfSpace)
        })
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingNote>()), 0)
        _ = try NotebookEdits.capture(book: book, newTitle: "", highlight: "旧词", thought: "", chapter: "", context: context) { try context.save() }
        let vm = AppViewModel()
        vm.updateBooks([book] + SampleData.createSampleBooks())
        XCTAssertEqual(vm.filteredBooks(filterLowNoteBooks: true, minNotesPerBook: 5).map(\.id), [book.id])
        XCTAssertEqual(vm.libraryStats.noteCount, 1)
        XCTAssertEqual(vm.allNotes.count, 1)
        func results(_ key: String) -> Int {
            vm.searchNotes(query: key, bookID: nil, chapter: "全部", onlyThoughts: false, onlyFavorites: false).count
        }
        XCTAssertEqual(results("旧词"), 1)
        vm.allNotes.first?.highlight = "新词"
        vm.noteChanged()
        XCTAssertEqual(results("新词"), 1)
        XCTAssertEqual(results("旧词"), 0)
    }

    func testCacheReleasesOldVersions() {
        var calls = 0
        let cache = SmartCache<Int, Int>()
        for key in [1,1,2,1] { _ = cache.get(key) { calls += 1; return key } }
        XCTAssertEqual(calls, 3)
    }

    func testConcurrentHistory() async throws {
        let db = try database()
        let a = ReadingAssistant(), b = ReadingAssistant()
        a.load(context: db.mainContext)
        b.load(context: db.mainContext)
        a.changeHistory([a.thread], context: db.mainContext)
        b.changeHistory([b.thread], context: db.mainContext)
        XCTAssertEqual(AssistantLibrary.load(db.mainContext).count, 2)
        a.forget(a.thread.id, context: db.mainContext)
        XCTAssertEqual(AssistantLibrary.load(db.mainContext).map(\.id), [b.thread.id])
    }

    func testWritingSourceFrozen() async throws {
        let db = try database()
        let book = Book(title: "甲")
        db.mainContext.insert(book)
        let note = ReadingNote(book: book, highlight: "原文")
        db.mainContext.insert(note)
        let doc = WritingDocument(topic: "示例", body: "正文", sources: [try XCTUnwrap(BookPassage(note))])
        note.highlight = "编辑后"
        try doc.saveAsNote(context: db.mainContext)
        XCTAssertTrue(doc.markdown.contains("原文"))
        XCTAssertFalse(doc.markdown.contains("编辑后"))
        XCTAssertEqual(book.activeNotes.count, 1)
        XCTAssertEqual(try db.mainContext.fetchCount(FetchDescriptor<Book>()), 2)
    }

    func testCloudReviewDoesNotReplaceThought() async throws {
        let db = try database()
        let local = ReadingNote(highlight: "相同原文", userNote: "本机新批注")
        let book = Book(title: "书", notes: [local])
        db.mainContext.insert(book)
        try db.mainContext.save()
        let remote = ReadingNote(id: local.id, highlight: local.highlight, userNote: "另一台批注",
                                 updatedAt: .now.addingTimeInterval(30), reviewCount: 4, lastReviewedAt: .now)
        let snapshot = LibraryCloudSnapshot(books: [Book(title: "书", notes: [remote])])
        let actor = CloudSnapshotImportActor(modelContainer: db)
        _ = try await actor.merge(snapshot)
        _ = try await actor.merge(snapshot)
        let context = ModelContext(db)
        let result = try XCTUnwrap(context.fetch(FetchDescriptor<ReadingNote>()).first)
        XCTAssertEqual(result.reviewCount, 4)
        XCTAssertEqual(result.userNote?.components(separatedBy: "\n\n").sorted(), ["本机新批注", "另一台批注"].sorted())
    }
}
