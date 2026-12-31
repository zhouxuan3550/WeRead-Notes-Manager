import XCTest
import SwiftData
@testable import WeReadNotesManager

@MainActor
final class IncrementalImportTests: XCTestCase {
    private func store() throws -> ModelContainer {
        try ModelContainer(for: Book.self, ReadingNote.self, ImportRecord.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func item(_ text: String, id: String = "bookmark:42", thought: String? = nil) -> ImportedNote {
        ImportedNote(bookTitle: "书", author: nil, chapter: "章", highlight: text, userNote: thought,
                     location: "1-3", createdAt: nil, source: "weread_skill", sourceID: id,
                     sourceURL: "weread://reading?bId=7",
                     noteKind: thought == nil ? "highlight" : "highlight_thought")
    }

    private func sync(_ note: ImportedNote, _ db: ModelContainer) async throws -> PersistedImportSummary {
        try await NoteImportActor(modelContainer: db).persist(
            ImportResult(books: [], notes: [note], failures: []),
            fileName: "同步", fileType: "api", sourceName: note.source
        )
    }

    func testABBAndLocalEdits() async throws {
        let db = try store()
        let a = try await sync(item("A"), db)
        XCTAssertEqual(a.notesCreated, 1)
        let context = ModelContext(db)
        let original = try XCTUnwrap(context.fetch(FetchDescriptor<ReadingNote>()).first)
        original.isFavorite = true
        original.reviewCount = 3
        original.intervalDays = 9
        original.updatedAt = Date().addingTimeInterval(1)
        try context.save()

        let b = try await sync(item("B", thought: "想法"), db)
        XCTAssertEqual(b.notesUpdated, 1)
        XCTAssertEqual(b.notesCreated, 0)
        XCTAssertEqual(b.duplicatesSkipped, 0)
        let again = try await sync(item("B", thought: "想法"), db)
        XCTAssertEqual(again.duplicatesSkipped, 1)
        XCTAssertEqual(again.notesUpdated, 0)
        let fresh = ModelContext(db)
        let notes = try fresh.fetch(FetchDescriptor<ReadingNote>())
        XCTAssertEqual(notes.count, 1)
        let saved = try XCTUnwrap(notes.first)
        XCTAssertEqual(saved.id, original.id)
        XCTAssertEqual(saved.highlight, "B")
        XCTAssertEqual(saved.userNote, "想法")
        XCTAssertTrue(saved.isFavorite)
        XCTAssertEqual(saved.reviewCount, 3)
        XCTAssertEqual(saved.intervalDays, 9)
        saved.userNote = "本地"
        try fresh.save()
        let conflict = try await sync(item("C"), db)
        XCTAssertEqual(conflict.notesUpdated, 0)
        XCTAssertTrue(conflict.message.contains("本地编辑"))
        let check = ModelContext(db)
        XCTAssertEqual(try check.fetch(FetchDescriptor<ReadingNote>()).first?.userNote, "本地")
    }

    func testBookmarkThoughtAndLegacyMerged() async throws {
        let mark = item("A")
        let review = item("A", id: "review:12", thought: "新想法")
        let merged = try XCTUnwrap(WeReadAPIService(apiKey: "").merge(
            bookmarkNotes: [mark], reviewNotes: [review]
        ).first)
        XCTAssertEqual(merged.sourceID, mark.sourceID)
        for id in ["merged:7:1-3", "bookmark:42"] {
            let db = try store()
            let book = Book(title: "书")
            db.mainContext.insert(book)
            let old = ReadingNote(book: book, highlight: "A", location: "1-3",
                                  source: mark.source, sourceID: id, sourceHash: "旧身份")
            book.notes.append(old)
            try db.mainContext.save()
            let result = try await sync(merged, db)
            XCTAssertEqual(result.notesUpdated, 1)
            let again = try await sync(merged, db)
            XCTAssertEqual(again.duplicatesSkipped, 1)
            let check = ModelContext(db)
            let notes = try check.fetch(FetchDescriptor<ReadingNote>())
            XCTAssertEqual(notes.count, 1)
            XCTAssertEqual(notes.first?.userNote, "新想法")
            XCTAssertEqual(notes.first?.sourceHash, "旧身份")
        }
    }

    func testLegacyInputAndDeletedNote() async throws {
        let db = try store()
        _ = try await sync(item("A"), db)
        let legacy = item("A", id: "merged:7:1-3", thought: "补写")
        let result = try await sync(legacy, db)
        XCTAssertEqual(result.notesUpdated, 1)
        let other = try await sync(item("A", id: "merged:8:1-3", thought: "另一本"), db)
        XCTAssertEqual(other.notesCreated, 1)
        let context = ModelContext(db)
        let note = try XCTUnwrap(context.fetch(FetchDescriptor<ReadingNote>()).first { $0.sourceID == "bookmark:42" })
        XCTAssertEqual(note.userNote, "补写")
        note.isDeleted = true
        try context.save()
        let deleted = try await sync(item("B"), db)
        XCTAssertEqual(deleted.notesCreated, 0)
        XCTAssertEqual(deleted.notesUpdated, 0)
        let check = ModelContext(db)
        let notes = try check.fetch(FetchDescriptor<ReadingNote>())
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes.first(where: \.isDeleted)?.highlight, "A")
    }

    func testJSONShapesAndFileUpdates() throws {
        let db = try store()
        let service = ImportService(modelContext: db.mainContext)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = #"{"id":"1","bookTitle":"书","highlight":"A"}"#
        let b = #"{"id":"1","bookTitle":"书","highlight":"B"}"#
        func read(_ json: String) throws -> ImportRecord {
            try Data(json.utf8).write(to: url)
            return try service.importFile(url).record
        }
        XCTAssertEqual(try read(a).notesCreated, 1)
        XCTAssertEqual(try read("[\(b)]").notesUpdated, 1)
        XCTAssertEqual(try read("{\"notes\":[\(b)]}").duplicatesSkipped, 1)
        XCTAssertEqual(try read("{}").failedCount, 1)
        XCTAssertEqual(try read(#"{"notes":[]}"#).failedCount, 0)
    }
}
