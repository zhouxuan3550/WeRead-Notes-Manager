import Foundation
import SwiftData

// MARK: - 纯函数解析层（同步）

/// 解析层的纯函数接口。可以独立于 SwiftData 单测。
enum ImportPipeline {
    /// 根据 URL 后缀选择 Importer 并解析。
    static func parse(url: URL) throws -> ImportResult {
        let importer = try selectImporter(for: url)
        return try importer.importNotes(from: url)
    }

    static func parse(_ data: Data, fileType: String, fileName: String) throws -> ImportResult {
        // 同步辅助：用于 API 调用结果直接传入。
        // 注意：API 调用结果是 ImportResult，本函数主要提供给 importer 的扩展点。
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        return try parse(url: tempURL)
    }

    static func selectImporter(for url: URL) throws -> NoteImporter {
        let ext = url.pathExtension.lowercased()
        let candidates: [NoteImporter]
        switch ext {
        case "json":
            candidates = [WeReadSkillImporter()]
        case "md", "markdown":
            candidates = [MarkdownNoteImporter()]
        case "txt":
            candidates = [WeReadSkillImporter(), TXTNoteImporter()]
        default:
            throw ImportError.unsupportedFormat(ext)
        }
        if let importer = candidates.first(where: { $0.canImport(fileURL: url) }) {
            return importer
        }
        throw ImportError.unsupportedFormat(ext)
    }
}

// MARK: - 后台落库 Actor

/// 后台落库 Actor，把所有 `modelContext.save()` 放到独立线程。
///
/// 之前 `ImportService.importResult` 在 `MainActor.run` 中跑，会阻塞 UI。
/// 用 `@ModelActor` 创建独立的 ModelContext（与 View 持有的 context 隔离），
/// 因此在 actor 内的所有 `context.insert / context.save` 都不再争抢主线程。
@ModelActor
actor NoteImportActor {
    /// 把解析结果落库，返回普通值快照。
    func persist(
        _ result: ImportResult,
        fileName: String,
        fileType: String,
        sourceName: String,
        skipDuplicates: Bool = true,
        minNotesPerBook: Int = 0
    ) throws -> PersistedImportSummary {
        let (record, skipped) = try ImportWriter(modelContext: modelContext).persist(
            result, fileName: fileName, fileType: fileType, sourceName: sourceName,
            skipDuplicates: skipDuplicates, minNotesPerBook: minNotesPerBook
        )
        return PersistedImportSummary(record).withSkippedLowNoteBooks(skipped)
    }
}

struct ImportWriter {
    let modelContext: ModelContext

