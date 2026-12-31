import AppKit
import SwiftUI
import SwiftData

// MARK: - 设置分栏定义

enum SettingsTab: String, CaseIterable, Identifiable {
    case sync = "同步与导入"
    case weRead = "微信读书 API"
    case ai = "AI 智能"
    case data = "数据与备份"
    case general = "通用设置"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .sync: return "arrow.triangle.2.circlepath"
        case .weRead: return "key.fill"
        case .ai: return "brain"
        case .data: return "externaldrive"
        case .general: return "gearshape"
        }
    }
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

    @State private var selectedTab: SettingsTab = .sync
    @State private var weReadAPIKey = KeychainService.loadWeReadAPIKey() ?? ""
    @State private var aiKeys: [AIProvider: String] = Dictionary(
        uniqueKeysWithValues: AIProvider.allCases.map { ($0, KeychainService.loadAPIKey(for: $0) ?? "") }
    )

    @State private var settingsMessage: String?
    @State private var dataActionMessage: String?
    @State private var cloudSyncMessage: String?
    @State private var pendingRevision: String?
    @State private var isCloudSyncing = false
    @State private var isCheckingUpdate = false
    @State private var updateStatusMessage: String?
    @State private var latestReleaseURL: URL?
    @State private var cloudSnapshotDate: Date? = ICloudSyncService.latestSnapshotDate()
    @State private var backupCount: Int = AutoBackupService.listBackups().count
    @State private var healthReport: HealthReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("设置", systemImage: "gearshape")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 20)
                .padding(.top, 14)

            topTabBar
                .padding(.horizontal, 20)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 20) {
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
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 680, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.background)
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

    private var topTabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let selected = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 5) {
                        Label(tab.rawValue, systemImage: tab.icon)
                        if shouldShowBadge(for: tab) {
                            Image(systemName: "exclamationmark.circle")
                                .foregroundStyle(palette.warning)
                                .accessibilityLabel("未配置")
                        }
                    }
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background(selected ? palette.selectionBackground : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func shouldShowBadge(for tab: SettingsTab) -> Bool {
        switch tab {
        case .weRead:
            return weReadAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .ai:
            return aiKeys.values.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .sync, .data, .general:
            return false
        }
    }

    // MARK: - Tab 1: 同步与导入

    private var syncTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("微信读书同步与导入配置")

            settingsGroup {
                settingsRow(
                    title: "导入时跳过重复笔记",
                    subtitle: "比对笔记内容哈希指纹，本地已有的划线自动忽略，防止重复累积"
                ) {
                    Toggle("导入时跳过重复笔记", isOn: $skipDuplicates)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                settingsRow(
                    title: "屏蔽少量笔记书籍",
                    subtitle: "少于设定条数（当前：\(minNotesPerImportedBook) 条）的试读或略读书籍不导入书架"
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

                settingsRow(
                    title: "导入后自动打开书籍",
                    subtitle: "每次同步或导入完成后，主视图自动定位并打开最新更新的书籍"
                ) {
                    Toggle("导入后自动打开书籍", isOn: $autoOpenAfterImport)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                settingsRow(
                    title: "启动同步策略",
                    subtitle: "默认不开启启动静默同步，避免频繁阻塞使用；可在首页或侧栏随时按需发起"
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.accent)
                        Text("按需触发")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }

            Toggle("每天 21:00 提醒我同步微信读书", isOn: $syncReminder)
                .onChange(of: syncReminder) { _, enabled in
                    if enabled { BackgroundSyncService.shared.scheduleNextSync() }
                    else { BackgroundSyncService.shared.cancelReminder() }
                }
            sectionHeader("文件与外部书摘导入")

            settingsGroup {
                settingsRow(
                    title: "支持从外部文件导入划线",
                    subtitle: "支持导入 Markdown、TXT 及微信读书应用直接导出的文本笔记文件"
                ) {
                    Button {
                        appVM.showImportPanel = true
                    } label: {
                        Label("前往导入面板", systemImage: "square.and.arrow.down")
                    }
                    .flatActionButton(height: 30)
                }
            }
        }
    }

    // MARK: - Tab 2: 微信读书 API

    private var weReadTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("微信读书开发者授权与凭据")

            settingsGroup {
                settingsRow(
                    title: "微信读书 API Key (wrk-Token / Cookie)",
                    subtitle: "密钥将加密存储于系统钥匙串中，仅在发起云端同步时与微信读书交互"
                ) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(weReadAPIKey.isEmpty ? palette.warning : palette.success)
                            .frame(width: 6, height: 6)
                        Text(weReadAPIKey.isEmpty ? "未配置" : "已绑定")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(weReadAPIKey.isEmpty ? palette.warning : palette.textSecondary)
                    }
                }

                rowDivider

                VStack(alignment: .leading, spacing: 10) {
                    SecureField("wrk- 开头的 API Key 或 Cookie 凭据", text: $weReadAPIKey)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 8) {
                        Button {
                            pasteInto(&weReadAPIKey)
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                        }
                        .flatActionButton(height: 30)

                        Button {
                            saveWeReadKey()
                        } label: {
                            Label("保存凭据", systemImage: "key")
                        }
                        .flatActionButton(.accent, height: 30)
                        .disabled(weReadAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !weReadAPIKey.isEmpty {
                            Button("清除") {
                                clearWeReadKey()
                            }
                            .flatActionButton(height: 30)
                        }

                        Spacer()

                        if let settingsMessage {
                            Text(settingsMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.accent)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }

            sectionHeader("获取凭据指南")

            settingsGroup {
                settingsRow(
                    title: "如何获取微信读书凭据？",
                    subtitle: "在电脑浏览器登录微信读书网页版（weread.qq.com），按 F12 打开开发者工具，在 Application -> Cookies 中复制 wr_skey 或网络请求头中的 wrk- Token，粘贴保存即可。"
                ) {
                    Button {
                        if let url = URL(string: "https://weread.qq.com") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("打开微信读书网页版", systemImage: "safari")
                    }
                    .flatActionButton(height: 30)
                }
            }
        }
    }

    // MARK: - Tab 3: AI 智能

    private var aiTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("AI 服务")

            settingsGroup {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("AI 服务商", selection: $aiProviderRaw) {
                        ForEach(AIProvider.allCases) { provider in
                            Text(provider.label).tag(provider.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: aiProviderRaw) { settingsMessage = nil }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }

            sectionHeader("模型配置")
            if selectedAIProvider == .ollama {
                settingsGroup {
                    settingsRow(title: "本机 Ollama", subtitle: "127.0.0.1:11434 · 使用已下载的本地模型，无需 API Key") {
                        TextField(AIProvider.ollama.defaultModel, text: $ollamaModel)
                            .frame(width: 180)
                    }
                }
            } else {
                cloudModelControls
            }
            sectionHeader("用量与隐私")
            settingsGroup {
                AssistantPreferences(provider: selectedAIProvider).id(selectedAIProvider)
            }
        }
    }

    private var cloudModelControls: some View {
        Group {

            settingsGroup {
                settingsRow(
                    title: "\(selectedAIProvider.label) API Key",
                    subtitle: "保存在本地系统钥匙串，用于 AI 智能助手与深度对话"
                ) {
                    let hasKey = !(aiKeys[selectedAIProvider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    HStack(spacing: 6) {
                        Circle()
                            .fill(hasKey ? palette.success : palette.warning)
                            .frame(width: 6, height: 6)
                        Text(hasKey ? "已配置" : "未设置")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(hasKey ? palette.textSecondary : palette.warning)
                    }
                }

                rowDivider

                VStack(alignment: .leading, spacing: 12) {
                    SecureField(selectedAIProvider.keyPlaceholder, text: Binding(
                        get: { aiKeys[selectedAIProvider] ?? "" },
                        set: { aiKeys[selectedAIProvider] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    HStack(spacing: 12) {
                        Text("模型名称")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)

                        TextField(selectedAIProvider.defaultModel, text: modelBinding(for: selectedAIProvider))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 170)

                        Spacer()

                        Button {
                            pasteAIKey(for: selectedAIProvider)
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                        }
                        .flatActionButton(height: 30)

                        Button {
                            saveAIKey(for: selectedAIProvider)
                        } label: {
                            Label("保存配置", systemImage: "key")
                        }
                        .flatActionButton(.accent, height: 30)
                        .disabled((aiKeys[selectedAIProvider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !(aiKeys[selectedAIProvider] ?? "").isEmpty {
                            Button("清除") {
                                clearAIKey(for: selectedAIProvider)
                            }
                            .flatActionButton(height: 30)
                        }
                    }

                    if let settingsMessage {
                        Text(settingsMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.accent)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
        }
    }

    // MARK: - Tab 3: 数据与备份

    private var dataTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("云端快照同步 (iCloud Drive)")

            settingsGroup {
                settingsRow(
                    title: "启动时自动上传快照",
                    subtitle: "启动时写入个人 iCloud Drive。快照为可读 JSON，应用不另行加密。"
                ) {
                    Toggle("启动时自动上传快照", isOn: $iCloudSnapshotSyncEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(palette.accent)
                }

                rowDivider

                settingsRow(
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
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }

            sectionHeader("本地数据库与安全维护")

            settingsGroup {
                settingsRow(
                    title: "数据库存储位置",
                    subtitle: storeURL?.path ?? "由 SwiftData 托管于应用沙盒中"
                ) {
                    if let storeURL {
                        Button("复制路径") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(storeURL.path, forType: .string)
                            dataActionMessage = "已复制数据库路径"
                        }
                        .flatActionButton(height: 28)
                    }
                }

                rowDivider

                settingsRow(
                    title: "自动增量备份",
                    subtitle: "本地保留 7 天备份（当前已有 \(backupCount) 个快照，启动及每 6 小时自动执行）"
                ) {
                    HStack(spacing: 8) {
                        Button("打开备份目录") {
                            if let url = AutoBackupService.latestBackupURL()?.deletingLastPathComponent() {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .flatActionButton(height: 28)

                        Toggle("自动增量备份", isOn: $autoBackupEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(palette.accent)
                    }
                }

                rowDivider

                settingsRow(
                    title: "数据导出与维护",
                    subtitle: "一键导出全库 Markdown 文档、手动备份/还原数据库，或执行完整自检"
                ) {
                    HStack(spacing: 8) {
                        Button("导出全部") {
                            exportAllData()
                        }
                        .flatActionButton(height: 28)

                        Button("立即备份") {
                            backupDatabase()
                        }
                        .flatActionButton(height: 28)

                        Button("恢复备份") {
                            restoreDatabase()
                        }
                        .flatActionButton(height: 28)

                        Button {
                            healthReport = DataHealthCheckService.runFullCheck(books: appVM.books, allNotes: appVM.allNotes)
                        } label: {
                            Label("健康自检", systemImage: "stethoscope")
                        }
                        .flatActionButton(.accent, height: 28)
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
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }

            if let healthReport {
                AsciiDataHudView(
                    title: "数据库健康自检",
                    lines: [
                        ("笔记", "\(healthReport.totalNotes)"),
                        ("书籍", "\(healthReport.totalBooks)"),
                        ("发现问题", "\(healthReport.issues.count)"),
                        ("无归属笔记", "\(healthReport.byCategory[.orphan]?.count ?? 0)"),
                        ("重复笔记", "\(healthReport.byCategory[.duplicate]?.count ?? 0)"),
                        ("状态", healthReport.summary.error > 0 ? "存在错误" : "未发现错误")
                    ],
                    accentColor: healthReport.summary.error > 0 ? palette.warning : palette.success
                )
            }
        }
    }

    // MARK: - Tab 4: 通用设置

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionHeader("界面视觉主题")

            settingsGroup {
                VStack(alignment: .leading, spacing: 14) {
                    ThemeSwitcher(store: ThemeStore.shared)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }

            sectionHeader("默认导出格式偏好")

            settingsGroup {
                settingsRow(
                    title: "默认导出文档格式",
                    subtitle: "单本书籍或书摘卡片在执行一键导出时优先采用的文件格式"
                ) {
                    Picker("导出格式", selection: $defaultExportFormat) {
                        ForEach(ExportFormat.allCases) { format in
                            Text(format.title).tag(format.title)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .onAppear {
                        if !ExportFormat.allCases.contains(where: { $0.title == defaultExportFormat }) {
                            defaultExportFormat = "Markdown"
                        }
                    }
                    .frame(width: 136)
                }
            }

            sectionHeader("关于树懒书摘与版本更新")

            settingsGroup {
                settingsRow(
                    title: "树懒书摘 v\(AppUpdateService.currentVersion)",
                    subtitle: updateStatusMessage ?? "从 GitHub 官方发布页检查最新版本与变更日志"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            checkForUpdates()
                        } label: {
                            Label("检查更新", systemImage: "arrow.clockwise")
                        }
                        .flatActionButton(.accent, height: 28)
                        .disabled(isCheckingUpdate)

                        Button {
                            NSWorkspace.shared.open(latestReleaseURL ?? AppUpdateService.releasesURL)
                        } label: {
                            Label("打开发布页", systemImage: "safari")
                        }
                        .flatActionButton(height: 28)
                    }
                }
            }
        }
    }

    // MARK: - 分组与设置项

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var rowDivider: some View {
        Divider()
            .opacity(0.35)
            .padding(.horizontal, 18)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, -8)
    }

    // MARK: - 内部逻辑方法

    private var selectedAIProvider: AIProvider {
        AIProvider(rawValue: aiProviderRaw) ?? .openAI
    }

    private var storeURL: URL? {
        modelContext.container.configurations.first?.url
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
        aiKeys[provider] = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveAIKey(for provider: AIProvider) {
        do {
            try KeychainService.saveAPIKey((aiKeys[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
            settingsMessage = "\(provider.label) Key 已保存。"
        } catch {
            settingsMessage = error.localizedDescription
        }
    }

    private func clearAIKey(for provider: AIProvider) {
        do {
            try KeychainService.deleteAPIKey(for: provider)
            aiKeys[provider] = ""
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
