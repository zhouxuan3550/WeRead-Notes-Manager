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
            ("tags43", 900, 600, .paper, .light),
            ("cross43", 900, 600, .midnight, .dark),
            ("practice43", 900, 600, .forest, .dark),
            ("approval43", 900, 600, .ink, .dark),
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
            ("favorites", 900, 600, .forest, .dark),
            ("selection40", 900, 600, .paper, .light),
            ("project40", 900, 600, .midnight, .dark),
            ("scope40", 900, 600, .forest, .dark),
            ("proof40", 900, 600, .paper, .light),
            ("draft40", 900, 600, .ink, .dark),
            ("vault40", 900, 600, .paper, .light),
            ("pick40", 900, 600, .paper, .light),
            ("project41", showcase ? 1100 : 900, showcase ? 840 : 600, .paper, .light),
            ("panel41", showcase ? 1400 : 1160, showcase ? 880 : 780, .forest, .dark),
            ("overlay41", 900, 600, .ink, .dark),
            ("wide41", 1440, 900, .midnight, .dark),
            ("searchPanel41", 1120, 700, .paper, .light),
            ("focus41", 900, 600, .paper, .light),
            ("list41", 900, 600, .forest, .dark),
            ("medium41", 1160, 780, .ink, .dark),
            ("empty41", 900, 600, .midnight, .dark),
            ("batchUI", 900, 600, .midnight, .dark),
            ("answerUI", 900, 600, .paper, .light),
            ("syncUI", 900, 600, .midnight, .dark),
            ("keyUI", 900, 600, .paper, .light),
            ("aiUI", 1000, 780, .forest, .dark),
            ("dataUI", 900, 720, .paper, .light),
            ("generalUI", 900, 600, .midnight, .dark),
            ("localUI", 900, 600, .ink, .dark),
            ("draftUI", 900, 600, .forest, .dark),
            ("results42", 1080, 720, .forest, .dark),
            ("thoughts42", 900, 600, .paper, .light),
            ("filters42", 900, 600, .paper, .light),
            ("materials42", 900, 600, .midnight, .dark),
            ("anniversary42", 1160, 780, .forest, .dark),
            ("emptyHome42", 900, 600, .paper, .light),
            ("trashEmpty42", 1160, 780, .midnight, .dark),
            ("trashNotes42", 900, 600, .paper, .light)
        ] {
            let pane: AnyView
            vm.assistant.visible = false
            vm.scoped = nil
            vm.focusMode = name == "focus41"
            defaults.set(name == "list41", forKey: "shelf.list")
            vm.selectedSidebarItem = .dashboard
            switch name {
            case "tags43":
                vm.selectedSidebarItem = .tags
                for name in ["重读", "生活"] {
                    let tag = Tag(name: name, notes: Array(vm.allNotes.prefix(2)))
                    container.mainContext.insert(tag)
                }
                try container.mainContext.save()
                pane = AnyView(TagsView())
            case "cross43":
                vm.selectedSidebarItem = .askAI
                pane = AnyView(CrossNoteAskView())
            case "practice43":
                vm.selectedSidebarItem = .favorites
                pane = AnyView(ReviewView(selection: Array(vm.allNotes.prefix(2).map(\.id)), finish: {}))
            case "approval43":
                vm.selectedSidebarItem = .writingAssistant
                var draft = WritingDocument()
                draft.sources = vm.allNotes.prefix(2).compactMap(BookPassage.init)
                pane = AnyView(WritingApproval(draft: draft, automatic: true, approve: { _,_,_ in }, build: { $0 }))
            case "batchUI":
                vm.selectedSidebarItem = .favorites
                pane = AnyView(NoteListView(isMultiSelectMode: true, selectedIDs: Set(vm.filteredNotes.prefix(2).map(\.id))))
            case "answerUI":
                vm.selectedSidebarItem = .todayReview
                pane = AnyView(ReviewView())
            case "syncUI", "keyUI", "aiUI", "dataUI", "generalUI":
                defaults.set(true, forKey: "filterLowNoteBooksOnImport")
                let tabs: [String: SettingsTab] = ["syncUI": .sync, "keyUI": .weRead, "aiUI": .ai,
                                                   "dataUI": .data, "generalUI": .general]
                vm.selectedSidebarItem = .settings
                let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().appendingPathComponent("Info.plist")
                let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any]
                let version = try XCTUnwrap(info?["CFBundleShortVersionString"] as? String)
                pane = AnyView(SettingsView(version: version, selectedTab: try XCTUnwrap(tabs[name])))
            case "localUI":
                defaults.set(AIProvider.ollama.rawValue, forKey: AIProvider.selectionKey)
                vm.selectedSidebarItem = .settings
                pane = AnyView(SettingsView(selectedTab: .ai))
            case "draftUI":
                var draft = WritingDocument()
                draft.topic = "重读一本书"
                draft.body = "第一次读到这句话，我在意的是结局。\n再读的时候，我开始注意那些曾经错过的细节。"
                vm.openDraft(draft)
                pane = AnyView(AIWritingAssistantView())
            case "trashEmpty42", "trashNotes42":
                vm.selectedSidebarItem = .trash
                if name == "trashNotes42" {
                    for book in books.prefix(2) {
                        let n = try XCTUnwrap(book.notes.first)
                        n.isDeleted = true
                        n.deletedAt = .now
                    }
                    try container.mainContext.save()
                }
                pane = AnyView(TrashView())
            case "results42", "thoughts42":
                vm.picks = []
                vm.selectedSidebarItem = .allNotes
                if name == "results42" { vm.searchText = "人" }
                else { vm.searchThoughtsOnly = true }
                pane = AnyView(SearchCenterView())
            case "filters42":
                defaults.set(false, forKey: "filterLowNoteBooksOnImport")
                vm.picks = []
                vm.selectedSidebarItem = .allNotes
                pane = AnyView(SearchCenterView(filters: true))
            case "materials42":
                vm.selectedSidebarItem = .writingAssistant
                let n = try XCTUnwrap(vm.allNotes.first)
                container.mainContext.insert(WritingCard(noteID: n.id, bookTitle: n.book?.title,
                    highlight: n.highlight, coreIdea: "重读时，换一个角度看同一句话", scenarios: ["读书札记"],
                    quote: n.highlight, extensions: [], counter: "", example: ""))
                try container.mainContext.save()
                pane = AnyView(AIWritingAssistantView(materialLibrary: true))
            case "searchPanel41":
                vm.selectedSidebarItem = .allNotes
                vm.ask(vm.picks, seed: "为什么？")
                pane = AnyView(SearchCenterView())
            case "wide41","medium41": vm.selectedSidebarItem = .books; pane = AnyView(BookNotesView(book: books[0]))
            case "list41": vm.selectedSidebarItem = .books; pane = AnyView(BookListView())
            case "empty41": vm.selectedSidebarItem = .allNotes; vm.searchText = UUID().uuidString; pane = AnyView(SearchCenterView())
            case "focus41": pane = AnyView(NoteDetailView(note: try XCTUnwrap(vm.allNotes.first)))
            case "project41","panel41","overlay41","selection40","project40","scope40","draft40","proof40","vault40","pick40":
                let rows: [ReadingNote]
                if showcase {
                    rows = try ["地上本没有路", "多歧路", "忘路之远近"].map { phrase in
                        try XCTUnwrap(vm.allNotes.first { $0.highlight.contains(phrase) })
                    }
                } else {
                    rows = Array(vm.allNotes.prefix(3))
                }
                vm.picks = rows.map(\.id)
                var content = ProjectContent()
                try content.append(rows)
                content.judgment = showcase ? "李白在岔路口问往哪儿走，陶渊明笔下的渔人却走着走着就忘了路。也许可以先走一段，再回头看。" : "方向有时是走出来的。"
                let p = try ReadingProject(title: "先有方向，还是先走？", content: content)
                container.mainContext.insert(p)
                try container.mainContext.save()
                switch name {
                case "panel41","overlay41","project41":
                    vm.openStudy(.project(p.id))
                    if name != "project41" { vm.ask(vm.picks, seed: p.title, judgment: content.judgment) }
                    pane = AnyView(StudySheet(route: .project(p.id)))
                case "selection40": pane = AnyView(StudySheet(route: .selection))
                case "scope40": pane = AnyView(StudySheet(route: .ask(vm.picks)))
                case "proof40": pane = AnyView(OCRCaptureView())
                case "vault40": pane = AnyView(VaultView())
                case "draft40": pane = AnyView(DraftInsertion(title: p.title, ids: vm.picks))
                case "pick40": vm.selectedSidebarItem = .allNotes; pane = AnyView(SearchCenterView())
                default: pane = AnyView(StudySheet(route: .project(p.id)))
                }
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
                if name == "anniversary42" {
                    for n in vm.allNotes.prefix(2) { n.createdAt = Calendar.current.date(byAdding: .year, value: -1, to: .now) }
                    vm.noteChanged()
                }
                if name == "emptyHome42" { vm.updateBooks([]) }
                pane = AnyView(DashboardView(isSyncing: false, syncState: .init(), onImport: {}, onExport: {}, onSync: {}, onSearch: {}))
            }
            let content = HStack(spacing: 0) {
                if name.hasSuffix("40") && name != "pick40" {
                    pane
                } else {
                    if !vm.focusMode { SidebarView().frame(width: 212) }
                    AssistantWorkspace { WorkbenchPanel { pane } }
                }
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
            if name == "answerUI" {
                let flip = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
                XCTAssertTrue(window.performKeyEquivalent(with: flip))
                try await Task.sleep(for: .milliseconds(150))
            }
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            XCTAssertEqual(view.bounds.width, CGFloat(width), accuracy: 1)
            XCTAssertEqual(view.bounds.height, CGFloat(height), accuracy: 1)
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