    func persist(
        _ result: ImportResult,
        fileName: String,
        fileType: String,
        sourceName: String,
        skipDuplicates: Bool,
        minNotesPerBook: Int,
        exceptions: Set<String> = BookRule.exceptions
    ) throws -> (ImportRecord, [SkippedImportBook]) {
        var entries = result.failures.map(BatchEntry.init)
        var booksCreated = 0
        var notesCreated = 0
        var notesUpdated = 0
        var conflicts = 0
        var duplicatesSkipped = 0
        let failedCount = result.failures.count
        let bookNoteCounts = Self.bookNoteCounts(for: result.notes)
        let allowedBookKeys = Set(bookNoteCounts.compactMap { key, count in
            minNotesPerBook > 0 && count < minNotesPerBook && !exceptions.contains(key) ? nil : key
        })
        let skippedBookCount = minNotesPerBook > 0
            ? bookNoteCounts.count - allowedBookKeys.count
            : 0
        let lowCountNotesSkipped = minNotesPerBook > 0
            ? result.notes.filter { !allowedBookKeys.contains($0.filterKey) }.count
            : 0
        let skippedLowNoteBooks = minNotesPerBook > 0
            ? Self.skippedLowNoteBooks(from: result.notes, counts: bookNoteCounts, allowed: allowedBookKeys)
            : []

        var index = NoteIndex()
        if skipDuplicates {
            for note in try modelContext.fetch(FetchDescriptor<ReadingNote>()) {
                index.insert(note)
            }
        }
        var previous: [String: Data]?
        var digests: [String: Data] = [:]
        var bookCache = try buildBookCache()

        // 先把 result.books 里独立的书插入并入缓存
        for importedBook in result.books {
            if minNotesPerBook > 0,
               !allowedBookKeys.contains(BookRule.key(importedBook.title, importedBook.author, importedBook.remoteID)) {
                continue
            }
            let (_, created) = findOrCreateBook(
                title: importedBook.title,
                author: importedBook.author,
                coverURL: importedBook.coverURL, remoteID: importedBook.remoteID,
                cache: &bookCache
            )
            if created {
                booksCreated += 1
            }
        }

        for importedNote in result.notes {
            if minNotesPerBook > 0,
               !allowedBookKeys.contains(importedNote.filterKey) {
                entries.append(BatchEntry(.filtered, importedNote, nil, "不足 \(minNotesPerBook) 条"))
                continue
            }

            let hash = HashService.generateHash(
                source: importedNote.source,
                sourceID: importedNote.sourceID,
                bookTitle: importedNote.bookTitle,
                author: importedNote.author,
                chapter: importedNote.chapter,
                highlight: importedNote.highlight,
                userNote: importedNote.userNote,
                location: importedNote.location
            )

            if skipDuplicates, let existing = index.match(importedNote, hash: hash) {
                guard importedNote.sourceID?.isEmpty == false, !existing.isInTrash,
                      needsUpdate(existing, from: importedNote) else {
                    entries.append(BatchEntry(.same, importedNote, existing.id))
                    duplicatesSkipped += 1
                    continue
                }
                let key = existing.id.uuidString
                if digests[key] == nil && previous == nil { previous = try loadDigests() }
                let baseline = digests[key] ?? previous?[key]
                // 旧库无摘要，两个默认时间戳在初始化时分别生成。
                let edited = try baseline.map { try HashService.contentDigest(existing) != $0 }
                    ?? (existing.updatedAt.timeIntervalSince(existing.importedAt) > 0.001)
                guard !edited else {
                    entries.append(BatchEntry(.kept, importedNote, existing.id, "检测到本地编辑，未覆盖"))
                    conflicts += 1
                    continue
                }
                update(existing, from: importedNote)
                digests[key] = try HashService.contentDigest(existing)
                entries.append(BatchEntry(.changed, importedNote, existing.id))
                notesUpdated += 1
                continue
            }

            let (book, created) = findOrCreateBook(
                title: importedNote.bookTitle,
                author: importedNote.author, remoteID: importedNote.remoteID,
                cache: &bookCache
            )
            if created {
                booksCreated += 1
            }
            let note = ReadingNote(
                book: book,
                chapter: importedNote.chapter,
                highlight: importedNote.highlight,
                userNote: importedNote.userNote,
                location: importedNote.location,
                createdAt: importedNote.createdAt,
                source: importedNote.source,
                sourceID: importedNote.sourceID,
                sourceURL: importedNote.sourceURL,
                noteKind: importedNote.noteKind,
                sourceHash: hash
            )
            book.notes.append(note)
            if skipDuplicates { index.insert(note) }
            if importedNote.sourceID?.isEmpty == false {
                digests[note.id.uuidString] = try HashService.contentDigest(note)
            }
            book.lastImportedAt = Date()
            book.updatedAt = Date()
            entries.append(BatchEntry(.added, importedNote, note.id))
            notesCreated += 1
        }

        let record = ImportRecord(
            fileName: fileName,
            fileType: fileType,
            source: sourceName,
            booksCreated: booksCreated,
            notesCreated: notesCreated,
            notesUpdated: notesUpdated,
            duplicatesSkipped: duplicatesSkipped,
            failedCount: failedCount,
            message: Self.makeDetail(
                notesCreated: notesCreated,
                notesUpdated: notesUpdated,
                conflicts: conflicts,
                duplicatesSkipped: duplicatesSkipped,
                lowCountNotesSkipped: lowCountNotesSkipped,
                skippedBookCount: skippedBookCount,
                minNotesPerBook: minNotesPerBook,
                failures: result.failures
            ) + (result.notice.map { "。\($0)" } ?? "")
        )
        record.changes = try JSONEncoder().encode(entries)
        if !digests.isEmpty { record.contentDigests = try JSONEncoder().encode(digests) }
        modelContext.insert(record)
        try modelContext.save()

        return (record, skippedLowNoteBooks)
    }

