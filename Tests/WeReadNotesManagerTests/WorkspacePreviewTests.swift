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
        let showcase = ProcessInfo.processInfo.environment["SLOTH_SHOWCASE"] == "1"
        let books = showcase ? showcaseBooks() : SampleData.createSampleBooks()
        for book in books {
            for note in book.notes { note.sourceHash = "preview-" + note.id.uuidString }
            container.mainContext.insert(book)
        }
        try container.mainContext.save()
        vm.updateBooks(books)
        if showcase {
            for book in books.reversed() {
                if let note = book.activeNotes.first { vm.plan.visit(note) }
            }
        }
        _ = NSApplication.shared
        for (name, width, height, palette, scheme) in [
            ("home", 1160, 780, ThemePalette.midnight, ColorScheme.dark),
            ("paper", showcase ? 1160 : 900, showcase ? 780 : 600, .paper, .light),
            ("reader", showcase ? 1160 : 900, showcase ? 740 : 600, .forest, .dark),
            ("review", 1060, 680, .ink, .dark),
            ("shelf", 1060, 680, .paper, .light),
            ("search", showcase ? 1060 : 900, showcase ? 720 : 600, .midnight, .dark),
            ("assistant", 1420, 780, .paper, .light),
            ("compact", 900, 600, .midnight, .dark),
            ("studio", 1060, 720, .paper, .light),
            ("period", 1060, 720, .ink, .dark),
            ("memory", 1060, 720, .midnight, .dark),
            ("favorites", 900, 600, .forest, .dark)
        ] {
            let pane: AnyView
            vm.assistant.visible = false
            vm.selectedSidebarItem = .dashboard
            switch name {
            case "assistant", "compact":
                vm.selectedSidebarItem = .books
                let note = try XCTUnwrap(showcase ? books[0].notes.first { $0.highlight.contains("地上") } : books[0].notes.first)
                if showcase && name == "assistant" {
                    let other = try XCTUnwrap(books[2].notes.first { $0.highlight.contains("歧路") })
                    let question = "鲁迅和李白写到的「路」，有什么不同？"
                    vm.assistant.start(notes:[note,other],title:"故乡与行路难",question:question)
                    if ProcessInfo.processInfo.environment["SLOTH_OLLAMA_TEST"] == "1" {
                        defaults.set(AIProvider.ollama.rawValue, forKey:AIProvider.selectionKey)
                        let service = AIChatService(provider:.ollama,apiKey:"",model:"gemma4:31b")
                        let rows = [note,other].compactMap(BookPassage.init)
                        let prompt = AssistantLibrary.prompt(rows,question:question + " 请分两小段，120 字内。",thread:vm.assistant.thread)
                        var answer = ""
                        for try await chunk in service.askStream(input:prompt) { answer += chunk }
                        vm.assistant.thread.turns.append(AssistantTurn(question:question, answer:answer,
                            sources:rows.map(\.id),model:service.model,key:"preview"))
                        vm.assistant.input = ""
                    }
                } else {
                    vm.assistant.start(notes:[note])
                }
                pane = AnyView(NoteDetailView(note: note))
            case "studio": vm.selectedSidebarItem = .writingAssistant; pane = AnyView(AIWritingAssistantView())
            case "period": vm.selectedSidebarItem = .readingReport; pane = AnyView(ReadingReportView())
            case "memory": vm.selectedSidebarItem = .timeline; pane = AnyView(MemoryLane())
            case "favorites": vm.selectedSidebarItem = .favorites; pane = AnyView(NoteListView())
            case "reader": vm.selectedSidebarItem = .books; pane = AnyView(BookNotesView(book: books[0]))
            case "review": vm.selectedSidebarItem = .todayReview; pane = AnyView(ReviewView())
            case "shelf": vm.selectedSidebarItem = .books; pane = AnyView(BookListView())
            case "search": vm.selectedSidebarItem = .allNotes; vm.searchText = showcase ? "路" : ""; pane = AnyView(SearchCenterView())
            default:
                pane = AnyView(DashboardView(searchText: .constant(""), isAutoSyncEnabled: false,
                    isSyncing: false, syncState: .init(), onImport: {}, onExport: {}, onSync: {}, onSearch: {}))
            }
            let content = HStack(spacing: 0) {
                SidebarView().frame(width: 212)
                AssistantWorkspace { WorkbenchPanel { pane } }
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
            try await Task.sleep(for: .milliseconds(showcase ? 380 : 150))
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

    // 为公开截图构建独立的示例库，不连接用户数据库和模型服务。
    @MainActor private func showcaseBooks() -> [Book] {
        let entries: [(String, String, [(String,String,String)])] = [
            ("呐喊","鲁迅",[
                ("故乡","其实地上本没有路，走的人多了，也便成了路。","上次读到这里，我想到的是希望。今天再读，注意到的却是「人多了」。"),
                ("故乡","我似乎打了一个寒噤；我就知道，我们之间已经隔了一层可悲的厚障壁了。","隔开他们的，是这声「老爷」。"),
                ("孔乙己","孔乙己是站着喝酒而穿长衫的唯一的人。","站着喝酒，穿着长衫。两个细节就写完了他的处境。"),
                ("社戏","两岸的豆麦和河底的水草所发散出来的清香，夹杂在水气中扑面的吹来。","读到这里就闻到了夏天。"),
                ("一件小事","我从乡下跑到京城里，一转眼已经六年了。","为什么六年里，偏偏记得这一件小事？")
            ]),
            ("东坡乐府","苏轼",[
                ("定风波","回首向来萧瑟处，归去，也无风雨也无晴。","下次雨天走路时，记得再读一遍。"),
                ("临江仙","小舟从此逝，江海寄余生。","他把想走的念头写成了一叶小舟。")
            ]),
            ("李太白集","李白",[
                ("行路难","行路难，行路难，多歧路，今安在？","写在犹豫要不要换工作的时候。"),
                ("行路难","长风破浪会有时，直挂云帆济沧海。","前一句还在问方向，这一句已经出海了。")
            ]),
            ("桃花源记","陶渊明",[
                ("桃花源记","缘溪行，忘路之远近。","喜欢这个「忘」字，走着走着就忘了时间。")
            ]),
            ("浮生六记","沈复",[
                ("闲情记趣","余忆童稚时，能张目对日，明察秋毫。","小时候能在院子里看一下午。")
            ]),
            ("论语","孔子及其弟子",[
                ("为政","温故而知新，可以为师矣。","把今天的想法写在旧笔记旁边。")
            ]),
            ("庄子","庄周",[
                ("养生主","吾生也有涯，而知也无涯。","想读的书那么多，先读哪一本？")
            ])
        ]
        var index = 0
        return entries.map { title,author,rows in
            let book = Book(title:title, author:author)
            for (chapter,quote,thought) in rows {
                let date = Calendar.current.date(byAdding:.day,value: -index * 7,to:.now) ?? .now
                let note = ReadingNote(chapter:chapter, highlight:quote, userNote:thought,
                                       createdAt:date, isFavorite:index % 3 == 0, isReviewed:index % 4 == 2)
                book.notes.append(note)
                index += 1
            }
            return book
        }
    }
}
