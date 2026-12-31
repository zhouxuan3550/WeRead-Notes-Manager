import SwiftData
import XCTest
@testable import WeReadNotesManager

final class LightReading42Tests: XCTestCase {
    @MainActor
    func testNavigationAndIndexOnDemand() async {
        XCTAssertEqual(SidebarItem.primary, [.dashboard, .books, .allNotes, .favorites, .todayReview, .writingAssistant, .readingReport])
        XCTAssertEqual(SidebarItem.writingCards.parent, .writingAssistant)
        XCTAssertEqual(SidebarItem.timeline.parent, .dashboard)
        XCTAssertEqual(SidebarItem.unreviewed.parent, .todayReview)
        XCTAssertEqual(SidebarItem.syncHistory.parent, .settings)
        let vm = AppViewModel()
        XCTAssertFalse(vm.needsSearchIndex)
        vm.selectedSidebarItem = .allNotes
        XCTAssertFalse(vm.needsSearchIndex)
        vm.searchText = "海"
        XCTAssertTrue(vm.needsSearchIndex)
        vm.selectedSidebarItem = .tags
        XCTAssertEqual(vm.searchText, "海")
        vm.assistant.visible = true
        vm.selectedSidebarItem = .books
        XCTAssertFalse(vm.needsSearchIndex)
        XCTAssertTrue(vm.searchText.isEmpty)
    }

    func testSearchOpensQuietlyUntilExplicitlyRequested() {
        func scope(_ query: String = "", book: UUID? = nil, chapter: String = "全部",
                   tag: String? = nil, thoughts: Bool = false, favorites: Bool = false,
                   browse: Bool = false) -> SearchScope {
            SearchScope(query: query, book: book, chapter: chapter, tag: tag,
                        thoughts: thoughts, favorites: favorites, browseAll: browse)
        }
        XCTAssertTrue(scope().isIdle)
        XCTAssertTrue(scope(" \n　").isIdle)
        for active in [scope("海"), scope(book: UUID()), scope(chapter: "序"),
                       scope(tag: "阅读"), scope(thoughts: true), scope(favorites: true), scope(browse: true)] {
            XCTAssertFalse(active.isIdle)
        }
    }

    @MainActor
    func testSearchPreviewPrefersMatchingText() async {
        let note = ReadingNote(highlight: String(repeating: "开头", count: 90) + "海边",
                               userNote: "写给自己的一封信")
        let excerpt = SearchSnippet(note: note, query: "海边")
        XCTAssertTrue(excerpt.text.contains("海边"))
        XCTAssertFalse(excerpt.isThought)
        let thought = SearchSnippet(note: note, query: "一封信")
        XCTAssertTrue(thought.isThought)
        XCTAssertEqual(thought.text, note.userNote)
        XCTAssertFalse(SearchSnippet(note: note, query: "").isThought)
        XCTAssertTrue(SearchSnippet(note: note, query: "", preferThought: true).isThought)
        XCTAssertFalse(SearchSnippet(note: note, query: "海边", preferThought: true).isThought)
    }

    @MainActor
    func testReturnFromSavedQuestionInPlace() async {
        let vm = AppViewModel()
        let id = UUID()
        vm.selectedSidebarItem = .allNotes
        vm.searchText = "习惯"
        vm.study = .library
        vm.beginAdding(to: id)
        XCTAssertNil(vm.study)
        XCTAssertEqual(vm.addingTo, id)
        XCTAssertEqual(vm.searchText, "习惯")
        vm.openStudy(.project(id))
        vm.beginAdding(to: id)
        XCTAssertEqual(vm.selectedSidebarItem, .allNotes)
        XCTAssertNil(vm.study)
        XCTAssertEqual(vm.addingTo, id)
    }

    @MainActor
    func testTagInCombination() async {
        let vm = AppViewModel()
        let tag = Tag(name: "阅读")
        let a = ReadingNote(highlight: "读书", userNote: "想法", isFavorite: true, tags: [tag])
        let b = ReadingNote(highlight: "读书", userNote: "想法", isFavorite: true)
        let c = ReadingNote(highlight: "读书", tags: [tag])
        vm.updateBooks([Book(title: "书", notes: [a,b,c])])
        let found = vm.searchNotes(query: "读", bookID: nil, chapter: "全部", onlyThoughts: true, onlyFavorites: true, tagID: tag.id)
        XCTAssertEqual(found.map(\.id), [a.id])
        XCTAssertEqual(vm.searchNotes(query: "", bookID: nil, chapter: "全部", onlyThoughts: false, onlyFavorites: false).count, 3)
    }

    @MainActor
    func testInsertIntoDraftRetainsTextAndSource() async {
        let n = ReadingNote(highlight: "原书摘")
        let card = WritingCard(noteID: n.id, highlight: n.highlight, coreIdea: "素材观点",
                               scenarios: [], quote: "", extensions: [], counter: "", example: "")
        var draft = WritingDocument()
        draft.body = "原稿"
        draft.insert(card, from: [n.id: n])
        XCTAssertEqual(draft.revisions.first?.body, "原稿")
        XCTAssertEqual(draft.body, "原稿\n\n素材观点")
        draft.insert(card, from: [n.id: n])
        XCTAssertEqual(draft.sources.map(\.id), [n.id])
        var separate = WritingDocument()
        separate.insert(card, from: [:])
        XCTAssertTrue(separate.sources.isEmpty)
        XCTAssertEqual(separate.body, card.coreIdea)
    }

    @MainActor
    func testShuffleAndAnniversary() async throws {
        let calendar = Calendar.current
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10)))
        let vm = AppViewModel()
        let a = ReadingNote(highlight: "同日", createdAt: calendar.date(byAdding: .year, value: -1, to: day))
        let b = ReadingNote(highlight: "更早", createdAt: calendar.date(byAdding: .day, value: -750, to: day))
        let deleted = ReadingNote(highlight: "回收站")
        deleted.deletedAt = .now
        let book = Book(title: "回顾", notes: [a,b,deleted,ReadingNote(highlight: "示例", source: "sample"),
                                             ReadingNote(highlight: "草稿", source: "ai-writing-draft")])
        vm.updateBooks([book])
        XCTAssertEqual(vm.randomExcerpt(excluding: a.id)?.id, b.id)
        XCTAssertEqual(vm.pastExcerpt(on: day, excluding: b.id)?.note.id, a.id)
        XCTAssertEqual(vm.pastExcerpt(on: day, excluding: b.id)?.anniversary, true)
        XCTAssertEqual(vm.pastExcerpt(on: day, excluding: a.id)?.note.id, b.id)
        XCTAssertEqual(vm.pastExcerpt(on: day, excluding: a.id)?.anniversary, false)
        vm.toggleFavorite(b)
        XCTAssertEqual(vm.todayExcerpt(b.id, on: day)?.id, b.id)
        vm.updateBooks([])
        XCTAssertNil(vm.todayExcerpt(a.id, on: day))
        XCTAssertNil(vm.pastExcerpt(on: day, excluding: nil))
    }
}