    private func needsUpdate(_ note: ReadingNote, from value: ImportedNote) -> Bool {
        note.highlight != value.highlight || note.userNote != value.userNote
            || note.chapter != value.chapter || note.location != value.location
            || note.noteKind != value.noteKind
            || (value.sourceURL != nil && note.sourceURL != value.sourceURL)
            || (value.createdAt != nil && note.createdAt != value.createdAt)
    }

    private func update(_ note: ReadingNote, from value: ImportedNote) {
        note.highlight = value.highlight
        note.userNote = value.userNote
        note.chapter = value.chapter
        note.location = value.location
        note.noteKind = value.noteKind
        note.sourceURL = value.sourceURL ?? note.sourceURL
        note.createdAt = value.createdAt ?? note.createdAt
        note.updatedAt = Date()
        note.book?.lastImportedAt = note.updatedAt
        note.book?.updatedAt = note.updatedAt
    }

    private func loadDigests() throws -> [String: Data] {
        let records = try modelContext.fetch(FetchDescriptor<ImportRecord>(
            predicate: #Predicate { $0.contentDigests != nil },
            sortBy: [SortDescriptor(\.importedAt, order: .reverse)]
        ))
        var digests: [String: Data] = [:]
        for record in records {
            guard let data = record.contentDigests else { continue }
            digests.merge(try JSONDecoder().decode([String: Data].self, from: data)) { latest, _ in latest }
        }
        return digests
    }

    private func buildBookCache() throws -> [String: Book] {
        let descriptor = FetchDescriptor<Book>()
        let books = try modelContext.fetch(descriptor)
        var cache: [String: Book] = [:]
        cache.reserveCapacity(books.count)
        for book in books {
            cache[book.filterKey] = book
        }
        return cache
    }

    private func findOrCreateBook(
        title: String,
        author: String?,
        coverURL: String? = nil, remoteID: String? = nil,
        cache: inout [String: Book]
    ) -> (Book, Bool) {
        let key = BookRule.key(title, author, remoteID)
        if let existing = cache[key] {
            var changed = false
            if existing.author == nil, let author {
                existing.author = author
                changed = true
            }
            if existing.coverURL == nil, let coverURL {
                existing.coverURL = coverURL
                changed = true
            }
            if changed { existing.updatedAt = Date() }
            return (existing, false)
        }
        let book = Book(title: title, author: author, coverURL: coverURL)
        book.remoteID = remoteID
        modelContext.insert(book)
        cache[key] = book
        return (book, true)
    }

    private static func bookNoteCounts(for notes: [ImportedNote]) -> [String: Int] {
        Dictionary(grouping: notes) { note in
            note.filterKey
        }
        .mapValues(\.count)
    }

