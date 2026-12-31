import Foundation
import SwiftData
import os

/// 仅在快照校验成功后滚动清理自动备份。
enum AutoBackupService {
    private static let logger = Logger(subsystem: "com.weread.notesmanager", category: "backup")
    private static let retentionDays: Int = 7
    private static let intervalBetweenBackups: TimeInterval = 6 * 3600
    private static let lastBackupKey = "AutoBackupService.lastBackupAt"

    /// 触发备份（如果距上次备份超过阈值）。
    @MainActor
    static func runIfNeeded(container: ModelContainer, defaults: UserDefaults = .standard) async {
        guard defaults.object(forKey: "autoBackupEnabled") as? Bool ?? true else { return }
        let now = Date()
        if let last = defaults.object(forKey: lastBackupKey) as? Date,
           now.timeIntervalSince(last) < intervalBetweenBackups {
            return
        }
        do {
            let source = try prepare(container)
            try await Task.detached(priority: .utility) {
                _ = try performBackup(source)
                purgeExpired()
            }.value
            defaults.set(now, forKey: lastBackupKey)
        } catch {
            AppLog.error("自动备份失败", error: error, category: .general)
        }
    }

    /// 强制立即备份一次（用户点击"立即备份"时）。
    @discardableResult
    @MainActor
    static func backupNow(container: ModelContainer) throws -> URL? {
        let url = try performBackup(prepare(container))
        UserDefaults.standard.set(Date(), forKey: lastBackupKey)
        return url
    }

    /// 清理过期备份。
    static func purgeExpired() {
        let fm = FileManager.default
        guard let dir = backupDirectoryURL() else { return }
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86400)
        for file in files where file.pathExtension == "sqlite" && file.lastPathComponent.hasPrefix("weread-backup-") {
            let modDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modDate < cutoff {
                try? fm.removeItem(at: file)
                logger.info("删除过期备份 \(file.lastPathComponent, privacy: .public)")
            }
        }
    }

    /// 列出所有备份文件，按时间倒序。
    static func listBackups() -> [URL] {
        let fm = FileManager.default
        guard let dir = backupDirectoryURL(),
              let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "sqlite" }
            .sorted { lhs, rhs in
                let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return l > r
            }
    }

    static func latestBackupURL() -> URL? {
        listBackups().first
    }

    // MARK: - Private

    @MainActor
    static func prepare(_ container: ModelContainer) throws -> URL {
        guard let source = container.configurations.first?.url else { throw AutoBackupError.noDatabaseConfigured }
        try container.mainContext.save()
        return source
    }

    private static func performBackup(_ source: URL) throws -> URL {
        let dir = try ensureBackupDirectory()
        let stamp = DateFormatter.fileDayStamp.string(from: Date())
        let url = dir.appendingPathComponent("weread-backup-\(stamp)-\(UUID().uuidString.prefix(8)).sqlite")
        try SQLiteSnapshot.save(from: source, to: url)
        return url
    }

    static func backupDirectoryURL() -> URL? {
        let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base?.appendingPathComponent("WeReadNotesManager/Backups", isDirectory: true)
    }

    @discardableResult
    private static func ensureBackupDirectory() throws -> URL {
        guard let dir = backupDirectoryURL() else {
            throw AutoBackupError.cannotResolveBackupDirectory
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

enum AutoBackupError: LocalizedError {
    case noDatabaseConfigured
    case databaseFileNotFound(String)
    case cannotResolveBackupDirectory

    var errorDescription: String? {
        switch self {
        case .noDatabaseConfigured:
            return "找不到数据库配置。"
        case .databaseFileNotFound(let path):
            return "数据库文件不存在：\(path)"
        case .cannotResolveBackupDirectory:
            return "无法解析备份目录路径。"
        }
    }
}
