import CryptoKit
import Foundation
import SwiftData

struct CloudSyncSummary: Sendable {
    let books: Int
    let notesCreated: Int
    let notesUpdated: Int
    let fileURL: URL?

    var message: String {
        if notesCreated == 0 && notesUpdated == 0 {
            return "iCloud 已是最新，没有新增笔记。"
        }
        return "iCloud 同步完成，新增 \(notesCreated) 条，更新 \(notesUpdated) 条。"
    }
}

enum ICloudSyncService {
    private static let folderName = "树懒书摘"
    private static let snapshotFileName = "library-snapshot.json"
    private static let revisionKey = "iCloudSnapshotRevision"

    enum UploadMode {
        case automatic, manual, confirmed(String)
    }

    enum SyncError: LocalizedError {
        case empty, unavailable, conflict, unsupported, confirmationRequired(String)

        var errorDescription: String? {
            switch self {
            case .empty: return "没有可上传的非示例笔记。"
            case .unavailable: return "iCloud Drive 不可用，或快照尚未下载完成。"
            case .conflict: return "云端快照已变化或本地数据不完整，请先拉取合并。"
            case .unsupported: return "不支持此快照版本，请更新应用。"
            case .confirmationRequired: return "已有云端快照。确认后会先保留原文件副本，再用本地快照覆盖。"
            }
        }
    }

    static func cloudDirectory() throws -> URL {
        let fm = FileManager.default
        let base: URL
        if let container = fm.url(forUbiquityContainerIdentifier: nil) {
            base = container.appendingPathComponent("Documents", isDirectory: true)
        } else {
            base = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            guard fm.fileExists(atPath: base.path) else { throw SyncError.unavailable }
        }
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func snapshotURL() throws -> URL {
        try cloudDirectory().appendingPathComponent(snapshotFileName)
    }

    static func latestSnapshotDate() -> Date? {
        guard let url = try? snapshotURL() else { return nil }
        return try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func upload(books: [Book], mode: UploadMode = .manual) throws -> CloudSyncSummary {
        try upload(books: books, mode: mode, to: snapshotURL(), defaults: .standard)
    }

    static func upload(books: [Book], mode: UploadMode, to url: URL, defaults: UserDefaults) throws -> CloudSyncSummary {
        let snapshot = LibraryCloudSnapshot(books: books)
        guard !snapshot.books.isEmpty else { throw SyncError.empty }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // v2 使用 Date 原生精度，避免同一秒内的多次编辑被当作同一版。
        encoder.dateEncodingStrategy = .deferredToDate
        let data = try encoder.encode(snapshot)
        try coordinate(url, writing: true) { file in
            let original: Data?
            do {
                original = try read(file)
            } catch CocoaError.fileReadNoSuchFile {
                original = nil
            }
            if let original {
                let revision = fingerprint(original)
                switch mode {
                case .manual:
                    throw SyncError.confirmationRequired(revision)
                case .confirmed(let expected):
                    guard revision == expected else { throw SyncError.conflict }
                    let backup = file.deletingLastPathComponent()
                        .appendingPathComponent("library-snapshot-backup-\(UUID().uuidString).json")
                    try original.write(to: backup, options: .withoutOverwriting)
                case .automatic:
                    guard defaults.string(forKey: revisionKey) == revision else { throw SyncError.conflict }
                    let remote = try decode(original)
                    if snapshot.books == remote.books { return }
                    guard snapshot.covers(remote) else { throw SyncError.conflict }
                }
                try data.write(to: file, options: .atomic)
            } else {
                if case .confirmed = mode { throw SyncError.conflict }
                if case .automatic = mode, defaults.object(forKey: revisionKey) != nil { throw SyncError.conflict }
                try data.write(to: file, options: .withoutOverwriting)
            }
            defaults.set(fingerprint(data), forKey: revisionKey)
            defaults.set(Date(), forKey: "iCloudLastUploadAt")
        }
        return CloudSyncSummary(
            books: snapshot.books.count,
            notesCreated: snapshot.books.reduce(0) { $0 + $1.notes.count },
            notesUpdated: 0,
            fileURL: url
        )
    }

    static func download(container: ModelContainer) async throws -> CloudSyncSummary {
        try await download(container: container, from: snapshotURL(), defaults: .standard)
    }

    static func download(container: ModelContainer, from url: URL, defaults: UserDefaults) async throws -> CloudSyncSummary {
        let data = try coordinate(url, writing: false, read)
        let snapshot = try decode(data)
        let actor = CloudSnapshotImportActor(modelContainer: container)
        let summary = try await actor.merge(snapshot)
        defaults.set(fingerprint(data), forKey: revisionKey)
        defaults.set(Date(), forKey: "iCloudLastDownloadAt")
        return CloudSyncSummary(
            books: summary.books,
            notesCreated: summary.notesCreated,
            notesUpdated: summary.notesUpdated,
            fileURL: url
        )
    }

    private static func fingerprint(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }

    private static func decode(_ data: Data) throws -> LibraryCloudSnapshot {
        struct Header: Decodable { let version: Int }
        let decoder = JSONDecoder()
        switch try decoder.decode(Header.self, from: data).version {
        case 1: decoder.dateDecodingStrategy = .iso8601
        case 2: decoder.dateDecodingStrategy = .deferredToDate
        default: throw SyncError.unsupported
        }
        return try decoder.decode(LibraryCloudSnapshot.self, from: data)
    }

    private static func read(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemDownloadingStatusKey])
        if info.ubiquitousItemHasUnresolvedConflicts == true { throw SyncError.conflict }
        if let status = info.ubiquitousItemDownloadingStatus, status != .current {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
            throw SyncError.unavailable
        }
        return try Data(contentsOf: url)
    }