    private static func skippedLowNoteBooks(
        from notes: [ImportedNote],
        counts: [String: Int],
        allowed: Set<String>
    ) -> [SkippedImportBook] {
        var seen: Set<String> = []
        return notes.compactMap { note in
            let key = note.filterKey
            guard let count = counts[key], !allowed.contains(key), !seen.contains(key) else {
                return nil
            }
            seen.insert(key)
            return SkippedImportBook(title: note.bookTitle, author: note.author, noteCount: count)
        }
        .sorted { lhs, rhs in
            if lhs.noteCount != rhs.noteCount { return lhs.noteCount < rhs.noteCount }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    private static func makeDetail(
        notesCreated: Int,
        notesUpdated: Int,
        conflicts: Int,
        duplicatesSkipped: Int,
        lowCountNotesSkipped: Int,
        skippedBookCount: Int,
        minNotesPerBook: Int,
        failures: [ImportFailure]
    ) -> String {
        var detail = "成功导入 \(notesCreated) 条笔记"
        if notesUpdated > 0 { detail += "，更新 \(notesUpdated) 条" }
        if conflicts > 0 { detail += "，保留 \(conflicts) 条本地编辑" }
        if duplicatesSkipped > 0 {
            detail += "，跳过 \(duplicatesSkipped) 条重复"
        }
        if minNotesPerBook > 0, lowCountNotesSkipped > 0 {
            detail += "，屏蔽 \(skippedBookCount) 本少于 \(minNotesPerBook) 条笔记的书（\(lowCountNotesSkipped) 条笔记）"
        }
        if !failures.isEmpty {
            detail += "，\(failures.count) 条解析失败"
            let reasons = failures.prefix(2).map { failure in
                if let lineNumber = failure.lineNumber {
                    return "第 \(lineNumber) 行：\(failure.reason)"
                }
                return failure.reason
            }
            detail += "。\(reasons.joined(separator: "；"))"
        }
        return detail
    }
}

private struct NoteIndex {
    private struct Identity: Hashable {
        let source: String
        let id: String
    }

    private var byID: [Identity: ReadingNote] = [:]
    private var byHash: [String: ReadingNote] = [:]
    private var byRange: [String: [ReadingNote]] = [:]

    mutating func insert(_ note: ReadingNote) {
        guard let id = note.sourceID, !id.isEmpty else {
            byHash[note.sourceHash] = note
            return
        }
        byID[Identity(source: note.source, id: id)] = note
        if note.source == "weread_skill", id.hasPrefix("merged:") || id.hasPrefix("bookmark:"),
           let range = note.location, !range.isEmpty {
            byRange[range, default: []].append(note)
        }
    }

    func match(_ value: ImportedNote, hash: String) -> ReadingNote? {
        guard let id = value.sourceID, !id.isEmpty else { return byHash[hash] }
        if let exact = byID[Identity(source: value.source, id: id)] { return exact }
        // 旧版补写想法会切换 ID。仅在不同类型间匹配，避免合并同一位置的独立划线。
        guard value.source == "weread_skill", id.hasPrefix("merged:") || id.hasPrefix("bookmark:"),
              let range = value.location, let candidates = byRange[range] else { return nil }
        let matches = candidates.filter { note in
            guard let oldID = note.sourceID, oldID.hasPrefix("merged:") != id.hasPrefix("merged:"),
                  note.location == range else { return false }
            if let oldBook = bookID(oldID, note.sourceURL), let newBook = bookID(id, value.sourceURL) {
                return oldBook == newBook
            }
            return note.book?.title == value.bookTitle && note.book?.author == value.author
        }
        return matches.count == 1 ? matches.first : nil
    }

    private func bookID(_ id: String, _ url: String?) -> String? {
        let parts = id.split(separator: ":", maxSplits: 2)
        if parts.count == 3 { return String(parts[1]) }
        guard let url else { return nil }
        return URLComponents(string: url)?.queryItems?.first { $0.name == "bookId" || $0.name == "bId" }?.value
    }
}

/// 导入完成后给 UI 使用的普通值对象。
///
/// SwiftData 的 `@Model` 对象绑定在创建它的 ModelContext/Actor 上，不能把
/// `ImportRecord` 直接从后台 actor 交给主线程读取。否则大量导入收尾时，
/// UI 访问 `record.fileName` 这类属性会触发 SwiftData 断言崩溃。
struct PersistedImportSummary: Sendable {
    var recordID: UUID?
    let fileName: String
    let fileType: String
    let source: String
    let booksCreated: Int
    let notesCreated: Int
    let notesUpdated: Int
    let duplicatesSkipped: Int
    let failedCount: Int
    let message: String
    let skippedLowNoteBooks: [SkippedImportBook]

    init(
        fileName: String,
        fileType: String,
        source: String,
        booksCreated: Int,
        notesCreated: Int,
        notesUpdated: Int = 0,
        duplicatesSkipped: Int,
        failedCount: Int,
        message: String,
        skippedLowNoteBooks: [SkippedImportBook] = []
    ) {
        self.fileName = fileName
        self.fileType = fileType
        self.source = source
        self.booksCreated = booksCreated
        self.notesCreated = notesCreated
        self.notesUpdated = notesUpdated
        self.duplicatesSkipped = duplicatesSkipped
        self.failedCount = failedCount
        self.message = message
        self.skippedLowNoteBooks = skippedLowNoteBooks
    }

    init(_ record: ImportRecord) {
        self.init(
            fileName: record.fileName,
            fileType: record.fileType,
            source: record.source,
            booksCreated: record.booksCreated,
            notesCreated: record.notesCreated,
            notesUpdated: record.notesUpdated,
            duplicatesSkipped: record.duplicatesSkipped,
            failedCount: record.failedCount,
            message: record.message ?? "导入完成",
            skippedLowNoteBooks: []
        )
        recordID = record.id
    }

    func withSkippedLowNoteBooks(_ books: [SkippedImportBook]) -> PersistedImportSummary {
        var result = PersistedImportSummary(
            fileName: fileName,
            fileType: fileType,
            source: source,
            booksCreated: booksCreated,
            notesCreated: notesCreated,
            notesUpdated: notesUpdated,
            duplicatesSkipped: duplicatesSkipped,
            failedCount: failedCount,
            message: message,
            skippedLowNoteBooks: books
        )
        result.recordID = recordID
        return result
    }
}

struct SkippedImportBook: Sendable, Equatable {
    let title: String
    let author: String?
    let noteCount: Int

    var displayName: String {
        if let author, !author.isEmpty {
            return "《\(title)》\(author) · \(noteCount) 条"
        }
        return "《\(title)》· \(noteCount) 条"
    }
}

// MARK: - 门面：MainActor 异步入口

/// View 层使用的统一异步门面。
///
/// 用法：
/// ```swift
/// let record = try await ImportCoordinator(container: modelContainer)
///     .importFile(url)
/// ```
@MainActor
struct ImportCoordinator {
    let container: ModelContainer
    let skipDuplicates: Bool
    let minNotesPerBook: Int

    init(container: ModelContainer, skipDuplicates: Bool = true, minNotesPerBook: Int = 0) {
        self.container = container
        self.skipDuplicates = skipDuplicates
        self.minNotesPerBook = minNotesPerBook
    }

    func importFile(_ url: URL) async throws -> PersistedImportSummary {
        // 解析在调用线程（通常是 main）跑，但只做纯文本解析，CPU 占用小
        let result = try ImportPipeline.parse(url: url)
        let ext = url.pathExtension.lowercased()
        let sourceName = try ImportPipeline.selectImporter(for: url).sourceName

        // 落库搬到 NoteImportActor
        let actor = NoteImportActor(modelContainer: container)
        return try await actor.persist(
            result,
            fileName: url.lastPathComponent,
            fileType: ext,
            sourceName: sourceName,
            skipDuplicates: skipDuplicates,
            minNotesPerBook: minNotesPerBook
        )
    }

    /// 微信读书 API 同步入口：解析 + 落库，进度通过 AsyncStream 返回。
    func syncWeRead(
        apiKey: String,
        onProgress: @MainActor @escaping (WeReadSyncProgress) -> Void = { _ in }
    ) async throws -> PersistedImportSummary {
        let apiService = WeReadAPIService(apiKey: apiKey)
        let stream = apiService.fetchImportResultStream()
        var lastResult: ImportResult?

        for try await update in stream {
            switch update {
            case .progress(let progress):
                onProgress(progress)
            case .completed(let result):
                lastResult = result
            }
        }

        try Task.checkCancellation()
        guard let result = lastResult else {
            throw WeReadAPIError.invalidResponse
        }

        let actor = NoteImportActor(modelContainer: container)
        return try await actor.persist(
            result,
            fileName: "微信读书同步",
            fileType: "api",
            sourceName: "weread_skill",
            skipDuplicates: skipDuplicates,
            minNotesPerBook: minNotesPerBook
        )
    }
}

// MARK: - 旧 ImportService 兼容垫片

/// 旧 ImportService 通过 importFile / importResult 提供同步接口。
///
/// 新代码请使用 `ImportCoordinator`。本类仅保留用于过渡期——目前已被
/// MainView / ImportView 调用移除，仅在 SettingsView.exportAllData
/// 这类非热路径上仍可选用。
@available(*, deprecated, message: "Use ImportCoordinator (actor-based)")
typealias LegacyImportService = ImportService
