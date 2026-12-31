import XCTest
import SwiftData
@testable import WeReadNotesManager

final class LibraryStoreTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    @MainActor
    func testLiveWALAndRestore() async throws {
        let root = try temporaryFolder()
        let store = root.appendingPathComponent("test.store")
        let backup = root.appendingPathComponent("verified.sqlite")
        let recovery = root.appendingPathComponent("recovery")
        try autoreleasepool {
            let container = try LibraryStore.open(store)
            let book = Book(title: "Test")
            container.mainContext.insert(book)
            for i in 0..<12 {
                container.mainContext.insert(ReadingNote(book: book, highlight: "record-\(i)", userNote: "memo"))
            }
            let source = try AutoBackupService.prepare(container)
            try SQLiteSnapshot.save(from: source, to: backup)
            container.mainContext.insert(ReadingNote(book: book, highlight: "later"))
            try container.mainContext.save()
            XCTAssertEqual(try LibraryStore.stage(backup, for: store), 12)
            XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), 13)
        }
        var notices: [String] = []
        let restored = try LibraryStore.start(at: store, recoveryFolder: recovery) { notices.append($0) }
        XCTAssertEqual(notices.count, 1)
        let notes = try restored.mainContext.fetch(FetchDescriptor<ReadingNote>())
        XCTAssertEqual(Set(notes.map(\.highlight)), Set((0..<12).map { "record-\($0)" }))
        XCTAssertTrue(notes.allSatisfy { $0.book?.title == "Test" && $0.userNote == "memo" })
        let previous = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: recovery, includingPropertiesForKeys: nil).first)
        let old = try LibraryStore.open(previous)
        XCTAssertEqual(try old.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), 13)
    }

    @MainActor
    func testNoRecoverySpaceKeepsOriginal() async throws {
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("library.store")
        let backup = folder.appendingPathComponent("snapshot.sqlite")
        try autoreleasepool {
            let container = try LibraryStore.open(url)
            container.mainContext.insert(ReadingNote(highlight: "before"))
            try container.mainContext.save()
            try SQLiteSnapshot.save(from: url, to: backup)
            _ = try LibraryStore.stage(backup, for: url)
            container.mainContext.insert(ReadingNote(highlight: "after"))
            try container.mainContext.save()
        }
        let blocked = folder.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        var message = ""
        let reopened = try LibraryStore.start(at: url, recoveryFolder: blocked) { message = $0 }
        XCTAssertTrue(message.contains("失败"))
        XCTAssertEqual(try reopened.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), 2)
    }

    @MainActor
    func testBadInputsDoNotReplaceOriginal() async throws {
        let root = try temporaryFolder()
        let store = root.appendingPathComponent("test.store")
        let bad = root.appendingPathComponent("invalid.sqlite")
        try Data("not a database".utf8).write(to: bad)
        let container = try LibraryStore.open(store)
        container.mainContext.insert(ReadingNote(highlight: "original"))
        try container.mainContext.save()
        XCTAssertThrowsError(try LibraryStore.stage(bad, for: store))
        XCTAssertThrowsError(try LibraryStore.stage(store, for: store))
        XCTAssertThrowsError(try SQLiteSnapshot.save(from: bad, to: store))
        let empty = root.appendingPathComponent("empty.store")
        let blank = try LibraryStore.open(empty)
        XCTAssertThrowsError(try LibraryStore.stage(empty, for: store))
        XCTAssertEqual(try blank.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), 0)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<ReadingNote>()).first?.highlight, "original")
    }
}