    // 在同一次文件协调中检查版本并替换，避免确认期间或检查后误覆盖其他设备的修改。
    private static func coordinate<T>(_ url: URL, writing: Bool, _ body: (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        var error: NSError?
        var result: Result<T, Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &error) { file in
                result = Result { try body(file) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, error: &error) { file in
                result = Result { try body(file) }
            }
        }
        if let error { throw error }
        guard let result else { throw SyncError.unavailable }
        return try result.get()
    }
}

struct LibraryCloudSnapshot: Codable {
    let version: Int
    let exportedAt: Date
    let books: [CloudBook]

    init(version: Int = 1, exportedAt: Date = Date(), books: [CloudBook]) {
        self.version = version
        self.exportedAt = exportedAt
        self.books = books
    }

    init(books: [Book]) {
        self.version = 2
        self.exportedAt = Date()
        self.books = books
            .map(CloudBook.init(book:))
            .filter { !$0.notes.isEmpty }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var notes: [CloudNote] { books.flatMap(\.notes) }

    // 两台设备分别导入时 UUID 不同。仅允许双端都唯一、非空的来源标识作为后备。
    func sharedUniqueHashes(with local: [String]) -> Set<String> {
        func unique(_ keys: [String]) -> Set<String> {
            var seen = Set<String>()
            var duplicates = Set<String>()
            for key in keys where !key.isEmpty {
                if !seen.insert(key).inserted { duplicates.insert(key) }
            }
            return seen.subtracting(duplicates)
        }
        return unique(notes.map(\.sourceHash)).intersection(unique(local))
    }

    func covers(_ remote: Self) -> Bool {
        let current = notes
        let shared = remote.sharedUniqueHashes(with: current.map(\.sourceHash))
        var local = [UUID: CloudNote]()
        var byHash = [String: CloudNote]()
        for note in current {
            local[note.id] = note
            if shared.contains(note.sourceHash) { byHash[note.sourceHash] = note }
        }
        var matched = Set<UUID>()
        return remote.notes.allSatisfy { note in
            guard var candidate = local[note.id] ?? byHash[note.sourceHash],
                  matched.insert(candidate.id).inserted else { return false }
            candidate.id = note.id
            guard candidate.userNote == note.userNote || note.userNote?.isEmpty != false ||
                    candidate.userNote?.contains(note.userNote ?? "") == true else { return false }
            guard (candidate.lastReviewedAt ?? .distantPast) >= (note.lastReviewedAt ?? .distantPast) else { return false }
            return candidate.updatedAt > note.updatedAt || candidate == note
        }
    }
}

struct CloudBook: Codable, Equatable {
    let id: UUID
    let title: String
    let author: String?
    let coverPath: String?
    let coverURL: String?
    let createdAt: Date
    let updatedAt: Date
    let lastImportedAt: Date?
    let notes: [CloudNote]

