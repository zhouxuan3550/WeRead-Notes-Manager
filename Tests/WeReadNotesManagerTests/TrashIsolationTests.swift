import CoreSpotlight
import SwiftData
import XCTest
@testable import WeReadNotesManager

@MainActor
final class TrashIsolationTests: XCTestCase {
    private func fixture() -> (Book, ReadingNote, ReadingNote) {
        let book = Book(title: "测试书")
        let kept = ReadingNote(book: book, chapter: "正文", highlight: "算法 保留", isFavorite: true)
        let trash = ReadingNote(book: book, chapter: "隐藏章节", highlight: "算法 隐藏摘录",
                                userNote: "隐藏想法", isFavorite: true, sourceURL: "test://hidden")
        trash.isDeleted = true
        book.notes = [trash, kept]
        return (book, kept, trash)
    }

    func testExportAndExternalSync() async throws {
        let (book, _, trash) = fixture()
        let container = try ModelContainer(for: Book.self, ReadingNote.self, Tag.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        trash.isDeleted = false
        context.insert(book)
        try context.save()
        trash.isDeleted = true
        trash.deletedAt = Date()
        try context.save()
        XCTAssertTrue(trash.isInTrash)
        let reader = ModelContext(container)
        let reloaded = try reader.fetch(FetchDescriptor<ReadingNote>())
        XCTAssertEqual(reloaded.filter(\.isInTrash).map(\.id), [trash.id])
        let service = ExportService(modelContext: context)
        let markdown = MarkdownExporter()
        var outputs = [
            service.exportAll(), service.exportFavorites(), service.exportUnreviewed(),
            service.exportBook(book), service.exportNotes(book.notes),
            markdown.exportObsidianNotes(book.notes),
            ObsidianExporter.export(notes: book.notes, book: book),
            AnkiExporter.exportToCSV(notes: book.notes)
        ]
        outputs += ExternalSyncService.Destination.allCases.map { ExternalSyncService.export(book: book, to: $0) }
        for format in [ExportFormat.markdown, .obsidian, .anki] {
            let package = try ExportDocumentBuilder(notes: book.notes, format: format, template: .custom,
                                                    customTemplate: "{{quote}} {{thought}}", baseFilename: "test").build()
            outputs.append(String(decoding: package.data, as: UTF8.self))
        }
        for output in outputs {
            XCTAssertTrue(output.contains("保留"), output)
            XCTAssertFalse(output.contains("隐藏") || output.contains("test://hidden") || output.contains(trash.id.uuidString), output)
        }
        XCTAssertTrue(markdown.exportObsidianNotes(book.notes).contains("notes: 1"))
        XCTAssertTrue(ObsidianExporter.export(notes: book.notes, book: book).contains("笔记数：1"))
        XCTAssertTrue(NotionExporter.exportBook(book).contains("**笔记数**：1"))
        XCTAssertTrue(NotionExporter.exportNote(trash).isEmpty)
        XCTAssertTrue(NotionExporter.notionPageJSON(trash).isEmpty)
        XCTAssertTrue(ObsidianExporter.exportNote(trash).isEmpty)
        XCTAssertNil(AnkiExporter.export(note: trash))
        XCTAssertEqual(AnkiExporter.exportToCSV(notes: book.notes).split(separator: "\n").count, 3)
        trash.isDeleted = false
        trash.deletedAt = nil
        try context.save()
        XCTAssertTrue(service.exportBook(book).contains("隐藏摘录"))
        XCTAssertTrue(service.exportFavorites().contains("隐藏摘录"))
    }

    func testReportsAndRestore() async {
        let (book, kept, trash) = fixture()
        XCTAssertEqual(book.activeNotes.map(\.id), [kept.id])
        let report = ReadingInsightService.bookReport(for: book)
        XCTAssertEqual(report.noteCount, 1)
        XCTAssertEqual(report.thoughtCount, 0)
        XCTAssertEqual(report.favoriteCount, 1)
        XCTAssertEqual(report.featuredNotes.map(\.id), [kept.id])
        XCTAssertEqual(report.topChapters.map(\.title), ["正文"])
        XCTAssertTrue(report.themes.isEmpty)
        XCTAssertTrue(ReadingInsightService.themeClusters(fromNotes: book.notes).isEmpty)
        kept.isDeleted = true
        XCTAssertTrue(book.activeNotes.isEmpty)
        XCTAssertTrue(MarkdownExporter().exportAllBooks([book]).isEmpty)
        XCTAssertTrue(ReadingInsightService.bookReport(for: book).featuredNotes.isEmpty)
        kept.isDeleted = false
        trash.isDeleted = false
        XCTAssertEqual(book.activeNotes.count, 2)
        XCTAssertTrue(ReadingInsightService.themeClusters(from: [book]).contains { $0.title == "算法" })
        XCTAssertTrue(MarkdownExporter().exportAllBooks([book]).contains("隐藏摘录"))
    }

    func testSpotlightRebuildAndIncrementalRemoval() async {
        let (book, kept, trash) = fixture()
        let index = TestIndex()
        trash.isDeleted = false
        await SpotlightService.indexAll(books: [book], index: index)
        XCTAssertEqual(index.ids.count, 2)
        trash.isDeleted = true
        await SpotlightService.indexAll(books: [book], index: index)
        XCTAssertEqual(index.ids, ["wrm-note-\(kept.id.uuidString)"])
        kept.isDeleted = true
        await SpotlightService.index(note: kept, index: index)
        XCTAssertTrue(index.ids.isEmpty)
        kept.isDeleted = false
        await SpotlightService.index(note: kept, index: index)
        XCTAssertEqual(index.ids.count, 1)
        await SpotlightService.indexAll(books: [], index: index)
        XCTAssertTrue(index.ids.isEmpty)
    }
}

private final class TestIndex: NoteSearchIndex {
    var ids: Set<String> = []

    func indexSearchableItems(_ items: [CSSearchableItem]) async throws {
        ids.formUnion(items.map(\.uniqueIdentifier))
    }

    func deleteSearchableItems(withDomainIdentifiers domains: [String]) async throws {
        if domains == [SpotlightService.domain] { ids.removeAll() }
    }

    func deleteSearchableItems(withIdentifiers identifiers: [String]) async throws {
        ids.subtract(identifiers)
    }
}
