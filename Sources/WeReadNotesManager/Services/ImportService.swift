import Foundation
import SwiftData

struct ImportService {
    let modelContext: ModelContext
    let skipDuplicates: Bool

    init(modelContext: ModelContext, skipDuplicates: Bool = true) {
        self.modelContext = modelContext
        self.skipDuplicates = skipDuplicates
    }

    func importFile(_ url: URL) throws -> (record: ImportRecord, detail: String) {
        let importer = try ImportPipeline.selectImporter(for: url)
        return try importResult(
            importer.importNotes(from: url),
            fileName: url.lastPathComponent,
            fileType: url.pathExtension.lowercased(),
            sourceName: importer.sourceName
        )
    }

    func importResult(
        _ result: ImportResult,
        fileName: String,
        fileType: String,
        sourceName: String
    ) throws -> (record: ImportRecord, detail: String) {
        let (record, _) = try ImportWriter(modelContext: modelContext).persist(
            result, fileName: fileName, fileType: fileType, sourceName: sourceName,
            skipDuplicates: skipDuplicates, minNotesPerBook: 0
        )
        return (record, record.message ?? "导入完成")
    }
}

enum ImportError: Error, LocalizedError {
    case unsupportedFormat(String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "不支持的文件格式: .\(ext)。目前支持 Markdown (.md)、纯文本 (.txt) 和微信读书 Skill JSON (.json)。"
        case .parseFailed(let msg):
            return "解析失败：\(msg)"
        }
    }
}