    init(book: Book) {
        id = book.id
        title = book.title
        author = book.author
        coverPath = book.coverPath
        coverURL = book.coverURL
        createdAt = book.createdAt
        updatedAt = book.updatedAt
        lastImportedAt = book.lastImportedAt
        notes = book.notes
            .filter { !$0.isInTrash && !$0.sourceHash.hasPrefix("sample-hash") && $0.source != "sample" }
            .map(CloudNote.init(note:))
            .sorted { ($0.createdAt ?? $0.importedAt) < ($1.createdAt ?? $1.importedAt) }
    }
}

struct CloudTag: Codable, Equatable {
    let name: String
    let colorHex: String?
    let createdAt: Date
}

struct CloudNote: Codable, Equatable {
    var id: UUID
    let chapter: String?
    let highlight: String
    let userNote: String?
    let location: String?
    let createdAt: Date?
    let importedAt: Date
    let updatedAt: Date
    let isFavorite: Bool
    let isReviewed: Bool
    let reviewCount: Int
    let lastReviewedAt: Date?
    let source: String
    let sourceID: String?
    let sourceURL: String?
    let noteKind: String?
    let sourceHash: String
    let easeFactor: Double
    let intervalDays: Int
    let repetitions: Int
    let nextReviewAt: Date?
    let tags: [CloudTag]?

