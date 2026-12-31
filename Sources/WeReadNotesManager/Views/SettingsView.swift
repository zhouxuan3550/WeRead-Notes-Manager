import AppKit
import SwiftUI
import SwiftData

// MARK: - 设置分栏定义

enum SettingsTab: String, CaseIterable, Identifiable {
    case sync = "同步与导入"
    case weRead = "微信读书"
    case ai = "AI 服务"
    case data = "数据与备份"
    case general = "通用"

    var id: String { rawValue }

}

// MARK: - 主设置视图

struct SettingsView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette

    @AppStorage("skipDuplicates") private var skipDuplicates = true
    @AppStorage("filterLowNoteBooksOnImport") private var filterLowNoteBooksOnImport = true
    @AppStorage("minNotesPerImportedBook") private var minNotesPerImportedBook = 5
    @AppStorage("syncReminder") private var syncReminder = false
    @AppStorage("autoOpenAfterImport") private var autoOpenAfterImport = true
    @AppStorage("autoSyncOnLaunch") private var autoSyncOnLaunch = false
    @AppStorage("autoBackupEnabled") private var autoBackupEnabled = true
    @AppStorage("iCloudSnapshotSyncEnabled") private var iCloudSnapshotSyncEnabled = false
    @AppStorage("defaultExportFormat") private var defaultExportFormat = "Markdown"
    @AppStorage("aiProvider") private var aiProviderRaw = AIProvider.openAI.rawValue
    @AppStorage("openAIModel") private var openAIModel = AIProvider.openAI.defaultModel
    @AppStorage("deepSeekModel") private var deepSeekModel = AIProvider.deepSeek.defaultModel
    @AppStorage("glmModel") private var glmModel = AIProvider.glm.defaultModel
    @AppStorage("minimaxModel") private var minimaxModel = AIProvider.minimax.defaultModel
    @AppStorage("aliyunModel") private var aliyunModel = AIProvider.aliyun.defaultModel
    @AppStorage("ollamaModel") private var ollamaModel = AIProvider.ollama.defaultModel
    @AppStorage("doubaoModel") private var doubaoModel = AIProvider.doubao.defaultModel

    var version = AppUpdateService.currentVersion
    @State var selectedTab: SettingsTab = .sync
    @State private var weReadAPIKey = ""
    @State private var savedWeReadKey: String?
    @State private var aiKeys = [AIProvider: String]()
    @State private var savedAIKeys = [AIProvider: String]()

    @State private var settingsMessage: String?
    @State private var dataActionMessage: String?
    @State private var cloudSyncMessage: String?
    @State private var pendingRevision: String?
    @State private var isCloudSyncing = false
    @State private var isCheckingUpdate = false
    @State private var updateStatusMessage: String?
    @State private var latestReleaseURL: URL?
    @State private var cloudSnapshotDate: Date?
    @State private var backupCount: Int = 0
    @State private var healthReport: HealthReport?

    var body: some View {
        VStack(spacing: 0) {
            ReadingHeader("设置") { EmptyView() }.readingColumn()
            ReadingTabs(options: SettingsTab.allCases, selection: $selectedTab, label: \.rawValue)
                .frame(maxWidth: .infinity, alignment: .leading).readingColumn()
            Divider().readingColumn()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case .sync:
                        syncTabContent
                    case .weRead:
                        weReadTabContent
                    case .ai:
                        aiTabContent
                    case .data:
                        dataTabContent
                    case .general:
                        generalTabContent
                    }
                }
                .padding(.top, 24).padding(.bottom, 32).readingColumn()
            }.id(selectedTab)
        }
        .toggleStyle(.switch).tint(palette.accent)
        .foregroundStyle(palette.textPrimary).background(palette.background)
        .onChange(of: selectedTab, initial: true) { loadTab() }
        .onChange(of: aiProviderRaw) { loadTab() }
        .onChange(of: appVM.showAISettings, initial: true) { _, show in
            if show { selectedTab = .ai; appVM.showAISettings = false }
        }
        .alert("替换 iCloud 上已有的快照？", isPresented: Binding(
            get: { pendingRevision != nil }, set: { if !$0 { pendingRevision = nil } }
        ), presenting: pendingRevision) { revision in
            Button("取消", role: .cancel) {}
            Button("保留副本并替换", role: .destructive) { uploadToICloud(mode: .confirmed(revision)) }
        } message: { _ in
            Text("如需合并其他设备的新内容，请先取消并拉取同步。继续会保留旧快照副本，再用本机内容替换。")
        }
    }

    // 只在进入对应标签时访问凭据；内存预览不碰本机数据。
    private func loadTab() {
        settingsMessage = nil
        guard modelContainer.configurations.first?.isStoredInMemoryOnly == false else { return }
        switch selectedTab {
        case .weRead where savedWeReadKey == nil:
            weReadAPIKey = KeychainService.loadWeReadAPIKey() ?? ""
            savedWeReadKey = weReadAPIKey
        case .ai where selectedAIProvider != .ollama && savedAIKeys[selectedAIProvider] == nil:
            let key = KeychainService.loadAPIKey(for: selectedAIProvider) ?? ""
            aiKeys[selectedAIProvider] = key
            savedAIKeys[selectedAIProvider] = key
        case .data:
            cloudSnapshotDate = ICloudSyncService.latestSnapshotDate()
            backupCount = AutoBackupService.listBackups().count
        default: break
        }
    }

    // MARK: - Tab 1: 同步与导入

    private var syncTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("同步偏好")
                Spacer()
                Button("同步历史", systemImage: "clock.arrow.circlepath") {
                    appVM.selectedSidebarItem = .syncHistory
                }.buttonStyle(.link).fixedSize()
            }

            settingsGroup {
                PreferenceRow(
                    title: "导入时跳过重复笔记",
                    subtitle: "只导入本地没有的笔记"
                ) {
                    Toggle("导入时跳过重复笔记", isOn: $skipDuplicates)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                PreferenceRow(
                    title: "屏蔽少量笔记书籍",
                    subtitle: "笔记少于设定条数的书不导入书架"
                ) {
                    HStack(spacing: 8) {
                        if filterLowNoteBooksOnImport {
                            HStack(spacing: 4) {
                                Stepper("最低笔记条数", value: $minNotesPerImportedBook, in: 1...50)
                                    .labelsHidden()
                                Text("\(minNotesPerImportedBook) 条")
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        Toggle("屏蔽少量笔记书籍", isOn: $filterLowNoteBooksOnImport)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(palette.accent)
                    }
                }

                rowDivider

                PreferenceRow(
                    title: "导入后自动打开书籍",
                    subtitle: "打开最近更新的一本书"
                ) {
                    Toggle("导入后自动打开书籍", isOn: $autoOpenAfterImport)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                PreferenceRow(title: "每日同步提醒", subtitle: "每天 21:00 提醒，启动时不自动同步") {
                    Toggle("每日同步提醒", isOn: $syncReminder).labelsHidden()
                        .onChange(of: syncReminder) { _, enabled in
                            if enabled { BackgroundSyncService.shared.scheduleNextSync() }
                            else { BackgroundSyncService.shared.cancelReminder() }
                        }
                }
                if let issue = BackgroundSyncService.shared.reminderIssue {
                    PreferenceRow(title: "提醒未开启", subtitle: issue) {
                        Button("通知设置") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }.flatActionButton()
                    }
                }
            }
            sectionHeader("文件导入").padding(.top, 12)

            settingsGroup {
                PreferenceRow(
                    title: "导入书摘",
                    subtitle: "Markdown、TXT 或微信读书导出的文本笔记"
                ) {
                    Button {
                        appVM.showImportPanel = true
                    } label: {
                        Label("导入文件", systemImage: "square.and.arrow.down")
                    }
                    .flatActionButton(height: 30)
                }
            }
        }
    }

    private var weReadTabContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("同步凭据")
            PreferenceKeyField(title: "微信读书 Skill API Key", placeholder: "wrk- 开头的 API Key",
                value: $weReadAPIKey, saved: savedWeReadKey ?? "", message: settingsMessage,
                paste: { pasteInto(&weReadAPIKey) }, save: saveWeReadKey, clear: clearWeReadKey)
            rowDivider
            PreferenceRow(title: "微信读书官方 Skill 页面", subtitle: "登录后复制 API Key") {
                Button("获取 API Key", systemImage: "arrow.up.right") {
                    if let url = URL(string: "https://weread.qq.com/r/weread-skills") { NSWorkspace.shared.open(url) }
                }.flatActionButton(height: 30)
            }
        }
        .onChange(of: weReadAPIKey) { if weReadAPIKey != savedWeReadKey { settingsMessage = nil } }
    }

    private var aiTabContent: some View {
        let provider = selectedAIProvider
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("模型配置")
            PreferenceRow(title: "服务商") {
                Menu {
                    Picker("服务商", selection: $aiProviderRaw) {
                        ForEach(AIProvider.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } label: { Text(provider.label) }.menuStyle(.borderlessButton)
            }
            rowDivider
            PreferenceRow(title: "模型名称", subtitle: provider == .ollama ? "本机 127.0.0.1:11434，无需 API Key" : nil) {
                TextField(provider.defaultModel, text: modelBinding(for: provider))
                    .preferenceField(width: 220).accessibilityLabel("模型名称")
            }
            if provider != .ollama {
                rowDivider
                PreferenceKeyField(title: provider.label + " API Key", placeholder: provider.keyPlaceholder,
                    value: Binding(get: { aiKeys[provider] ?? "" }, set: { aiKeys[provider] = $0; settingsMessage = nil }),
                    saved: savedAIKeys[provider] ?? "", message: settingsMessage,
                    paste: { pasteAIKey(for: provider) }, save: { saveAIKey(for: provider) },
                    clear: { clearAIKey(for: provider) }).id(provider)
            }
            sectionHeader("用量与隐私").padding(.top, 24)
            AssistantPreferences(provider: provider).id(provider)
        }
    }

    // MARK: - 数据与备份

    private var dataTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("iCloud Drive")

            settingsGroup {
                PreferenceRow(
                    title: "启动时自动上传快照",
                    subtitle: "启动时写入个人 iCloud Drive。快照为可读 JSON，应用不另行加密。"
                ) {
                    Toggle("启动时自动上传快照", isOn: $iCloudSnapshotSyncEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                PreferenceRow(
                    title: "iCloud 快照管理",
                    subtitle: cloudSnapshotDate != nil ? "最新云端快照：\(cloudSnapshotDate!.shortString)" : "尚未创建云端快照"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            uploadToICloud()
                        } label: {
                            Label("上传快照", systemImage: "icloud.and.arrow.up")
                        }
                        .flatActionButton(.accent, height: 30)
                        .disabled(isCloudSyncing || appVM.allNotes.isEmpty)

                        Button {
                            downloadFromICloud()
                        } label: {
                            Label("拉取同步", systemImage: "icloud.and.arrow.down")
                        }
                        .flatActionButton(height: 30)
                        .disabled(isCloudSyncing)

                        Button {
                            openICloudFolder()
                        } label: {
                            Label("打开目录", systemImage: "folder")
                        }
                        .flatActionButton(height: 30)
                    }
                }

                if let cloudSyncMessage {
                    rowDivider
                    HStack {
                        Text(cloudSyncMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(cloudSyncMessage.contains("失败") ? palette.error : palette.textSecondary)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                }
            }

            sectionHeader("本地数据")

            settingsGroup {
                PreferenceRow(
                    title: "数据库存储位置",
                    subtitle: storeURL?.path ?? "内存书库"
                ) {
                    if let storeURL {
                        Button("复制路径") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(storeURL.path, forType: .string)
                            dataActionMessage = "已复制数据库路径"
                        }
                        .flatActionButton(height: 30)
                    }
                }

                rowDivider

                PreferenceRow(
                    title: "自动增量备份",
                    subtitle: "本地保留 7 天备份（当前已有 \(backupCount) 个快照，启动及每 6 小时自动执行）"
                ) {
                    HStack(spacing: 8) {
                        Button("打开备份目录") {
                            if let url = AutoBackupService.latestBackupURL()?.deletingLastPathComponent() {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .flatActionButton(height: 30)

                        .disabled(backupCount == 0)
                        Toggle("自动增量备份", isOn: $autoBackupEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(palette.accent)
                    }
                }

                rowDivider

                PreferenceRow(title: "手动备份与恢复") {
                    HStack(spacing: 8) {
                        Button("立即备份") {
                            backupDatabase()
                        }
                        .flatActionButton(height: 30)

                        Button("恢复备份") {
                            restoreDatabase()
                        }
                        .flatActionButton(height: 30)

                    }
                }
                rowDivider
                PreferenceRow(title: "导出与检查", subtitle: "导出全库 Markdown 文档或检查数据完整性") {
                    HStack(spacing: 8) {
                        Button("导出全部") { exportAllData() }.flatActionButton(height: 30)
                        Button {
                            healthReport = DataHealthCheckService.runFullCheck(books: appVM.books, allNotes: appVM.allNotes)
                        } label: {
                            Label("健康自检", systemImage: "stethoscope")
                        }
                        .flatActionButton(height: 30)
                    }
                }

                if let dataActionMessage {
                    rowDivider
                    HStack {
                        Text(dataActionMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(dataActionMessage.contains("失败") ? palette.error : palette.textSecondary)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                }
            }

            if let healthReport {
                Divider()
                PreferenceRow(title: "健康自检  ·  \(healthReport.issues.count) 个问题",
                    subtitle: "\(healthReport.totalBooks) 本书，\(healthReport.totalNotes) 条笔记。无归属 \(healthReport.byCategory[.orphan]?.count ?? 0) 条，重复 \(healthReport.byCategory[.duplicate]?.count ?? 0) 条。") {
                    Text(healthReport.summary.error > 0 ? "存在错误" : "未发现错误")
                        .foregroundStyle(healthReport.summary.error > 0 ? palette.warning : palette.success)
                }
            }
        }
    }

    // MARK: - Tab 4: 通用设置

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("外观")
            ThemeSwitcher(store: ThemeStore.shared).padding(.bottom, 16)
            sectionHeader("导出")
            settingsGroup {
                PreferenceRow(title: "默认文件格式") {
                    Picker("导出格式", selection: $defaultExportFormat) {
                        ForEach(ExportFormat.allCases) { format in
                            Text(format.title).tag(format.title)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu).buttonStyle(.borderless)
                    .onAppear {
                        if !ExportFormat.allCases.contains(where: { $0.title == defaultExportFormat }) {
                            defaultExportFormat = "Markdown"
                        }
                    }
                    .frame(width: 136)
                }
            }

            sectionHeader("关于")

            settingsGroup {
                PreferenceRow(
                    title: "树懒书摘 v\(version)",
                    subtitle: updateStatusMessage ?? "从 GitHub 官方发布页检查最新版本与变更日志"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            checkForUpdates()
                        } label: {
                            Label("检查更新", systemImage: "arrow.clockwise")
                        }
                        .flatActionButton(.accent, height: 30)
                        .disabled(isCheckingUpdate)

                        Button {
                            NSWorkspace.shared.open(latestReleaseURL ?? AppUpdateService.releasesURL)
                        } label: {
                            Label("打开发布页", systemImage: "safari")
                        }
                        .flatActionButton(height: 30)
                    }
                }
            }
        }
    }

    // MARK: - 分组与设置项

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rowDivider: some View { Divider().opacity(0.6) }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(WorkspaceLayout.section).foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - 内部逻辑方法

    private var selectedAIProvider: AIProvider {
        AIProvider(rawValue: aiProviderRaw) ?? .openAI
    }

    private var storeURL: URL? {
        guard let config = modelContext.container.configurations.first, !config.isStoredInMemoryOnly else { return nil }
        return config.url
    }

    private var modelContainer: ModelContainer { modelContext.container }

    private func exportAllData() {
        let markdown = MarkdownExporter().exportAllBooks(
            SafePersistence.fetch(modelContext, FetchDescriptor<Book>(), label: "exportAllData")
        )
        guard !markdown.isEmpty else {
            dataActionMessage = "没有可导出的笔记。"
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "weread-notes-\(Date().shortString).md"
        panel.prompt = "导出"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try markdown.data(using: .utf8)?.write(to: url)
            dataActionMessage = "已导出到 \(url.lastPathComponent)。"
        } catch {
            dataActionMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func backupDatabase() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.data]
        panel.nameFieldStringValue = "weread-backup-\(Date().shortString).sqlite"
        panel.prompt = "备份"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        do {
            let source = try AutoBackupService.prepare(modelContainer)
            try SQLiteSnapshot.save(from: source, to: destURL)
            dataActionMessage = "数据库已备份并校验：\(destURL.lastPathComponent)"
        } catch {
            dataActionMessage = "备份失败：\(error.localizedDescription)"
        }
    }

    private func restoreDatabase() {
        guard let destURL = storeURL else {
            dataActionMessage = "找不到数据库文件位置。"
            return
        }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.data]
        panel.message = "选择之前备份的 .sqlite 文件"
        panel.prompt = "恢复"

        guard panel.runModal() == .OK, let sourceURL = panel.url else { return }

        let confirm = NSAlert()
        confirm.messageText = "下次启动时恢复书摘库？"
        confirm.informativeText = "将用 \(sourceURL.lastPathComponent) 替换整个书摘库。恢复前自动保存原库副本。"
        confirm.addButton(withTitle: "取消")
        confirm.addButton(withTitle: "确认恢复")
        guard confirm.runModal() == .alertSecondButtonReturn else { return }
        do {
            try modelContext.save()
            let count = try LibraryStore.stage(sourceURL, for: destURL)
            dataActionMessage = "已验证 \(count) 条记录，退出并重开应用即可恢复。"
        } catch {
            dataActionMessage = "恢复失败：\(error.localizedDescription)"
        }
    }

    private func uploadToICloud(mode: ICloudSyncService.UploadMode = .manual) {
        isCloudSyncing = true
        do {
            let summary = try ICloudSyncService.upload(books: appVM.books, mode: mode)
            cloudSnapshotDate = ICloudSyncService.latestSnapshotDate()
            cloudSyncMessage = "已上传 \(summary.notesCreated) 条笔记到 iCloud。"
        } catch ICloudSyncService.SyncError.confirmationRequired(let revision) {
            pendingRevision = revision
        } catch {
            cloudSyncMessage = "上传失败：\(error.localizedDescription)"
        }
        isCloudSyncing = false
    }

    private func downloadFromICloud() {
        isCloudSyncing = true
        Task {
            do {
                let summary = try await ICloudSyncService.download(container: modelContainer)
                appVM.refreshBooks(context: modelContext)
                cloudSnapshotDate = ICloudSyncService.latestSnapshotDate()
                cloudSyncMessage = summary.message
            } catch {
                cloudSyncMessage = "拉取失败：\(error.localizedDescription)"
            }
            isCloudSyncing = false
        }
    }

    private func openICloudFolder() {
        do {
            NSWorkspace.shared.open(try ICloudSyncService.cloudDirectory())
        } catch {
            cloudSyncMessage = "打开失败：\(error.localizedDescription)"
        }
    }

    private func checkForUpdates() {
        isCheckingUpdate = true
        updateStatusMessage = "正在检查 GitHub 最新版本..."
        Task {
            do {
                let status = try await AppUpdateService.checkLatestRelease()
                switch status {
                case .upToDate(let version):
                    updateStatusMessage = "当前已是最新版本：\(version)。"
                    latestReleaseURL = nil
                case .available(let current, let latest):
                    updateStatusMessage = "发现新版本 \(latest.versionText)，当前版本 \(current)。可打开发布页下载。"
                    latestReleaseURL = latest.htmlURL
                }
            } catch {
                updateStatusMessage = UserFacingError.message(for: error, context: "检查更新")
            }
            isCheckingUpdate = false
        }
    }

    private func pasteInto(_ value: inout String) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            settingsMessage = "剪贴板里没有可粘贴的文本。"
            return
        }
        value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveWeReadKey() {
        do {
            try KeychainService.saveWeReadAPIKey(weReadAPIKey.trimmingCharacters(in: .whitespacesAndNewlines))
            weReadAPIKey = weReadAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            savedWeReadKey = weReadAPIKey
            autoSyncOnLaunch = false
            settingsMessage = "微信读书 Key 已保存。"
        } catch {
            settingsMessage = error.localizedDescription
        }
    }

    private func clearWeReadKey() {
        do {
            try KeychainService.deleteWeReadAPIKey()
            weReadAPIKey = ""
            savedWeReadKey = ""
            settingsMessage = "微信读书 Key 已清除。"
        } catch {
            settingsMessage = error.localizedDescription
        }
    }

    private func pasteAIKey(for provider: AIProvider) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            settingsMessage = "剪贴板里没有可粘贴的文本。"
            return
        }
        settingsMessage = nil
        aiKeys[provider] = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveAIKey(for provider: AIProvider) {
        do {
            try KeychainService.saveAPIKey((aiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
            savedAIKeys[provider] = (aiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            settingsMessage = "\(provider.label) Key 已保存。"
        } catch {
            settingsMessage = error.localizedDescription
        }
    }

    private func clearAIKey(for provider: AIProvider) {
        do {
            try KeychainService.deleteAPIKey(for: provider)
            aiKeys[provider] = ""
            savedAIKeys[provider] = ""
            settingsMessage = "\(provider.label) Key 已清除。"
        } catch {
            settingsMessage = error.localizedDescription
        }
    }

    private func modelBinding(for provider: AIProvider) -> Binding<String> {
        Binding(
            get: {
                switch provider {
                case .openAI: return openAIModel
                case .deepSeek: return deepSeekModel
                case .glm: return glmModel
                case .minimax: return minimaxModel
                case .aliyun: return aliyunModel
                case .ollama: return ollamaModel
                case .doubao: return doubaoModel
                }
            },
            set: { value in
                switch provider {
                case .openAI: openAIModel = value
                case .deepSeek: deepSeekModel = value
                case .glm: glmModel = value
                case .minimax: minimaxModel = value
                case .aliyun: aliyunModel = value
                case .ollama: ollamaModel = value
                case .doubao: doubaoModel = value
                }
            }
        )
    }
}
