import SwiftUI
import SwiftData

struct MainView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.updatedAt, order: .reverse) private var books: [Book]
    @State private var appVM = AppViewModel()
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var commands = false
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var showImport = false
    @State private var showExport = false
    @State private var showOCR = false
    @State private var autoSyncTask: Task<Void, Never>?
    @State private var syncError: String?
    @AppStorage("iCloudSnapshotSyncEnabled") private var iCloudSnapshotSyncEnabled = false
    @AppStorage("autoBackupEnabled") private var autoBackupEnabled = true
    @AppStorage("skipDuplicates") private var skipDuplicates = true
    @AppStorage("filterLowNoteBooksOnImport") private var filterLowNoteBooksOnImport = true
    @AppStorage("minNotesPerImportedBook") private var minNotesPerImportedBook = 5

    private var modelContainer: ModelContainer { modelContext.container }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 196, ideal: 212, max: 260)
        } detail: {
            AssistantWorkspace {
                WorkbenchPanel { mainContent.id(appVM.selectedSidebarItem).transition(.opacity) }
                    .animation(reduce ? nil : .easeOut(duration: 0.16), value: appVM.selectedSidebarItem)
                    .overlay(alignment: .bottom) { WorkspaceFeedback() }
            }
        }
        .background(ThemeStore.shared.palette.background)
        .tint(ThemeStore.shared.palette.accent)
        .globalErrorBanner()
        .environment(appVM)
        .onChange(of: appVM.focusMode) { _, focus in
            columns = focus ? .detailOnly : .all
            if focus { appVM.assistant.visible = false; appVM.scoped = nil }
        }
        .onChange(of: appVM.selectedNote?.id) { _,id in if id == nil { appVM.focusMode = false } }
        .background { Button("命令与搜索") { commands = true }.keyboardShortcut("k").hidden() }

        .sheet(isPresented: $commands) { ReaderCommands().environment(appVM) }
        .sheet(isPresented: $showImport) {
            ImportView()
                .frame(width: 600, height: 620)
                .environment(appVM)
        }
        .sheet(isPresented: $showExport) {
            ExportView()
                .frame(width: 520, height: 520)
                .environment(appVM)
        }
        .sheet(isPresented: $showOCR) {
            OCRCaptureView()
                .environment(appVM)
                .environment(\.modelContext, modelContext)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openReviewQueue)) { _ in
            navigate(.todayReview)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocrCaptureRequested)) { _ in
            showOCR = true
        }
        .alert("同步失败", isPresented: Binding(
            get: { syncError != nil },
            set: { if !$0 { syncError = nil } }
        )) {
            Button("好") {}
            Button("打开导入设置") {
                showImport = true
            }
        } message: {
            Text(syncError ?? "")
        }
        .task(id: appVM.needsSearchIndex ? appVM.booksVersion : nil) {
            guard appVM.needsSearchIndex else { return }
            do {
                try await Task.sleep(for: .milliseconds(650))
                var rows = [BookPassage]()
                for (i,note) in appVM.allNotes.enumerated() {
                    if i % 100 == 0 { try Task.checkCancellation(); await Task.yield() }
                    if let row = BookPassage(note) { rows.append(row) }
                }
                await LibrarySearch.shared.prepare(rows)
            } catch {}
        }
        .task(priority: .background) {
            // 只为使用过微信读书同步的书库检查公开说明，不读取钥匙串或触发同步。
            do {
                try await Task.sleep(for: .seconds(8))
                var query = FetchDescriptor<ImportRecord>(predicate: #Predicate { $0.source == "weread_skill" })
                query.fetchLimit = 1
                guard try !modelContext.fetch(query).isEmpty else { return }
                while !Task.isCancelled {
                    await WeReadSkillUpdates.shared.schedule()
                    try await Task.sleep(for: .seconds(3600))
                }
            } catch { return }
        }
        .task(id: autoBackupEnabled) {
            guard autoBackupEnabled else { return }
            while !Task.isCancelled {
                await AutoBackupService.runIfNeeded(container: modelContainer)
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
        .onAppear {
            appVM.refreshBooks(context: modelContext)
            appVM.purgeExpiredNotes(context: modelContext)
            if UserDefaults.standard.bool(forKey: "ai.dailyEnabled") {
                appVM.assistant.daily(appVM, context: modelContext, automatic: true)
            }
            BackgroundSyncService.shared.install(container: modelContainer, context: modelContext)
            uploadICloudSnapshotIfNeeded()

            // 启动 3 秒后做 Spotlight 全量索引（不阻塞首屏）
            let books = appVM.books
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await SpotlightService.indexAll(books: books)
            }

            // 启动 2 秒后推送 Widget 数据
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                syncWidgetData()
            }
        }
        .onChange(of: appVM.showImportPanel) { _, show in
            if show { showImport = true; appVM.showImportPanel = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryContentChanged)) { _ in
            appVM.refreshBooks(context: modelContext)
        }
        .onDisappear { appVM.assistant.stop() }
        .onChange(of: books) { _, newBooks in
            appVM.updateBooks(newBooks)
            // 增量同步 Spotlight
            Task { await SpotlightService.indexAll(books: appVM.books) }
            // 同步 Widget 数据
            syncWidgetData()
        }
        .background {
            Button("") { showImport = true }
                .keyboardShortcut("i", modifiers: .command)
                .hidden()
            Button("") { showExport = true }
                .keyboardShortcut("e", modifiers: .command)
                .hidden()
            Button("") { navigate(.allNotes) }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
            Button("") { navigate(.todayReview) }
                .keyboardShortcut("r", modifiers: .command)
                .hidden()
            Button("") { navigate(.dashboard) }
                .keyboardShortcut("1", modifiers: .command)
                .hidden()
            Button("") { navigate(.books) }
                .keyboardShortcut("2", modifiers: .command)
                .hidden()
            Button("") { navigate(.settings) }
                .keyboardShortcut(",", modifiers: .command)
                .hidden()
        }
    }

    private func navigate(_ item: SidebarItem) {
        appVM.selectedNote = nil
        appVM.selectedBook = nil
        appVM.study = nil
        appVM.selectedSidebarItem = item
    }

    @ViewBuilder
    private var mainContent: some View {
        if appVM.selectedSidebarItem == .allNotes {
            ZStack {
                SearchCenterView().opacity(appVM.selectedNote == nil && appVM.study == nil ? 1 : 0)
                    .allowsHitTesting(appVM.selectedNote == nil && appVM.study == nil)
                    .disabled(appVM.selectedNote != nil || appVM.study != nil)
                    .accessibilityHidden(appVM.selectedNote != nil || appVM.study != nil)
                if let route = appVM.study { StudySheet(route: route) }
                if let note = appVM.selectedNote { NoteDetailView(note: note) }
            }
        } else if let note = appVM.selectedNote {
            NoteDetailView(note: note)
        } else if let book = appVM.selectedBook {
            BookNotesView(book: book)
        } else if let item = appVM.selectedSidebarItem, item.parent != item, item != .projects, item != .writingCards {
            VStack(spacing: 0) {
                ParentLink(item: item.parent)
                contentColumn
            }
        } else {
            contentColumn
        }
    }

    @ViewBuilder
    private var contentColumn: some View {
        switch appVM.selectedSidebarItem {
        case .projects:
            StudySheet(route: appVM.study ?? .library).id(appVM.study?.id)
        case .dashboard:
            DashboardView(
                isSyncing: autoSyncTask != nil,
                syncState: appVM.syncState,
                onImport: { showImport = true },
                onExport: { showExport = true },
                onSync: startToolbarSync,
                onSearch: {
                    appVM.selectedSidebarItem = .allNotes
                }
            )
        case .books:
            BookListView()
        case .settings:
            SettingsView()
        case .todayReview:
            ReviewView()
        case .timeline:
            MemoryLane()
        case .randomNotes:
            RandomNoteView()
        case .readingReport:
            ReadingReportView()
        case .allNotes:
            SearchCenterView()
        case .favorites, .unreviewed:
            NoteListView()
        case .tags:
            TagsView()
        case .topicClusters:
            TopicClustersView()
        case .knowledgeGraph:
            KnowledgeGraphView()
        case .writingCards:
            AIWritingAssistantView(materialLibrary: true)
        case .askAI:
            CrossNoteAskView()
        case .writingAssistant:
            AIWritingAssistantView()
        case .trash:
            TrashView()
        case .syncHistory:
            SyncHistoryView()
        case .none:
            ContentUnavailableView("选择左侧栏目", systemImage: "sidebar.left")
        }
    }

    private func syncWidgetData() {
        let dueCount = appVM.dueNotes.count
        let totalCount = appVM.allNotes.count
        let themeRaw = ThemeStore.shared.current.rawValue
        let topNotes = appVM.dueNotes.prefix(5).map { note in
            DueNotesEntry.WidgetNote(
                id: note.id.uuidString,
                bookTitle: note.book?.title ?? "未知",
                highlight: String(note.highlight.prefix(80)),
                chapter: note.chapter
            )
        }
        WidgetDataStore.shared.update(
            dueCount: dueCount,
            totalCount: totalCount,
            theme: themeRaw,
            topNotes: topNotes
        )
    }

    private func uploadICloudSnapshotIfNeeded() {
        guard iCloudSnapshotSyncEnabled, !appVM.allNotes.isEmpty else { return }
        do {
            _ = try ICloudSyncService.upload(books: appVM.books, mode: .automatic)
        } catch {
            appVM.syncState.lastError = "iCloud 上传失败：\(error.localizedDescription)"
        }
    }

    private func startToolbarSync() {
        guard let key = KeychainService.loadWeReadAPIKey(), !key.isEmpty else {
            showImport = true
            return
        }

        performWeReadSync(apiKey: key, fileName: "工具栏自动同步", showError: true)
    }

    private func performWeReadSync(apiKey: String, fileName: String, showError: Bool) {
        guard autoSyncTask == nil else { return }

        appVM.syncState.isSyncing = true
        appVM.syncState.lastError = nil
        appVM.syncState.lastMessage = "正在连接微信读书..."

        autoSyncTask = Task {
            let coordinator = ImportCoordinator(
                container: modelContainer,
                skipDuplicates: skipDuplicates,
                minNotesPerBook: filterLowNoteBooksOnImport ? minNotesPerImportedBook : 0
            )
            do {
                let summary = try await coordinator.syncWeRead(apiKey: apiKey) { progress in
                    appVM.syncState.progress = progress
                    appVM.syncState.lastMessage = progress.detail
                }
                appVM.refreshBooks(context: modelContext)
                appVM.syncState.lastSyncedAt = Date()
                appVM.lastBatchID = summary.recordID
                appVM.syncState.lastMessage = summary.message
                appVM.syncState.lastError = nil
                appVM.syncState.progress = nil
                appVM.syncState.isSyncing = false
                autoSyncTask = nil
            } catch is CancellationError {
                appVM.syncState.lastMessage = "同步已取消"
                appVM.syncState.progress = nil
                appVM.syncState.isSyncing = false
                autoSyncTask = nil
            } catch {
                if showError {
                    syncError = UserFacingError.message(for: error, context: "同步微信读书")
                }
                appVM.syncState.lastError = UserFacingError.message(for: error, context: "同步微信读书")
                appVM.syncState.lastMessage = "同步失败"
                appVM.syncState.progress = nil
                appVM.syncState.isSyncing = false
                autoSyncTask = nil
            }
        }
    }
}
