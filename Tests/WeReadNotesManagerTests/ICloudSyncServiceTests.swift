import XCTest
import SwiftData
@testable import WeReadNotesManager

@MainActor
final class ICloudSyncServiceTests: XCTestCase {
    private typealias Sync = ICloudSyncService
    private let suite = UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    private lazy var file = folder.appendingPathComponent("library-snapshot.json")

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    private func upload(_ books: [Book], _ mode: Sync.UploadMode = .automatic) throws {
        _ = try Sync.upload(books: books, mode: mode, to: file, defaults: defaults)
    }

    private func container() throws -> ModelContainer {
        try ModelContainer(for: Book.self, ReadingNote.self, Tag.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    func testAutomaticRejectsSamplesEmptyStaleAndDivergedLibrary() async throws {
        let samples = SampleData.createSampleBooks()
        XCTAssertThrowsError(try upload(samples))
        XCTAssertThrowsError(try upload([]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let note = ReadingNote(highlight: "真实笔记")
        let book = Book(title: "测试", notes: [note])
        try upload(samples + [book])
        note.updatedAt.addTimeInterval(5)
        try upload([book])
        let prior = try Data(contentsOf: file)
        XCTAssertFalse(String(decoding: prior, as: UTF8.self).contains("sample-hash"))
        try upload([book])
        XCTAssertEqual(try Data(contentsOf: file), prior)
        note.highlight = "同时间戳的不同内容"
        XCTAssertThrowsError(try upload([book]))
        note.updatedAt.addTimeInterval(-10)
        XCTAssertThrowsError(try upload([book]))
        XCTAssertThrowsError(try upload([Book(title: "另一台设备", notes: [ReadingNote(highlight: "新内容")])]))
        XCTAssertEqual(try Data(contentsOf: file), prior)
        note.updatedAt.addTimeInterval(30)
        try (prior + Data(" ".utf8)).write(to: file)
        XCTAssertThrowsError(try upload([book]))
        XCTAssertEqual(try Data(contentsOf: file), prior + Data(" ".utf8))
        XCTAssertNil(defaults.object(forKey: "iCloudSnapshotSyncEnabled"))
    }

    func testCrossDeviceIdentityMustBeUnique() async throws {
        let store = try container()
        let local = ReadingNote(highlight: "旧版", sourceHash: "same")
        let localBook = Book(title: "同一本书", notes: [local])
        store.mainContext.insert(localBook)
        try store.mainContext.save()
        let remote = ReadingNote(highlight: "新版", updatedAt: Date().addingTimeInterval(30), sourceHash: "same")
        let remoteBook = Book(title: "同一本书", notes: [remote])
        try upload([remoteBook])
        let result = try await Sync.download(container: store, from: file, defaults: defaults)
        XCTAssertEqual(result.notesUpdated, 1)
        let books = try ModelContext(store).fetch(FetchDescriptor<Book>())
        let merged = try XCTUnwrap(books.first?.notes.first)
        XCTAssertEqual(merged.id, local.id)
        XCTAssertEqual(merged.highlight, "新版")
        XCTAssertNoThrow(try upload(books))
        let snapshot = LibraryCloudSnapshot(books: [remoteBook])
        merged.highlight = "同时间戳冲突"
        XCTAssertFalse(LibraryCloudSnapshot(books: books).covers(snapshot))
        merged.updatedAt.addTimeInterval(1)
        XCTAssertTrue(LibraryCloudSnapshot(books: books).covers(snapshot))
        let duplicate = ReadingNote(highlight: "其他笔记", sourceHash: "same")
        XCTAssertFalse(LibraryCloudSnapshot(books: books + [Book(title: "其他", notes: [duplicate])]).covers(snapshot))
    }

    func testConfirmationBindsExactFileAndBacksItUp() async throws {
        let books = [Book(title: "测试", notes: [ReadingNote(highlight: "内容")])]
        let original = Data("旧文件".utf8)
        try original.write(to: file)
        do {
            try upload(books, .manual)
            XCTFail("不能直接覆盖")
        } catch Sync.SyncError.confirmationRequired(let revision) {
            try Data("其他设备".utf8).write(to: file)
            XCTAssertThrowsError(try upload(books, .confirmed(revision)))
            try original.write(to: file)
            try upload(books, .confirmed(revision))
        }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let backup = try XCTUnwrap(files.first { $0.lastPathComponent.contains("backup") })
        XCTAssertEqual(try Data(contentsOf: backup), original)
        XCTAssertNotEqual(try Data(contentsOf: file), original)
    }

    func testRoundTripTagsSourceReviewAndEmptyHashes() async throws {
        let tag = Tag(name: "读 书", colorHex: "#113355")
        let note = ReadingNote(highlight: "甲", source: "weread", sourceID: "123", tags: [tag])
        note.intervalDays = 12
        let other = ReadingNote(highlight: "乙", tags: [tag])
        let book = Book(title: "测试", notes: [note, other])
        try upload([book])
        let store = try container()
        let first = try await Sync.download(container: store, from: file, defaults: defaults)
        XCTAssertEqual(first.notesCreated, 2)
        note.updatedAt.addTimeInterval(0.2)
        note.sourceID = "456"
        try upload([book])
        let second = try await Sync.download(container: store, from: file, defaults: defaults)
        XCTAssertEqual(second.notesCreated, 0)
        XCTAssertEqual(second.notesUpdated, 1)
        let notes = try store.mainContext.fetch(FetchDescriptor<ReadingNote>())
        XCTAssertEqual(notes.count, 2)
        let restored = try XCTUnwrap(notes.first { $0.id == note.id })
        XCTAssertEqual(restored.sourceID, "456")
        XCTAssertEqual(restored.intervalDays, 12)
        XCTAssertEqual(restored.book?.notes.count, 2)
        XCTAssertEqual(restored.tags.first?.colorHex, "#113355")
        XCTAssertEqual(try store.mainContext.fetch(FetchDescriptor<Tag>()).count, 1)
        XCTAssertEqual(restored.tags.first?.notes.count, 2)
    }

    func testLegacyWithoutTagsKeepsLocalTagsAndRejectsUnknownVersion() async throws {
        let store = try container()
        let note = ReadingNote(highlight: "原文", sourceHash: "abc", tags: [Tag(name: "保留")])
        store.mainContext.insert(note)
        try store.mainContext.save()
        let remote = ReadingNote(highlight: "新版", updatedAt: Date().addingTimeInterval(60), sourceHash: "abc")
        let legacy = LibraryCloudSnapshot(version: 1, books: [CloudBook(book: Book(title: "测试", notes: [remote]))])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(legacy)) as? [String: Any])
        var books = try XCTUnwrap(json["books"] as? [[String: Any]])
        var notes = try XCTUnwrap(books[0]["notes"] as? [[String: Any]])
        notes[0]["tags"] = nil
        books[0]["notes"] = notes
        json["books"] = books
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let result = try await Sync.download(container: store, from: file, defaults: defaults)
        XCTAssertEqual(result.notesUpdated, 1)
        let context = ModelContext(store)
        let restored = try XCTUnwrap(context.fetch(FetchDescriptor<ReadingNote>()).first)
        XCTAssertEqual(restored.highlight, "新版")
        XCTAssertEqual(restored.tags.first?.name, "保留")
        try Data(#"{"version":99}"#.utf8).write(to: file)
        do {
            _ = try await Sync.download(container: store, from: file, defaults: defaults)
            XCTFail("未知版本不能合并")
        } catch Sync.SyncError.unsupported {}
    }
}
