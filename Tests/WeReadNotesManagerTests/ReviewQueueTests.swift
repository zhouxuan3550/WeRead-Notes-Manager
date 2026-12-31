import SwiftData
import XCTest
@testable import WeReadNotesManager

@MainActor
final class ReviewQueueTests: XCTestCase {
    private func makeContainer() throws -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: Book.self, ReadingNote.self, Tag.self, configurations: config)
    }

    func testSidebarSearchScope() {
        let vm = AppViewModel()
        vm.updateBooks([Book(title: "书架")])
        vm.searchText = "只在笔记里的句子"
        vm.selectedSidebarItem = .allNotes
        XCTAssertFalse(vm.searchText.isEmpty)
        vm.selectedSidebarItem = .books
        XCTAssertTrue(vm.searchText.isEmpty)
        XCTAssertEqual(vm.filteredBooks(filterLowNoteBooks: false, minNotesPerBook: 0).count, 1)
    }

    func testManualReviewSchedulesOnce() throws {
        let store = try makeContainer()
        let context = store.mainContext
        let vm = AppViewModel()
        let book = Book(title: "书籍")
        context.insert(book)
        let first = ReadingNote(book: book, highlight: "单条")
        let second = ReadingNote(book: book, highlight: "批量")
        context.insert(first)
        context.insert(second)
        try context.save()
        vm.updateBooks([book])
        vm.markReviewed(first)
        XCTAssertEqual(vm.dueNotes.count, 1)
        let scheduled = first.nextReviewAt
        vm.batchMarkReviewed([first, second, second], context: context)
        XCTAssertEqual(first.reviewCount, 1)
        XCTAssertEqual(second.reviewCount, 1)
        XCTAssertEqual(first.nextReviewAt, scheduled)
        XCTAssertTrue(vm.dueNotes.isEmpty)
        XCTAssertTrue(try ModelContext(store).fetch(FetchDescriptor<ReadingNote>()).allSatisfy { $0.nextReviewAt != nil })
    }

    func testCursorFollowsSuccessorThenFallsBackAtEnd() {
        var cursor = ReviewCursor()
        var ids = [UUID(), UUID(), UUID()]
        let successor = ids[2]
        cursor.revealedID = ids[0]
        cursor.move(1, count: ids.count)
        XCTAssertNil(cursor.revealedID)
        cursor.revealedID = ids[1]
        cursor.didRemove(countBefore: ids.count)
        ids.remove(at: 1)
        XCTAssertNil(cursor.revealedID)
        XCTAssertEqual(ids[cursor.index(count: ids.count)], successor)
        cursor.revealedID = successor
        cursor.didRemove(countBefore: ids.count)
        XCTAssertEqual(cursor.index(count: 1), 0)
        XCTAssertNil(cursor.revealedID)
        cursor.didRemove(countBefore: 1)
        XCTAssertEqual(cursor.index(count: 0), 0)
        XCTAssertEqual(cursor.index(count: 3), 0)
    }

    func testCursorClampsBeforeExternalQueueChangeIsObserved() {
        var cursor = ReviewCursor()
        for _ in 0..<5 { cursor.move(1, count: 4) }
        XCTAssertEqual(cursor.index(count: 4), 3)
        XCTAssertEqual(cursor.index(count: 2), 1)
        cursor.move(-1, count: 2)
        XCTAssertEqual(cursor.index(count: 2), 0)
    }

    func testSnoozeAndGradePersistAcrossContexts() throws {
        let container = try makeContainer()
        let context = container.mainContext
        context.autosaveEnabled = false
        let book = Book(title: "复习")
        context.insert(book)
        let later = ReadingNote(book: book, highlight: "稍后", reviewCount: 3)
        let graded = ReadingNote(book: book, highlight: "评分")
        context.insert(later)
        context.insert(graded)
        try context.save()
        let vm = AppViewModel()
        vm.updateBooks([book])
        XCTAssertEqual(vm.dueNotes.count, 2)
        let now = Date()
        let reader = ModelContext(container)
        XCTAssertFalse(SpacedRepetitionService.snooze(later, context: reader))
        XCTAssertNil(later.nextReviewAt)
        XCTAssertTrue(SpacedRepetitionService.snooze(later, context: context, now: now))
        XCTAssertEqual(vm.dueNotes.map(\.id), [graded.id])
        let fetched = try reader.fetch(FetchDescriptor<ReadingNote>())
        let saved = try XCTUnwrap(fetched.first { $0.id == later.id })
        XCTAssertEqual(saved.nextReviewAt, Calendar.current.date(byAdding: .day, value: 1, to: now))
        XCTAssertEqual(saved.updatedAt, now)
        XCTAssertEqual(saved.reviewCount, 3)
        XCTAssertNil(saved.lastReviewedAt)
        XCTAssertEqual(saved.repetitions, 0)
        vm.review(graded, grade: .good, context: context)
        XCTAssertTrue(vm.dueNotes.isEmpty)
        let reloaded = try ModelContext(container).fetch(FetchDescriptor<ReadingNote>())
        let result = try XCTUnwrap(reloaded.first { $0.id == graded.id })
        XCTAssertEqual(result.reviewCount, 1)
        XCTAssertEqual(result.intervalDays, 1)
        XCTAssertGreaterThan(try XCTUnwrap(result.nextReviewAt), now)
    }

    func testTenThousandNotesSearchReviewAndExport() throws {
        let container = try makeContainer()
        let context = container.mainContext
        context.autosaveEnabled = false
        let vm = AppViewModel()
        let books = try timed("生成与保存") {
            let books = (0..<100).map { Book(title: "测试书\($0)") }
            for (index, book) in books.enumerated() {
                context.insert(book)
                for offset in 0..<100 {
                    let number = index * 100 + offset
                    context.insert(ReadingNote(
                        book: book, chapter: "章节\(offset / 10)", highlight: "划线\(number)",
                        userNote: offset == 0 ? "检索样本" : nil, sourceHash: "sample-\(number)"
                    ))
                }
            }
            try context.save()
            return books
        }
        vm.updateBooks(books)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ReadingNote>()), 10_000)
        let matches = timed("搜索含建索引") {
            vm.searchNotes(query: "检索样本", bookID: nil, chapter: "全部",
                           onlyThoughts: false, onlyFavorites: false)
        }
        XCTAssertEqual(matches.count, 100)
        XCTAssertEqual(Set(matches.compactMap { $0.book?.id }).count, 100)
        let due = timed("到期队列") { vm.dueNotes }
        XCTAssertEqual(due.count, 10_000)
        try timed("万条评分与批量保存") {
            let grades = ReviewGrade.allCases
            for (index, note) in due.enumerated() {
                let grade = grades[index % grades.count]
                let current = SpacedRepetitionService.currentState(of: note)
                let next = SpacedRepetitionService.nextState(after: grade, current: current)
                SpacedRepetitionService.apply(next, to: note, grade: grade)
            }
            try context.save()
        }
        XCTAssertTrue(vm.dueNotes.isEmpty)
        let markdown = timed("Markdown 导出") { vm.exportAllAsMarkdown(context: context) }
        let lines = markdown.split(separator: "\n")
        let highlights = lines.filter { $0.hasPrefix("> 划线") }
        XCTAssertEqual(highlights.count, 10_000)
        XCTAssertEqual(Set(highlights).count, 10_000)
        XCTAssertEqual(lines.filter { $0 == "复习次数：1" }.count, 10_000)
    }

    private func timed<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
        let start = ContinuousClock.now
        let result = try work()
        print("[10000] \(label): \(start.duration(to: .now))")
        return result
    }
}
