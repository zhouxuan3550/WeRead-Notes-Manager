import SwiftUI
import UniformTypeIdentifiers

struct ExportView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var palette

    @State private var vault = false
    @State private var exportScope: ExportScope = .all
    @State private var exportFormat: ExportFormat = ExportFormat.allCases.first {
        $0.title == UserDefaults.standard.string(forKey: "defaultExportFormat")
    } ?? .markdown
    @State private var template: NoteTemplate = .readingReport
    @State private var exportPackage = ExportPackage(data: Data(), contentType: .data, filename: "weread-notes")
    @State private var isExporting = false
    @State private var exportSuccess = false
    @State private var exportError: String?

    @AppStorage("customNoteExportTemplate") private var customTemplate = """
    > {{quote}}

    我的想法：
    {{thought}}

    {{book}} · {{chapter}} · {{location}}
    """

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("导出笔记", systemImage: "square.and.arrow.up")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 16) {
                Picker("范围", selection: $exportScope) {
                    ForEach(availableScopes) { scope in
                        Label(scope.title, systemImage: scope.systemImage).tag(scope)
                    }
                }
                .help(exportScope.subtitle)

                Picker("格式", selection: $exportFormat) {
                    ForEach(ExportFormat.allCases) { format in
                        Label(format.title, systemImage: format.systemImage).tag(format)
                    }
                }
            }
            .pickerStyle(.menu)

            Picker("模板", selection: $template) {
                ForEach(NoteTemplate.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .help(template.subtitle)

            if template == .custom {
                customTemplateEditor
            }

            HStack {
                Label(previewTitle, systemImage: "doc.text.magnifyingglass")
                    .font(.headline)
                    .lineLimit(1)
                    .help(previewTitle)
                Spacer()
                Text("\(notesToExport.count) 条笔记 · \(bookCount) 本书")
                    .font(.callout)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
            }

            ScrollView {
                Text(previewText)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .frame(maxHeight: .infinity)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("内容预览")

            HStack {
                Spacer()
                Button("更新 Markdown 书库…") { vault = true }.disabled(appVM.allNotes.isEmpty)
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("导出 \(exportFormat.title)", action: prepareExport)
                    .keyboardShortcut(.defaultAction)
                    .disabled(notesToExport.isEmpty)
            }
        }
        .padding(20)
        .background(palette.background)
        .sheet(isPresented: $vault) { VaultView() }
        .fileExporter(
            isPresented: $isExporting,
            document: BinaryExportDocument(data: exportPackage.data, type: exportPackage.contentType),
            contentType: exportPackage.contentType,
            defaultFilename: exportPackage.filename
        ) { result in
            switch result {
            case .success:
                exportSuccess = true
            case .failure(let error):
                exportError = error.localizedDescription
            }
        }
        .alert("导出成功", isPresented: $exportSuccess) {
            Button("好") { dismiss() }
        }
        .alert("导出失败", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(exportError ?? "")
        }
    }

    private var customTemplateEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $customTemplate)
                .font(palette.monoFont)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 98)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel("自定义模板")

            Text("占位符：{{book}} {{author}} {{chapter}} {{quote}} {{thought}} {{location}} {{date}} {{favorite}} {{reviewCount}}")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func prepareExport() {
        do {
            let builder = ExportDocumentBuilder(
                notes: notesToExport,
                format: exportFormat,
                template: template,
                customTemplate: customTemplate,
                baseFilename: baseFilename
            )
            exportPackage = try builder.build()
            isExporting = true
        } catch {
            exportError = error.localizedDescription
        }
    }

    private var availableScopes: [ExportScope] {
        var scopes: [ExportScope] = [.all, .favorites, .unreviewed]
        if appVM.selectedBook != nil {
            scopes.append(.currentBook)
        }
        return scopes
    }

    private var notesToExport: [ReadingNote] {
        switch exportScope {
        case .favorites:
            return appVM.allNotes.filter { !$0.isInTrash && $0.isFavorite }
        case .unreviewed:
            return appVM.allNotes.filter { !$0.isInTrash && !$0.isReviewed }
        case .currentBook:
            return appVM.selectedBook?.activeNotes ?? []
        case .all:
            return appVM.allNotes.filter { !$0.isInTrash }
        }
    }

    private var bookCount: Int {
        Set(notesToExport.compactMap { $0.book?.id }).count
    }

    private var previewTitle: String {
        switch exportScope {
        case .all: return "全部书摘"
        case .favorites: return "收藏书摘"
        case .unreviewed: return "待复习书摘"
        case .currentBook: return appVM.selectedBook?.title ?? "当前书籍"
        }
    }

    private var previewText: String {
        let sampleNotes = Array(notesToExport.prefix(8))
        guard !sampleNotes.isEmpty else {
            return "暂无可导出的笔记。"
        }
        return ExportDocumentBuilder(
            notes: sampleNotes,
            format: exportFormat == .obsidian ? .markdown : exportFormat,
            template: template,
            customTemplate: customTemplate,
            baseFilename: baseFilename
        )
        .renderPreview()
    }

    private var baseFilename: String {
        let scope = previewTitle
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        return "\(scope)-\(DateFormatter.fileDayStamp.string(from: Date()))"
    }
}

private enum ExportScope: String, CaseIterable, Identifiable {
    case all
    case favorites
    case unreviewed
    case currentBook

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部笔记"
        case .favorites: return "收藏笔记"
        case .unreviewed: return "未复习笔记"
        case .currentBook: return "当前书籍"
        }
    }

    var subtitle: String {
        switch self {
        case .all: return "完整导出你的书摘库"
        case .favorites: return "只导出标星内容"
        case .unreviewed: return "整理成复习资料"
        case .currentBook: return "围绕正在阅读的书"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "tray.full"
        case .favorites: return "star"
        case .unreviewed: return "calendar"
        case .currentBook: return "book"
        }
    }
}

private extension ExportDocumentBuilder {
    func renderPreview() -> String {
        let packageMarkdown = (try? ExportDocumentBuilder(
            notes: notes,
            format: .markdown,
            template: template,
            customTemplate: customTemplate,
            baseFilename: baseFilename
        ).build().data)
        return packageMarkdown.flatMap { String(data: $0, encoding: .utf8) } ?? "预览生成失败。"
    }
}
