import XCTest
import SwiftUI
@testable import WeReadNotesManager

final class Workspace41Tests: XCTestCase {
    func testReadingLayoutKeepsTextWidth() {
        XCTAssertNil(WorkspaceLayout.panelWidth(900 - 212, minimum: 560))
        for width in stride(from: 640, through: 1700, by: 10) {
            for minimum in [CGFloat(560), CGFloat(680)] {
                if let panel = WorkspaceLayout.panelWidth(CGFloat(width), minimum: minimum) {
                    XCTAssertGreaterThanOrEqual(CGFloat(width) - panel - 1, minimum)
                    XCTAssertGreaterThanOrEqual(panel, 340)
                }
            }
        }
        XCTAssertEqual(WorkspaceLayout.panelWidth(1440 - 212, minimum: 680), 392)
    }

    @MainActor
    func testProjectQuestionToDraftKeepsPicksAndClosesPanel() {
        let vm = AppViewModel()
        let id = UUID()
        vm.pick(id, selected: true)
        vm.pick(id, selected: true)
        vm.openStudy(.project(id))
        XCTAssertEqual(vm.selectedSidebarItem, .projects)
        vm.ask([id], seed: "原因？")
        XCTAssertEqual(vm.scoped?.ids, [id])
        XCTAssertFalse(vm.assistant.visible)
        let doc = WritingDocument(topic: "思考")
        vm.openDraft(doc)
        XCTAssertNil(vm.scoped)
        XCTAssertNil(vm.study)
        XCTAssertEqual(vm.selectedSidebarItem, .writingAssistant)
        XCTAssertEqual(vm.incomingDraft?.id, doc.id)
        XCTAssertEqual(vm.picks, [id])
    }

    @MainActor
    func testSelectionHandlesUTF16AndEmptyState() {
        _ = NSApplication.shared
        let view = SelectableExcerpt.ExcerptView()
        view.string = "甲𠮷乙"
        var selected = ""
        view.report = { selected = $0 }
        view.setSelectedRange(NSRange(location: 1, length: 2))
        view.reportSelection()
        XCTAssertEqual(selected, "𠮷")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.reportSelection()
        XCTAssertEqual(selected, "")
    }
}