    init(note: ReadingNote) {
        id = note.id
        chapter = note.chapter
        highlight = note.highlight
        userNote = note.userNote
        location = note.location
        createdAt = note.createdAt
        importedAt = note.importedAt
        updatedAt = note.updatedAt
        isFavorite = note.isFavorite
        isReviewed = note.isReviewed
        reviewCount = note.reviewCount
        lastReviewedAt = note.lastReviewedAt
        source = note.source
        sourceID = note.sourceID
        sourceURL = note.sourceURL
        noteKind = note.noteKind
        sourceHash = note.sourceHash
        easeFactor = note.easeFactor
        intervalDays = note.intervalDays
        repetitions = note.repetitions
        nextReviewAt = note.nextReviewAt
        tags = note.tags.map { CloudTag(name: $0.name, colorHex: $0.colorHex, createdAt: $0.createdAt) }
            .sorted { $0.name < $1.name }
    }
}

@ModelActor
actor CloudSnapshotImportActor {
    struct MergeResult: Sendable {
        let books: Int
        let notesCreated: Int
        let notesUpdated: Int
    }

    func merge(_ snapshot: LibraryCloudSnapshot) throws -> MergeResult {
        let books = try modelContext.fetch(FetchDescriptor<Book>())
        let notes = try modelContext.fetch(FetchDescriptor<ReadingNote>())
        let tags = try modelContext.fetch(FetchDescriptor<Tag>())
        var bookCache = [String: Book]()
        var booksByID = [UUID: Book]()
        var byID = [UUID: ReadingNote]()
        let shared = snapshot.sharedUniqueHashes(with: notes.map(\.sourceHash))
        var byHash = [String: ReadingNote]()
        var tagCache = [String: Tag]()
        for book in books {
            booksByID[book.id] = book
            bookCache[bookKey(title: book.title, author: book.author)] = book
        }
        for note in notes {
            byID[note.id] = note
            if shared.contains(note.sourceHash) { byHash[note.sourceHash] = note }
        }
        for tag in tags { tagCache[tag.id] = tag }
        var notesCreated = 0
        var notesUpdated = 0

        for cloudBook in snapshot.books {
            let book = booksByID[cloudBook.id] ?? findOrCreateBook(cloudBook, cache: &bookCache)
            booksByID[cloudBook.id] = book
            book.author = book.author ?? cloudBook.author
            book.coverURL = book.coverURL ?? cloudBook.coverURL
            book.coverPath = book.coverPath ?? cloudBook.coverPath
            for cloudNote in cloudBook.notes {
                let note: ReadingNote
                if let existing = byID[cloudNote.id] ?? byHash[cloudNote.sourceHash] {
                    guard !existing.isInTrash else { continue }
                    if cloudNote.updatedAt <= existing.updatedAt {
                        if mergeIndependentFields(cloudNote, into: existing) { notesUpdated += 1 }
                        continue
                    }
                    if byHash[existing.sourceHash] === existing { byHash[existing.sourceHash] = nil }
                    note = existing
                    notesUpdated += 1
                } else {
                    note = ReadingNote(id: cloudNote.id, highlight: cloudNote.highlight)
                    modelContext.insert(note)
                    notesCreated += 1
                }
                apply(cloudNote, to: note, book: book)
                if let cloudTags = cloudNote.tags {
                    note.tags = resolveTags(cloudTags, cache: &tagCache)
                }
                byID[note.id] = note
                if shared.contains(note.sourceHash) { byHash[note.sourceHash] = note }
            }
            book.updatedAt = max(book.updatedAt, cloudBook.updatedAt)
            if let imported = cloudBook.lastImportedAt {
                book.lastImportedAt = max(imported, book.lastImportedAt ?? imported)
            }
        }

        try modelContext.save()
        return MergeResult(books: snapshot.books.count, notesCreated: notesCreated, notesUpdated: notesUpdated)
    }

    private func resolveTags(_ tags: [CloudTag], cache: inout [String: Tag]) -> [Tag] {
        var seen = Set<String>()
        return tags.compactMap { item in
            let id = Tag.normalize(name: item.name)
            guard !id.isEmpty, seen.insert(id).inserted else { return nil }
            if let existing = cache[id] {
                if existing.colorHex == nil { existing.colorHex = item.colorHex }
                return existing
            }
            let tag = Tag(name: id, colorHex: item.colorHex, createdAt: item.createdAt)
            modelContext.insert(tag)
            cache[id] = tag
            return tag
        }
    }

    private func findOrCreateBook(_ cloudBook: CloudBook, cache: inout [String: Book]) -> Book {
        let key = bookKey(title: cloudBook.title, author: cloudBook.author)
        if let existing = cache[key] { return existing }

        let book = Book(
            id: cloudBook.id,
            title: cloudBook.title,
            author: cloudBook.author,
            coverPath: cloudBook.coverPath,
            coverURL: cloudBook.coverURL,
            createdAt: cloudBook.createdAt,
            updatedAt: cloudBook.updatedAt,
            lastImportedAt: cloudBook.lastImportedAt
        )
        modelContext.insert(book)
        cache[key] = book
        return book
    }

    // 旧版快照没有独立的批注时间。保留双方不同的批注，不能让一次复习清掉正文。
    private func mergeIndependentFields(_ remote: CloudNote, into note: ReadingNote) -> Bool {
        var changed = false
        if let other = remote.userNote, !other.isEmpty {
            let local = note.userNote ?? ""
            if !local.contains(other) {
                note.userNote = local.isEmpty || other.contains(local) ? other : local + "\n\n" + other
                changed = true
            }
        }
        if (remote.lastReviewedAt ?? .distantPast) > (note.lastReviewedAt ?? .distantPast) {
            note.reviewCount = max(note.reviewCount, remote.reviewCount)
            note.lastReviewedAt = remote.lastReviewedAt
            note.isReviewed = remote.isReviewed
            note.intervalDays = remote.intervalDays
            note.easeFactor = remote.easeFactor
            note.nextReviewAt = remote.nextReviewAt
            note.repetitions = remote.repetitions
            changed = true
        }
        if changed { note.updatedAt = max(note.updatedAt, remote.updatedAt, Date()) }
        return changed
    }

    private func apply(_ cloudNote: CloudNote, to note: ReadingNote, book: Book) {
        let local = CloudNote(note: note)
        note.book = book
        note.chapter = cloudNote.chapter
        note.highlight = cloudNote.highlight
        note.userNote = cloudNote.userNote
        note.location = cloudNote.location
        note.createdAt = cloudNote.createdAt
        note.importedAt = cloudNote.importedAt
        note.updatedAt = cloudNote.updatedAt
        note.isFavorite = cloudNote.isFavorite
        note.isReviewed = cloudNote.isReviewed
        note.reviewCount = cloudNote.reviewCount
        note.lastReviewedAt = cloudNote.lastReviewedAt
        note.source = cloudNote.source
        note.sourceID = cloudNote.sourceID
        note.sourceHash = cloudNote.sourceHash
        note.sourceURL = cloudNote.sourceURL
        note.noteKind = cloudNote.noteKind ?? note.noteKind
        note.easeFactor = cloudNote.easeFactor
        note.intervalDays = cloudNote.intervalDays
        note.repetitions = cloudNote.repetitions
        note.nextReviewAt = cloudNote.nextReviewAt
        _ = mergeIndependentFields(local, into: note)
    }

    private func bookKey(title: String, author: String?) -> String {
        "\(title.normalizedForHash())|\((author ?? "").normalizedForHash())"
    }
}
