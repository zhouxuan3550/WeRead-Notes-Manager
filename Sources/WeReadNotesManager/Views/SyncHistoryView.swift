import SwiftData
import SwiftUI

struct SyncHistoryView: View {
    @Environment(\.themePalette) private var palette
    @Query(sort: \ImportRecord.importedAt, order: .reverse) private var records: [ImportRecord]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if records.isEmpty {
                ContentUnavailableView("暂无同步历史", systemImage: "clock.arrow.circlepath", description: Text("同步微信读书或导入文件后会自动记录"))
            } else {
                List(records) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(record.sourceDisplayName, systemImage: record.source == "weread_skill" ? "sparkles" : "doc.text")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text(record.importedAt.shortString)
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Text(record.fileName)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                        HStack(spacing: 16) {
                            metric("新增", record.notesCreated, palette.success)
                            metric("更新", record.notesUpdated, palette.accent)
                            metric("重复", record.duplicatesSkipped, palette.textSecondary)
                            metric("失败", record.failedCount, record.failedCount > 0 ? palette.error : palette.textSecondary)
                            metric("新书", record.booksCreated, palette.textSecondary)
                            if record.changes != nil { BatchButton(id: record.id) }
                        }
                        if let message = record.message, !message.isEmpty {
                            Text(message)
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .foregroundStyle(palette.textPrimary)
        .background(palette.background)
    }

    private var header: some View {
        HStack {
            Label("同步历史", systemImage: "clock.arrow.circlepath")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.textPrimary, palette.accent)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func metric(_ title: String, _ value: Int, _ color: Color) -> some View {
        Text("\(title) \(value)")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color)
            .monospacedDigit()
    }
}

private extension ImportRecord {
    var sourceDisplayName: String {
        switch source {
        case "weread_skill": return "微信读书同步"
        case "markdown": return "Markdown 导入"
        case "txt": return "TXT 导入"
        default: return source
        }
    }
}
