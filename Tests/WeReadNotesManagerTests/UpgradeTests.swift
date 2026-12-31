import SwiftUI
import SwiftData
import XCTest
@testable import WeReadNotesManager

@MainActor final class UpgradeTests: XCTestCase {
    func testQueueRoundTrip() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { defaults.removePersistentDomain(forName:suite) }
        let notes = (0..<30).map { ReadingNote(highlight:"书摘\($0)") }
        notes[12].isFavorite = true
        let plan = DailyPlan(defaults:defaults)
        plan.prepare(notes)
        XCTAssertEqual(plan.remaining(notes).count,5)
        XCTAssertEqual(plan.remaining(notes).first?.id,notes[12].id)
        plan.visit(notes[12])
        plan.complete(notes[12].id,master:true)
        plan.skip(notes[13].id)
        plan.hide(notes[14].id)
        let copy = DailyPlan(defaults:defaults)
        copy.prepare(notes.reversed())
        XCTAssertEqual(plan.remaining(notes).map(\.id),copy.remaining(notes).map(\.id))
        XCTAssertEqual(copy.recent,[notes[12].id])
        XCTAssertEqual(copy.remaining(notes).count,4)
        copy.mode = .deep
        XCTAssertEqual(copy.remaining(notes).count,14)
        copy.mode = .free
        XCTAssertEqual(copy.remaining(notes).count,27)
        copy.prepare(notes,now:.now.addingTimeInterval(86400))
        XCTAssertEqual(copy.remaining(notes).count,28)
        XCTAssertTrue(copy.state.completed.isEmpty)
        copy.resetExclusions()
        copy.prepare(notes,now:.now.addingTimeInterval(86400))
        XCTAssertEqual(copy.remaining(notes).count,30)
        XCTAssertTrue(copy.remaining([]).isEmpty)
    }

    func testDraftRollbackAndConcurrentSave() async throws {
        let db = try ModelContainer(for: LibraryStore.schema, configurations:[ModelConfiguration(isStoredInMemoryOnly:true)])
        var draft = WritingDocument(topic:"同一主题",genre:"公众号",body:"初稿")
        try draft.persist(in:db.mainContext)
        var other = draft
        draft.checkpoint()
        draft.body = "新稿"
        try draft.persist(in:db.mainContext)
        other.body = "另一扇窗口"
        try other.persist(in:db.mainContext)
        XCTAssertNotEqual(draft.id,other.id)
        XCTAssertEqual(try db.mainContext.fetchCount(FetchDescriptor<AIGeneratedResult>()),2)
        draft.restore(try XCTUnwrap(draft.revisions.first))
        XCTAssertEqual(draft.body,"初稿")
        XCTAssertEqual(draft.revisions.last?.body,"新稿")
        let word = try ExportDocumentBuilder.word(draft.markdown)
        XCTAssertTrue(word.starts(with:[0x50,0x4b]))
    }

    func testSharePrivacy() async throws {
        let note = ReadingNote(highlight:"私人摘录",userNote:"私人批注",createdAt:.now,isFavorite:true)
        let stats = PeriodStats(notes:[note],date:.now,year:false)
        XCTAssertTrue(stats.excerpts(original:false,thoughts:false).isEmpty)
        XCTAssertFalse(stats.excerpts(original:true,thoughts:false).joined().contains("私人批注"))
        XCTAssertEqual(stats.favorites,1)
        XCTAssertEqual(stats.bars.reduce(0,+),1)
        let annual = PeriodStats(notes:[note],date:.now,year:true)
        XCTAssertEqual(annual.bars.count,12)
        let data = try XCTUnwrap(PeriodReport.png(stats))
        let image = try XCTUnwrap(NSBitmapImageRep(data:data))
        XCTAssertEqual(image.pixelsWide,1080)
        XCTAssertGreaterThan(image.pixelsHigh,image.pixelsWide)
        if let dir = ProcessInfo.processInfo.environment["SLOTH_PREVIEW_DIR"] {
            try data.write(to:URL(fileURLWithPath:dir).appendingPathComponent("poster.png"))
        }
    }

    func testCoverage() async throws {
        let book = Book(title:"书一")
        let rows = (0..<40).compactMap { i in
            BookPassage(ReadingNote(book:book,chapter:"第\(i % 6)章",highlight:"记忆与复习 \(i)"))
        }
        let summary = await KnowledgeIndex.shared.digest(rows)
        XCTAssertTrue(summary.summary.contains("40条"))
        XCTAssertEqual(Set(summary.representatives).count,16)
        let chapters = rows.filter { summary.representatives.contains($0.id) }.map(\.chapter)
        XCTAssertEqual(Set(chapters).count,6)
        let input = String(repeating:"长文",count:240) + "最末证据"
        XCTAssertEqual(LibrarySearch.segments(input).joined(),input)
        let index = LibrarySearch(useVectors:false)
        let tail = try XCTUnwrap(BookPassage(ReadingNote(highlight:input)))
        let matches = try await index.rank(rows + [tail],query:"最末证据",limit:8)
        XCTAssertEqual(matches.first?.id,tail.id)
    }

    func testVectorPersistenceAndInvalidation() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        let search = LibrarySearch(cacheURL:file)
        let note = ReadingNote(highlight:String(repeating:"读书是好习惯。",count:80) + "番茄钟")
        let rows = [note].compactMap(BookPassage.init)
        await search.prepare(rows)
        let count = await search.indexedCount
        print("METRIC indexed rows \(count)")
        let results = try await search.rank(rows,query:"番茄钟",limit:1)
        XCTAssertEqual(results.first?.id,note.id)
        if count > 0 {
            XCTAssertTrue(FileManager.default.fileExists(atPath:file.path))
            let reopened = LibrarySearch(cacheURL:file)
            await reopened.prepare(rows)
            let fresh = await reopened.indexedCount
            XCTAssertEqual(fresh,count)
            await reopened.prepare([])
            let empty = await reopened.indexedCount
            XCTAssertEqual(empty,0)
        }
        note.highlight = "希望工程"
        let changed = try await search.rank([note].compactMap(BookPassage.init),query:"番茄钟",limit:1)
        XCTAssertTrue(changed.isEmpty)
    }

    func testTenThousand() async throws {
        let rows = (0..<10000).compactMap { i in
            BookPassage(ReadingNote(highlight:"第\(i)条，阅读计划、按时复习。",userNote:i == 9999 ? "精准词组" : nil))
        }
        let engine = LibrarySearch(useVectors:false)
        let started = Date()
        let result = try await engine.rank(rows,query:"精准词组",limit:12)
        print("METRIC 10k local ranking, no vectors \(Date().timeIntervalSince(started)) s")
        XCTAssertEqual(result.first?.id,rows.last?.id)
    }
}
