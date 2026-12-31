import Foundation
import SQLite3
import SwiftData

enum LibraryStore {
    static var schema: Schema {
        Schema([Book.self, ReadingNote.self, ImportRecord.self, Tag.self, BookSummary.self,
                AIGeneratedResult.self, TopicCluster.self, WritingCard.self, AIUsageRecord.self,
                ShareCardPreset.self, ReadingProject.self])
    }

    static func open(_ url: URL) throws -> ModelContainer {
        let schema = schema
        return try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        ])
    }

    // 扩展入口只读，首次升级留给主应用完成快照和迁移。
    static func shortcutStore(at url: URL = ModelConfiguration(schema: LibraryStore.schema).url) throws -> ModelContainer {
        guard FileManager.default.fileExists(atPath: url.path), try !SQLiteSnapshot.needsProjectMigration(url) else {
            throw StoreError.invalid
        }
        let schema = schema
        return try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        ])
    }

    private static func stagedURL(for store: URL) -> URL {
        store.appendingPathExtension("pending-restore")
    }

    // SwiftData 仍在使用原库时只生成独立快照，不替换打开的文件。
    static func stage(_ source: URL, for store: URL) throws -> Int {
        guard source.standardizedFileURL != store.standardizedFileURL else { throw StoreError.invalid }
        let staged = stagedURL(for: store)
        guard !FileManager.default.fileExists(atPath: staged.path) else { throw StoreError.pending }
        let scratch = store.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let candidate = scratch.appendingPathComponent("check.store")
        try SQLiteSnapshot.save(from: source, to: candidate)
        let test = try open(candidate)
        let count = try ModelContext(test).fetchCount(FetchDescriptor<ReadingNote>())
        guard count > 0 else { throw StoreError.empty }
        try SQLiteSnapshot.save(from: candidate, to: staged)
        return count
    }

    // 启动时才允许写回；SQLite 自身事务处理 WAL 和失败回滚。
    static func start(at store: URL, recoveryFolder: URL, report: (String) -> Void) throws -> ModelContainer {
        let staged = stagedURL(for: store)
        let fm = FileManager.default
        guard fm.fileExists(atPath: staged.path) else {
            if fm.fileExists(atPath: store.path), try SQLiteSnapshot.needsProjectMigration(store) {
                try fm.createDirectory(at: recoveryFolder, withIntermediateDirectories: true)
                let backup = recoveryFolder.appendingPathComponent("before-4.0-" + UUID().uuidString + ".sqlite")
                try SQLiteSnapshot.save(from: store, to: backup)
            }
            return try open(store)
        }
        // 新位置没有原库需要回滚，先校验待恢复的独立快照，再移入目标位置。
        if !fm.fileExists(atPath: store.path) {
            guard !["-wal", "-shm", "-journal"].contains(where: { fm.fileExists(atPath: store.path + $0) })
            else { throw StoreError.invalid }
            try SQLiteSnapshot.validate(staged, requireNotes: true)
            try fm.moveItem(at: staged, to: store)
            let restored = try open(store)
            report("已从备份恢复书摘。")
            return restored
        }
        let identity = UUID().uuidString
        let candidate = store.deletingLastPathComponent().appendingPathComponent("restore-" + identity)
        let rollback = recoveryFolder.appendingPathComponent("before-restore-" + identity + ".sqlite")
        do {
            try fm.moveItem(at: staged, to: candidate)
            try fm.createDirectory(at: recoveryFolder, withIntermediateDirectories: true)
            try SQLiteSnapshot.save(from: store, to: rollback)
            try SQLiteSnapshot.copy(from: candidate, into: store, requireNotes: true)
        } catch {
            report("恢复失败，保留原书摘库：" + error.localizedDescription)
            return try open(store)
        }
        do {
            let container = try open(store)
            try? fm.removeItem(at: candidate)
            report("已恢复书摘。恢复前的数据库保存在 " + rollback.path)
            return container
        } catch {
            try SQLiteSnapshot.copy(from: rollback, into: store)
            report("备份无法加载，已还原原书摘库。")
            return try open(store)
        }
    }
}

enum StoreError: LocalizedError {
    case invalid, empty, pending, sqlite(String)
    var errorDescription: String? {
        switch self {
        case .invalid: return "请选择完整的树懒书摘数据库备份。"
        case .empty: return "备份没有笔记，已拒绝覆盖现有数据。"
        case .pending: return "已有待恢复的备份，请先重新启动应用。"
        case .sqlite(let message): return "数据库操作失败：" + message
        }
    }
}

enum SQLiteSnapshot {
    static func save(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        guard source.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath(),
              !["-wal", "-shm", "-journal"].contains(where: { source.path + $0 == destination.path })
        else { throw StoreError.invalid }
        let folder = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let temp = folder.appendingPathComponent("snapshot.sqlite")
        try copy(from: source, into: temp)
        // 快照必须可单文件只读打开，不依赖同目录的 WAL/SHM。
        try withDB(temp, flags: SQLITE_OPEN_READWRITE) { db in
            guard try scalar(db, "PRAGMA journal_mode=DELETE") == "delete" else { throw StoreError.invalid }
        }
        try validate(temp)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: destination)
        }
    }

    static func needsProjectMigration(_ url: URL) throws -> Bool {
        var missing = false
        try withDB(url, flags: SQLITE_OPEN_READONLY) { db in
            missing = try scalar(db, "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='ZREADINGPROJECT'") == "0"
        }
        return missing
    }

    fileprivate static func validate(_ url: URL, requireNotes: Bool = false) throws {
        try withDB(url, flags: SQLITE_OPEN_READONLY) { db in
            guard try scalar(db, "PRAGMA integrity_check") == "ok",
                  try scalar(db, "SELECT COUNT(*) FROM Z_METADATA") == "1"
            else { throw StoreError.invalid }
            let count = try scalar(db, "SELECT COUNT(*) FROM ZREADINGNOTE")
            if requireNotes && count == "0" { throw StoreError.empty }
            _ = try scalar(db, "SELECT COUNT(*) FROM ZBOOK")
        }
    }

    static func copy(from source: URL, into destination: URL, requireNotes: Bool = false) throws {
        try validate(source)
        try withDB(source, flags: SQLITE_OPEN_READONLY) { src in
            if requireNotes, try scalar(src, "SELECT COUNT(*) FROM ZREADINGNOTE") == "0" {
                throw StoreError.empty
            }
            try withDB(destination, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) { dst in
                guard let op = sqlite3_backup_init(dst, "main", src, "main") else {
                    throw StoreError.sqlite(String(cString: sqlite3_errmsg(dst)))
                }
                let result = sqlite3_backup_step(op, -1)
                let finish = sqlite3_backup_finish(op)
                guard result == SQLITE_DONE, finish == SQLITE_OK else {
                    throw StoreError.sqlite(String(cString: sqlite3_errmsg(dst)))
                }
            }
        }
    }

    private static func withDB(_ url: URL, flags: Int32, _ body: (OpaquePointer) throws -> Void) throws {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK,
              let db = handle else { throw StoreError.invalid }
        sqlite3_busy_timeout(db, 2000)
        do { try body(db) } catch StoreError.sqlite(let reason) {
            throw StoreError.sqlite(url.lastPathComponent + ": " + reason)
        }
    }

    private static func scalar(_ db: OpaquePointer, _ sql: String) throws -> String {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let value = sqlite3_column_text(statement, 0)
        else { throw StoreError.sqlite(sql + ": " + String(cString: sqlite3_errmsg(db))) }
        return String(cString: value)
    }
}
