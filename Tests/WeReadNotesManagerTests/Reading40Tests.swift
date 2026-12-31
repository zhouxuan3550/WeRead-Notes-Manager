import SwiftUI
import SwiftData
import XCTest
@testable import WeReadNotesManager

@MainActor
final class Reading40Tests: XCTestCase {
    private func db() throws -> ModelContainer {
        try ModelContainer(for: LibraryStore.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    }

    private func temporary() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testLegacyUpgradeAndRestore() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SLOTH_LEGACY_FIXTURES"] else {
            throw XCTSkip("需要 3.2.2 合成库")
        }
        for n in [0, 10000] {
            let dir = try temporary()
            let file = dir.appendingPathComponent("test.store")
            let source = URL(fileURLWithPath: folder).appendingPathComponent("old-\(n).store")
            try SQLiteSnapshot.save(from: source, to: file)
            XCTAssertThrowsError(try LibraryStore.shortcutStore(at: file))
            let recovery = dir.appendingPathComponent("recovery")
            let db = try LibraryStore.start(at: file, recoveryFolder: recovery, report: { _ in })
            XCTAssertFalse(try SQLiteSnapshot.needsProjectMigration(file))
            let reader = try LibraryStore.shortcutStore(at: file)
            XCTAssertEqual(try reader.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), n)
            let snapshot = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: recovery, includingPropertiesForKeys: nil).first)
            XCTAssertTrue(try SQLiteSnapshot.needsProjectMigration(snapshot))
            let context = db.mainContext
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingNote>()), n)
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingProject>()), 0)
            if n > 0 {
                let notes = try context.fetch(FetchDescriptor<ReadingNote>())
                XCTAssertEqual(notes.filter(\.isInTrash).count, 100)
                let json = try XCTUnwrap(context.fetch(FetchDescriptor<AIGeneratedResult>()).first?.rawJSON)
                XCTAssertEqual(try JSONDecoder().decode(WritingDocument.self, from: Data(json.utf8)).body, "旧稿[1]")
                var content = ProjectContent()
                try content.append(Array(notes.filter { !$0.isInTrash }.prefix(100)))
                context.insert(try ReadingProject(title: "测试", content: content))
                try context.save()
                let restore = dir.appendingPathComponent("new.store")
                XCTAssertEqual(try LibraryStore.stage(file, for: restore), n)
                let other = try LibraryStore.start(at: restore, recoveryFolder: dir, report: { _ in })
                let restored = try XCTUnwrap(other.mainContext.fetch(FetchDescriptor<ReadingProject>()).first)
                XCTAssertEqual(try restored.decode().sources.count, content.sources.count)
            }
        }
    }

    func testProjectsOrderJudgmentIsolationAndResume() async throws {
        let folder = try temporary().appendingPathComponent("book.store")
        let store = try LibraryStore.open(folder)
        let context = store.mainContext
        let b = Book(title: "故乡")
        context.insert(b)
        let a = ReadingNote(book: b, highlight: "私人摘录甲", userNote: "私人批注")
        let z = ReadingNote(book: b, highlight: "摘录乙")
        context.insert(a); context.insert(z)
        let vm = AppViewModel()
        vm.pick(z.id, selected: true); vm.pick(a.id, selected: true); vm.pick(z.id, selected: true)
        XCTAssertEqual(vm.picks, [z.id, a.id])
        XCTAssertTrue(AppViewModel().picks.isEmpty)
        var content = ProjectContent()
        try content.append([z, a, z])
        content.sources[0].reason = "路"
        content.sources[0].relation = "反例"
        content.sources[0].against = "先行动"
        content.sources[0].explanation = "多歧路"
        content.position = a.id
        content.judgment = "先行动"
        content.decide("先选择", "改主意了")
        let p = try ReadingProject(title: "先有方向吗", content: content)
        context.insert(p)
        try context.save()
        let original = p.modified
        try p.write(content, title: "先走？", expected: original, in: context)
        XCTAssertThrowsError(try p.write(content, title: "旧窗口", expected: original, in: context))
        XCTAssertFalse(String(decoding: p.payload, as: UTF8.self).contains("私人"))
        let reopened = try LibraryStore.open(folder)
        let saved = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<ReadingProject>()).first).decode()
        XCTAssertEqual(saved, content)
        XCTAssertEqual(saved.index, 1)
        XCTAssertEqual(saved.history.first?.previous, "先行动")
        XCTAssertEqual(a.reviewCount, 0)
        a.highlight += "更新"
        XCTAssertNotEqual(try HashService.contentDigest(a), saved.sources[1].digest)
        a.deletedAt = Date()
        XCTAssertNil(BookPassage(a))
        a.deletedAt = nil
        XCTAssertEqual(BookPassage(a)?.id, saved.position)
        context.delete(p)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingNote>()), 2)
    }

    func testStrictRequestBodyAndSessionBoundary() async throws {
        let notes = (0..<18).map { ReadingNote(highlight: $0 < 3 ? "选中\($0)" : "OUTSIDE", userNote: "PRIVATE") }
        let map = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        func scope(_ count: Int, _ thoughts: Bool = false) -> ScopedRequest? {
            ScopedRequest(ids: notes.prefix(count).map(\.id), map: map, thoughts: thoughts, provider: .openAI, model: "test")
        }
        XCTAssertNil(scope(0)); XCTAssertNil(scope(17)); XCTAssertEqual(scope(16)?.ids.count,16)
        let current = try XCTUnwrap(scope(3))
        let service = AIChatService(provider: .openAI, apiKey: "test", model: "test")
        for previous in [scope(4), scope(3,true), nil] {
            let input = current.prompt("追问", prior: previous.map { ($0, "OTHER_ANSWER") })
            let request = try service.streamRequest(input: input)
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            for marker in ["OUTSIDE","PRIVATE","OTHER_ANSWER"] { XCTAssertFalse(body.contains(marker)) }
            XCTAssertTrue(body.contains("选中2"))
        }
        XCTAssertTrue(current.prompt("继续", prior: (current, "上一轮")).contains("上一轮"))
        notes[0].noteKind = "review"
        XCTAssertNil(scope(3))
        XCTAssertNotNil(scope(3,true))
        notes[1].deletedAt = Date()
        XCTAssertNil(scope(3,true))
    }

    func testCitationsRemainStable() async throws {
        let a = ReadingNote(book: Book(title: "故乡", author: "鲁迅"), highlight: "路")
        let b = ReadingNote(book: Book(title: "行路难", author: "李白"), highlight: "多歧路")
        let rows = [a,b].compactMap(BookPassage.init)
        let map = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let first = DraftCredits.resolve("看[1]，[笔记 1]，[9]，[1](link)", order: [b.id,a.id], map: map)
        XCTAssertTrue(first.contains("李白")); XCTAssertFalse(first.contains("鲁迅"))
        XCTAssertTrue(first.contains("出处待确认")); XCTAssertTrue(first.contains("[1](link)"))
        var draft = WritingDocument(body: "手打[1]")
        draft.insert(first, rows: rows)
        draft.insert(DraftCredits.resolve("[1]", order: [a.id], map: map), rows: rows)
        XCTAssertEqual(draft.sources.count, 2)
        draft.sources.reverse()
        XCTAssertTrue(draft.body.hasSuffix(rows[0].credit))
        draft.restore(try XCTUnwrap(draft.revisions.last))
        XCTAssertTrue(draft.body.hasPrefix("手打[1]"))
        XCTAssertTrue(draft.body.contains(rows[1].credit))
        b.deletedAt = Date()
        let md = draft.forExport([a.id:a, b.id:b]).markdown
        XCTAssertFalse(md.contains("多歧路"))
        XCTAssertTrue(try ExportDocumentBuilder.word(md).starts(with: [0x50,0x4b]))
    }

    func testReceiptsExceptionsAndSubscription() async throws {
        let store = try db()
        let ctx = store.mainContext
        let writer = ImportWriter(modelContext: ctx)
        func note(_ id: String, _ book: String, _ text: String = "路") -> ImportedNote {
            ImportedNote(bookTitle: "同名", author: "作者", chapter: nil, highlight: text, userNote: nil,
                         location: nil, createdAt: nil, source: "weread_skill", sourceID: id,
                         sourceURL: "weread://reading?bId=" + book)
        }
        func batch(_ notes: [ImportedNote], failures: [ImportFailure] = [], min: Int = 2) throws -> ImportRecord {
            try writer.persist(ImportResult(books: [], notes: notes, failures: failures),
                               fileName: "同步", fileType: "api", sourceName: "weread_skill", skipDuplicates: true,
                               minNotesPerBook: min, exceptions: ["weread:ok"]).0
        }
        let first = try batch([note("a","ok"), note("b","other")])
        XCTAssertEqual(first.notesCreated, 1)
        XCTAssertEqual(first.entries.first?.key, "weread:ok")
        XCTAssertEqual(first.entries.last?.kind, .filtered)
        let local = try XCTUnwrap(ctx.fetch(FetchDescriptor<ReadingNote>()).first)
        local.userNote = "本地编辑"
        try ctx.save()
        _ = try batch([note("c","ok"),note("d","ok")])
        let record = try batch([note("a","ok","更新"),note("b","other"),note("c","ok","更新"),
                                note("d","ok"),note("e","ok")],
                               failures: [.init(lineNumber: 3, rawText: "不保存", reason: "错误")])
        XCTAssertEqual(Set(record.entries.map(\.kind)), Set(BatchEntry.Kind.allCases))
        XCTAssertEqual(record.entries.count, 6)
        XCTAssertFalse(String(decoding: try XCTUnwrap(record.changes), as: UTF8.self).contains("不保存"))
        let ids = record.entries.filter { $0.kind == .added }.compactMap(\.noteID)
        let notes = try ctx.fetch(FetchDescriptor<ReadingNote>())
        let map = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        var p = ProjectContent()
        p.since = .distantPast
        p.keyword = "路"
        XCTAssertEqual(p.candidates(ids + ids, in: map).count, 1)
        p.ignored = Set(ids)
        XCTAssertTrue(p.candidates(ids, in: map).isEmpty)
        _ = try batch([note("b","other")], min: 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Book>()), 2)
    }

    func testVisionTextBlankAndRepeat() async throws {
        func image(_ text: String) -> NSImage {
            NSImage(size: NSSize(width: 1000, height: 240), flipped: false) { area in
                NSColor.white.setFill()
                area.fill()
                (text as NSString).draw(at: NSPoint(x: 50, y: 76), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 68), .foregroundColor: NSColor.black
                ])
                return true
            }
        }
        let page = image("CHAPTER 12345")
        let lines = await OCRService.recognize(image: page)
        XCTAssertTrue(lines.contains { $0.text.contains("12345") })
        let empty = await OCRService.recognize(image: image(""))
        XCTAssertTrue(empty.isEmpty)
        let digest = try XCTUnwrap(page.tiffRepresentation)
        let batch = ProofBatch(pages: [ProofPage(name: "1", image: page, digest: digest, lines: [])])
        XCTAssertTrue(batch.contains(digest))
    }

    func testProofOrderAndMarginalia() async throws {
        let store = try db()
        let book = Book(title: "测试")
        store.mainContext.insert(book)
        try store.mainContext.save()
        var batch = ProofBatch()
        for line in ["第一", "段"] {
            batch.pages.append(ProofPage(name: "页", image: NSImage(), digest: Data(), lines: [ProofLine(text: line)]))
        }
        batch.pages[0].page = "45"
        batch.merge(page: 0, line: 0)
        batch.pages[0].lines.append(ProofLine(text: "想法", marginal: true))
        batch.pages[1].lines.append(ProofLine(text: "模糊", selected: false, uncertain: true))
        batch.pages[1].lines.append(ProofLine(text: "旁批", marginal: true))
        XCTAssertEqual(batch.selected.count, 2)
        XCTAssertEqual(batch.selected[0].text, "第一段")
        XCTAssertEqual(batch.selected[0].thought, "想法")
        XCTAssertNil(batch.selected[1].page)
        XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<ReadingNote>()), 0)
        try batch.save(to: book.id, chapter: "章", container: store)
        let notes = try ModelContext(store).fetch(FetchDescriptor<ReadingNote>(sortBy: [SortDescriptor(\.importedAt)]))
        XCTAssertEqual(notes.map(\.highlight), ["第一段","旁批"])
        XCTAssertEqual(notes[1].noteKind, "review")
    }

    func testVaultPreservesProseConflictRenameUndoAndSymlink() async throws {
        let dir = try temporary()
        let note = ReadingNote(highlight: "初稿")
        let book = Book(title: "测试/手记", notes: [note])
        func plan() throws -> MarkdownVault { try MarkdownVault.preview([VaultBook(book)], folder: dir) }
        let url = dir.appendingPathComponent(VaultBook(book).filename)
        let initial = try plan()
        try initial.apply()
        XCTAssertTrue(try plan().writes.isEmpty)
        let first = try String(contentsOf: url, encoding: .utf8)
        let local = "前言\n" + first + "\n后记"
        try local.write(to: url, atomically: true, encoding: .utf8)
        note.highlight = "修改"
        let update = try plan()
        try update.apply()
        let edited = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(edited.contains("前言") && edited.contains("修改") && edited.contains("后记"))
        try update.apply(undo: true)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), local)
        try local.replacingOccurrences(of: "初稿", with: "手改").write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try update.apply())
        XCTAssertEqual(try plan().changes.first?.status, .conflict)
        let moved = dir.appendingPathComponent("改名.md")
        try FileManager.default.moveItem(at: url, to: moved)
        XCTAssertEqual(try plan().changes.first?.status, .conflict)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: moved)
        XCTAssertEqual(try plan().changes.first?.status, .conflict)
        XCTAssertThrowsError(try initial.apply(undo: true))
        XCTAssertTrue(try String(contentsOf: moved, encoding: .utf8).contains("手改"))
    }
}
