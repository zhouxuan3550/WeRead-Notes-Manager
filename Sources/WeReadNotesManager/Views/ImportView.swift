import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @State private var pages: [URL] = []
    @State private var proof = false
    @State private var importResult: ImportResultSummary?
    @State private var isImporting = false
    @State private var apiKey = ""
    @State private var storedKey = ""
    @State private var loadedKey = false
    @State private var syncMessage: String?
    @State private var syncProgress: WeReadSyncProgress?
    @State private var syncTask: Task<Void, Never>?
    @State private var isDropTargeted = false
    @AppStorage("autoOpenAfterImport") private var autoOpenAfterImport = true
    @AppStorage("autoSyncOnLaunch") private var autoSyncOnLaunch = false
    @AppStorage("skipDuplicates") private var skipDuplicates = true
    @AppStorage("filterLowNoteBooksOnImport") private var filterLowNoteBooksOnImport = true
    @AppStorage("minNotesPerImportedBook") private var minNotesPerImportedBook = 5

    private var modelContainer: ModelContainer { modelContext.container }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let importResult {
                        resultPanel(importResult)
                        Divider()
                    }
                    weReadSkillPanel

                    Divider()

                    Button {
                        chooseFile(.general)
                    } label: {
                        Label("拖入 TXT、Markdown 或书页图片", systemImage: "tray.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(isDropTargeted ? palette.accentSoft : palette.surface,
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isImporting)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        !isImporting && handleDrop(providers: providers)
                    }

                    importMethod(
                        title: "微信读书文本备选",
                        subtitle: "从微信读书复制或导出的 TXT，支持章节、划线和想法",
                        icon: "book.pages",
                        buttonTitle: "选择 TXT",
                        kind: .wereadText
                    )

                    importMethod(
                        title: "通用文件",
                        subtitle: "导入 Markdown 或普通 TXT 笔记文件",
                        icon: "doc.text",
                        buttonTitle: "选择文件",
                        kind: .general
                    )

                    importMethod(
                        title: "纸书校对台",
                        subtitle: "多页图片或 PDF，本机识别、校对并合并跨页摘录",
                        icon: "camera.viewfinder",
                        buttonTitle: "识别图片",
                        kind: .ocr
                    )
                }
                .padding(20)
            }
        }
        .background(palette.background)
        .onAppear {
            guard !loadedKey else { return }
            loadedKey = true
            storedKey = KeychainService.loadWeReadAPIKey() ?? ""
            apiKey = storedKey.isEmpty ? (ProcessInfo.processInfo.environment["WEREAD_API_KEY"] ?? "") : storedKey
        }
        .sheet(isPresented: $proof) { OCRCaptureView(initialURLs: pages) }
        .onDisappear {
            cancelSync()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Label("导入笔记", systemImage: "square.and.arrow.down")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)
            Spacer()

            Button("关闭") {
                cancelSync()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(20)
    }

    private var weReadSkillPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 4) {
                    Text("微信读书 Skill 同步")
                        .font(.system(size: 15, weight: .semibold))
                    Text("通过 API Key 直接同步你的微信读书划线和想法")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()
            }

            SecureField("粘贴 wrk- 开头的 API Key", text: $apiKey)
                .textFieldStyle(.roundedBorder)
                .disabled(isImporting)

            HStack(spacing: 10) {
                Button {
                    pasteAPIKeyFromClipboard()
                } label: {
                    Label("粘贴 Key", systemImage: "doc.on.clipboard")
                }
                .flatActionButton(height: 32)
                .disabled(isImporting)

                Button {
                    guard saveAPIKey() else { return }
                    syncWeRead()
                } label: {
                    Label(isImporting ? "同步中..." : "同步微信读书笔记", systemImage: "arrow.triangle.2.circlepath")
                }
                .flatActionButton(.accent, height: 32)
                .disabled(isImporting || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("保存 Key") {
                    saveAPIKey()
                }
                .flatActionButton(height: 32)
                .disabled(isImporting || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                KeyRemoval(title: "微信读书 API Key", input: $apiKey, saved: storedKey, remove: clearAPIKey)
                    .disabled(isImporting)

                if isImporting {
                    Button("取消") {
                        cancelSync()
                    }
                    .flatActionButton(height: 32)
                }
            }

            if let syncMessage {
                Text(syncMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
            }

            if let syncProgress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(syncProgress.title)
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("\(Int(syncProgress.fractionCompleted * 100))%")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(palette.accent)
                    }
                    ProgressView(value: syncProgress.fractionCompleted)
                        .tint(palette.accent)
                    Text(syncProgress.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private func importMethod(
        title: String,
        subtitle: String,
        icon: String,
        buttonTitle: String,
        kind: ImportKind
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Button(buttonTitle) {
                chooseFile(kind)
            }
            .buttonStyle(TactileButtonStyle(isAccent: false, cornerRadius: 8, minHeight: 30))
            .disabled(isImporting)
        }
        .padding(.vertical, 4)
    }

    @State private var batchID: UUID?
    private func resultPanel(_ result: ImportResultSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(result.failedCount > 0 ? "导入有错误" : "导入完成", systemImage: result.failedCount > 0 ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(result.failedCount > 0 ? palette.warning : palette.success)
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(TactileButtonStyle(isAccent: true, cornerRadius: 6, minHeight: 28))
                .keyboardShortcut(.defaultAction)
            }

            if let batchID { BatchButton(id: batchID) }
            Text("\(result.sourceDisplayName) · \(result.fileName)")
                .font(.callout)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)

            HStack(spacing: 10) {
                syncMetric("新增", result.notesCreated, palette.success)
                syncMetric("更新", result.notesUpdated, palette.accent)
                syncMetric("重复", result.duplicatesSkipped, palette.textSecondary)
                syncMetric("跳过书籍", result.skippedLowNoteBooks.count, palette.textSecondary)
                syncMetric("失败", result.failedCount, result.failedCount > 0 ? palette.error : palette.textSecondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(result.message)
                    .foregroundStyle(palette.textSecondary)

                if !result.skippedLowNoteBooks.isEmpty {
                    Divider().opacity(0.35)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("已按规则屏蔽少量笔记书籍")
                            .font(.system(size: 12, weight: .semibold))
                        ForEach(Array(result.skippedLowNoteBooks.prefix(6).enumerated()), id: \.offset) { _, book in
                            Text(book.displayName)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        if result.skippedLowNoteBooks.count > 6 {
                            Text("还有 \(result.skippedLowNoteBooks.count - 6) 本未显示")
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
            .font(.system(size: 12))
        }
        .padding(.vertical, 4)
    }

    private func syncMetric(_ label: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func chooseFile(_ kind: ImportKind) {
        // OCR 类型走专门的视图
        if kind == .ocr {
            pages = []; proof = true
            return
        }

        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = kind.allowedContentTypes
        panel.message = kind.panelMessage
        panel.prompt = "导入"

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else {
            return
        }
        Task { await handleImport(url: url) }
    }

    @discardableResult
    private func saveAPIKey() -> Bool {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try KeychainService.saveWeReadAPIKey(key)
            UserDefaults.standard.removeObject(forKey: "wereadAPIKey")
            autoSyncOnLaunch = false
            storedKey = key
            apiKey = key
            syncMessage = "API Key 已保存到本机 Keychain。"
            return true
        } catch {
            syncMessage = error.localizedDescription
            return false
        }
    }

    private func clearAPIKey() {
        do {
            try KeychainService.deleteWeReadAPIKey()
            UserDefaults.standard.removeObject(forKey: "wereadAPIKey")
            apiKey = ""
            storedKey = ""
            syncMessage = "API Key 已清除。"
            syncProgress = nil
        } catch {
            syncMessage = error.localizedDescription
        }
    }

    private func pasteAPIKeyFromClipboard() {
        guard let clipboardText = NSPasteboard.general.string(forType: .string) else {
            syncMessage = "剪贴板里没有可粘贴的文本。"
            return
        }

        if let key = extractAPIKey(from: clipboardText) {
            apiKey = key
            syncMessage = "已粘贴，尚未保存。"
        } else {
            syncMessage = "没有在剪贴板文本中找到 wrk- 开头的 API Key。"
        }
    }

    private func extractAPIKey(from text: String) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = Self.apiKeyRegex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    /// 微信读书 API Key 提取正则，进程内预编译一次。
    private static let apiKeyRegex: NSRegularExpression = {
        try! NSRegularExpression(pattern: #"wrk-[A-Za-z0-9_-]+"#)
    }()

    private func syncWeRead() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            batchID = nil
            importResult = ImportResultSummary(
                fileName: "微信读书同步",
                source: "weread_skill",
                notesCreated: 0,
                duplicatesSkipped: 0,
                failedCount: 1,
                message: "请先填写微信读书 API Key。"
            )
            return
        }

        isImporting = true
        syncMessage = "正在连接微信读书并同步笔记..."
        importResult = nil
        syncProgress = WeReadSyncProgress(current: 0, total: 1, bookTitle: "读取笔记本")

        syncTask?.cancel()
        syncTask = Task {
            let coordinator = makeImportCoordinator()
            do {
                let summary = try await coordinator.syncWeRead(apiKey: key) { progress in
                    syncProgress = progress
                }
                batchID = summary.recordID
                appVM.lastBatchID = batchID
                importResult = ImportResultSummary(
                    fileName: summary.fileName,
                    source: summary.source,
                    notesCreated: summary.notesCreated,
                    notesUpdated: summary.notesUpdated,
                    duplicatesSkipped: summary.duplicatesSkipped,
                    failedCount: summary.failedCount,
                    message: summary.message,
                    skippedLowNoteBooks: summary.skippedLowNoteBooks
                )
                appVM.refreshBooks(context: modelContext)
                if autoOpenAfterImport, summary.notesCreated + summary.notesUpdated > 0, let book = latestVisibleBook {
                    appVM.selectedSidebarItem = .books
                    appVM.selectedBook = book
                    appVM.selectedNote = nil
                }
                syncMessage = "同步完成。"
                syncProgress = nil
                syncTask = nil
                isImporting = false
            } catch is CancellationError {
                importResult = nil
                syncMessage = "同步已取消。"
                syncProgress = nil
                syncTask = nil
                isImporting = false
            } catch {
                batchID = nil
                importResult = ImportResultSummary(
                    fileName: "微信读书同步",
                    source: "weread_skill",
                    notesCreated: 0,
                    duplicatesSkipped: 0,
                    failedCount: 1,
                    message: UserFacingError.message(for: error, context: "同步微信读书")
                )
                syncMessage = "同步失败。"
                syncProgress = nil
                syncTask = nil
                isImporting = false
            }
        }
    }

    private func cancelSync() {
        syncTask?.cancel()
        syncTask = nil
        if isImporting {
            isImporting = false
            syncProgress = nil
            syncMessage = "同步已取消。"
        }
    }

    private func handleImport(url: URL) async {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        isImporting = true
        defer { isImporting = false }

        let coordinator = makeImportCoordinator()
        do {
            let summary = try await coordinator.importFile(url)
            batchID = summary.recordID
            appVM.lastBatchID = batchID
            importResult = ImportResultSummary(
                fileName: summary.fileName,
                source: summary.source,
                notesCreated: summary.notesCreated,
                notesUpdated: summary.notesUpdated,
                duplicatesSkipped: summary.duplicatesSkipped,
                failedCount: summary.failedCount,
                message: summary.message,
                skippedLowNoteBooks: summary.skippedLowNoteBooks
            )
            appVM.refreshBooks(context: modelContext)
            if autoOpenAfterImport, summary.notesCreated + summary.notesUpdated > 0, let book = latestVisibleBook {
                appVM.selectedSidebarItem = .books
                appVM.selectedBook = book
                appVM.selectedNote = nil
            }
        } catch {
            batchID = nil
            importResult = ImportResultSummary(
                fileName: url.lastPathComponent,
                source: "unknown",
                notesCreated: 0,
                duplicatesSkipped: 0,
                failedCount: 1,
                message: UserFacingError.message(for: error, context: "导入文件")
            )
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        Task { @MainActor in
            var urls = [URL]()
            for item in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = item.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                }
                if let url { urls.append(url) }
            }
            guard let first = urls.first else { return }
            let images = urls.filter { ["png","jpg","jpeg","heic","tiff","webp","pdf"].contains($0.pathExtension.lowercased()) }
            if !images.isEmpty { pages = images; proof = true }
            else { await handleImport(url: first) }
        }
        return true
    }

    private func makeImportCoordinator() -> ImportCoordinator {
        ImportCoordinator(
            container: modelContainer,
            skipDuplicates: skipDuplicates,
            minNotesPerBook: filterLowNoteBooksOnImport ? minNotesPerImportedBook : 0
        )
    }

    private var latestVisibleBook: Book? {
        appVM.filteredBooks(
            filterLowNoteBooks: filterLowNoteBooksOnImport,
            minNotesPerBook: minNotesPerImportedBook
        )
        .sorted { ($0.lastImportedAt ?? $0.updatedAt) > ($1.lastImportedAt ?? $1.updatedAt) }
        .first
    }
}

private enum ImportKind {
    case wereadText
    case general
    case ocr

    var allowedContentTypes: [UTType] {
        switch self {
        case .wereadText:
            return [.plainText]
        case .general:
            return [.plainText, UTType(filenameExtension: "md")!, UTType(filenameExtension: "markdown")!]
        case .ocr:
            return [.image]
        }
    }

    var panelMessage: String {
        switch self {
        case .wereadText:
            return "选择从微信读书复制或导出的 TXT 文件"
        case .general:
            return "选择 Markdown 或 TXT 笔记文件"
        case .ocr:
            return "选择书页图片，AI 会自动识别划线和想法"
        }
    }
}

struct ImportResultSummary {
    let fileName: String
    let source: String
    let notesCreated: Int
    let notesUpdated: Int
    let duplicatesSkipped: Int
    let failedCount: Int
    let message: String
    let skippedLowNoteBooks: [SkippedImportBook]

    init(
        fileName: String,
        source: String,
        notesCreated: Int,
        notesUpdated: Int = 0,
        duplicatesSkipped: Int,
        failedCount: Int,
        message: String,
        skippedLowNoteBooks: [SkippedImportBook] = []
    ) {
        self.fileName = fileName
        self.source = source
        self.notesCreated = notesCreated
        self.notesUpdated = notesUpdated
        self.duplicatesSkipped = duplicatesSkipped
        self.failedCount = failedCount
        self.message = message
        self.skippedLowNoteBooks = skippedLowNoteBooks
    }

    var sourceDisplayName: String {
        switch source {
        case "weread_skill":
            return "微信读书 / Skill"
        case "markdown":
            return "Markdown"
        case "txt":
            return "TXT"
        default:
            return "未知"
        }
    }
}
