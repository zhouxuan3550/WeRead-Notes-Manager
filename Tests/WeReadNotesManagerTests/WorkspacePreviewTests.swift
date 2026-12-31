import SwiftData
import SwiftUI
import XCTest
@testable import WeReadNotesManager

final class WorkspacePreviewTests: XCTestCase {
    @MainActor
    func testChapterOrder() async {
        let titles = ["第十一章", "未分章", "第二章", "第10章", "第一章", "第3章 书摘"]
        XCTAssertEqual(BookNotesView.orderedChapters(titles),
                       ["第一章", "第二章", "第3章 书摘", "第10章", "第十一章", "未分章"])
    }

    @MainActor
    func testWorkspaceLayouts() async throws {
        let container = try ModelContainer(for: LibraryStore.schema, configurations: [
            ModelConfiguration(isStoredInMemoryOnly: true)
        ])
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "filterLowNoteBooksOnImport")
        let vm = AppViewModel()
        let books = SampleData.createSampleBooks()
        for book in books { container.mainContext.insert(book) }
        try container.mainContext.save()
        vm.updateBooks(books)
        _ = NSApplication.shared
        for (name, width, height, palette, scheme) in [
            ("home", 1160, 780, ThemePalette.midnight, ColorScheme.dark),
            ("paper", 900, 600, .paper, .light),
            ("reader", 900, 600, .forest, .dark),
            ("review", 1060, 680, .ink, .dark),
            ("shelf", 1060, 680, .paper, .light),
            ("search", 900, 600, .midnight, .dark)
        ] {
            let pane: AnyView
            switch name {
            case "reader": vm.selectedSidebarItem = .books; pane = AnyView(BookNotesView(book: books[0]))
            case "review": vm.selectedSidebarItem = .todayReview; pane = AnyView(ReviewView())
            case "shelf": vm.selectedSidebarItem = .books; pane = AnyView(BookListView())
            case "search": vm.selectedSidebarItem = .allNotes; pane = AnyView(SearchCenterView())
            default:
                pane = AnyView(DashboardView(searchText: .constant(""), isAutoSyncEnabled: false,
                    isSyncing: false, syncState: .init(), onImport: {}, onExport: {}, onSync: {}, onSearch: {}))
            }
            let content = HStack(spacing: 0) {
                SidebarView().frame(width: 212)
                WorkbenchPanel { pane }
            }
            .defaultAppStorage(defaults)
            .environment(vm)
            .modelContainer(container)
            .themePalette(palette)
            .environment(\.colorScheme, scheme)
            .background(palette.background)
            .frame(width: CGFloat(width), height: CGFloat(height))
            let view = NSHostingView(rootView: content)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = view
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            XCTAssertEqual(view.bounds.width, CGFloat(width), accuracy: 1)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(png.count, 8000, name)
            if let path = ProcessInfo.processInfo.environment["SLOTH_PREVIEW_DIR"] {
                try png.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
            }
            window.contentView = nil
        }
    }
}
