import Foundation

struct WeReadSyncProgress {
    let current: Int
    let total: Int
    let bookTitle: String

    var fractionCompleted: Double {
        guard total > 0 else { return 0 }
        return min(Double(current) / Double(total), 1)
    }

    var title: String {
        if total <= 1 {
            return bookTitle
        }
        return "正在同步 \(current)/\(total)"
    }

    var detail: String {
        bookTitle
    }
}

struct WeReadAPIService {
    private let apiKey: String
    private let updates: WeReadSkillUpdates?

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let transport: Transport

    init(apiKey: String) {
        self.init(apiKey: apiKey, updates: .shared) { request in
            try await URLSession.shared.data(for: request, delegate: WeReadNoRedirect())
        }
    }

    init(apiKey: String, updates: WeReadSkillUpdates? = nil, transport: @escaping Transport) {
        self.updates = updates
        self.transport = transport
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 流式版本：返回 `AsyncThrowingStream`，逐步推送进度事件和最终结果。
    ///
    /// 用法：
    /// ```swift
    /// for try await update in apiService.fetchImportResultStream() {
    ///     switch update {
    ///     case .progress(let p): print(p)
    ///     case .completed(let r): handle(r)
    ///     }
    /// }
    /// ```
    func fetchImportResultStream() -> AsyncThrowingStream<ImportStreamUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard !apiKey.isEmpty else {
                        throw WeReadAPIError.missingAPIKey
                    }

                    continuation.yield(.progress(WeReadSyncProgress(current: 0, total: 1, bookTitle: "正在读取笔记本...")))
                    let result = try await fetchWithRecovery(continuation)
                    try Task.checkCancellation()
                    continuation.yield(.completed(result))
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    AppLog.error("WeReadAPI.fetchImportResultStream 失败", error: error, category: .network)
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 旧版同步接口，保留以兼容现存调用方。
    @available(*, deprecated, message: "Use fetchImportResultStream() instead")
    func fetchImportResult(progress: @escaping (WeReadSyncProgress) -> Void = { _ in }) async throws -> ImportResult {
        var finalResult: ImportResult?
        for try await update in fetchImportResultStream() {
            switch update {
            case .progress(let p): progress(p)
            case .completed(let r): finalResult = r
            }
        }
        guard let r = finalResult else {
            throw WeReadAPIError.invalidResponse
        }
        return r
    }
}

/// 流式事件：进度或最终结果。
enum ImportStreamUpdate {
    case progress(WeReadSyncProgress)
    case completed(ImportResult)
}

private extension WeReadAPIService {
    typealias ProgressStream = AsyncThrowingStream<ImportStreamUpdate, Error>.Continuation

    func fetchWithRecovery(_ continuation: ProgressStream) async throws -> ImportResult {
        var version = await updates?.selected ?? WeReadSkillContract.bundled
        await updates?.schedule()
        // 每次只读尝试固定一个版本；只有完整结果才能到达 ImportCoordinator。
        for attempt in 0...1 {
            try Task.checkCancellation()
            do {
                let result = try await fetch(version: version, continuation: continuation)
                if result.failures.isEmpty && !result.notes.isEmpty {
                    await updates?.confirm(version)
                }
                if result.notice != nil { await updates?.schedule(force: true) }
                return result
            } catch let error as WeReadAPIError {
                try Task.checkCancellation()
                guard let updates else { throw error }
                let alternative: String?
                switch error {
                case .upgradeRequired:
                    alternative = await updates.recover(from: version, mandatory: true)
                case .contractChanged:
                    alternative = await updates.recover(from: version, mandatory: false)
                case .invalidResponse:
                    alternative = await updates.recover(from: version, mandatory: false, candidateOnly: true)
                default: throw error
                }
                guard attempt == 0, let alternative else { throw error }
                version = alternative
                continuation.yield(.progress(WeReadSyncProgress(current: 0, total: 1, bookTitle: "正在切换兼容版本…")))
            }
        }
        throw WeReadAPIError.invalidResponse
    }

    func fetch(version: String, continuation: ProgressStream) async throws -> ImportResult {
        let notices = SyncNotices(version: version)
        let notebookBooks = try await self.fetchNotebookBooks(notices)
        var importedBooks: [String: ImportedBook] = [:]
        var importedNotes: [ImportedNote] = []
        var failures: [ImportFailure] = []

        if notebookBooks.isEmpty {
            continuation.yield(.progress(WeReadSyncProgress(current: 1, total: 1, bookTitle: "没有找到可同步的笔记")))
        }

        for (index, notebookBook) in notebookBooks.enumerated() {
            try Task.checkCancellation()
            continuation.yield(.progress(WeReadSyncProgress(
                current: index + 1,
                total: notebookBooks.count,
                bookTitle: "《\(notebookBook.title)》"
            )))

            let book = ImportedBook(
                title: notebookBook.title,
                author: notebookBook.author,
                coverURL: notebookBook.coverURL
            )
            importedBooks[self.bookKey(title: book.title, author: book.author)] = book

            do {
                let notes = try await self.fetchNotes(for: notebookBook, notices: notices)
                importedNotes.append(contentsOf: notes)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as WeReadAPIError where error.stopsSync {
                throw error
            } catch {
                failures.append(ImportFailure(
                    lineNumber: nil,
                    rawText: notebookBook.title,
                    reason: "同步《\(notebookBook.title)》失败：\(error.localizedDescription)"
                ))
            }
        }

        try Task.checkCancellation()
        return ImportResult(
            books: Array(importedBooks.values),
            notes: importedNotes,
            failures: failures,
            notice: await notices.message
        )
    }

    // 划线和想法并行请求，升级通知仅汇总到本轮同步的结果里。
    actor SyncNotices {
        let version: String
        init(version: String) { self.version = version }
        private(set) var message: String?
        func recordUpgrade() { message = "微信读书接口有新版，本次同步不受影响。" }
    }

    struct NotebookBook {
        let bookId: String
        let title: String
        let author: String?
        let coverURL: String?
        let noteCount: Int
        let reviewCount: Int
        let bookmarkCount: Int
        let sort: Int?
    }

    func fetchNotebookBooks(_ notices: SyncNotices) async throws -> [NotebookBook] {
        var books: [NotebookBook] = []
        var lastSort: Int?
        var seen = Set<Int>()

        while true {
            var parameters: [String: Any] = ["count": 100]
            if let lastSort {
                parameters["lastSort"] = lastSort
            }

            let response = try await post(apiName: "/user/notebooks", parameters: parameters, notices: notices)
            let items = response["books"] as? [[String: Any]] ?? []
            for item in items {
                guard let book = parseNotebookBook(item) else { throw WeReadAPIError.contractChanged }
                books.append(book)
            }

            try Task.checkCancellation()

            guard try morePages(response) else { break }
            guard let nextSort = intValue(items.last?["sort"]), seen.insert(nextSort).inserted else {
                throw WeReadAPIError.contractChanged
            }
            lastSort = nextSort
        }

        return books.filter { $0.noteCount > 0 || $0.reviewCount > 0 }
    }

    func morePages(_ response: [String: Any]) throws -> Bool {
        guard let flag = response["hasMore"] else { return false }
        guard let value = intValue(flag), value == 0 || value == 1 else { throw WeReadAPIError.contractChanged }
        return value == 1
    }

    func fetchNotes(for book: NotebookBook, notices: SyncNotices) async throws -> [ImportedNote] {
        async let bookmarkNotes = fetchBookmarkNotes(for: book, notices: notices)
        async let reviewNotes = fetchReviewNotes(for: book, notices: notices)
        return try await merge(bookmarkNotes: bookmarkNotes, reviewNotes: reviewNotes)
    }

    func fetchBookmarkNotes(for book: NotebookBook, notices: SyncNotices) async throws -> [ImportedNote] {
        guard book.noteCount > 0 else { return [] }

        let response = try await post(apiName: "/book/bookmarklist", parameters: ["bookId": book.bookId], notices: notices)
        let chapters = chapterMap(from: response["chapters"] as? [[String: Any]] ?? [])
        let items = response["updated"] as? [[String: Any]] ?? []

        guard !items.isEmpty || notices.version == WeReadSkillContract.bundled else {
            throw WeReadAPIError.contractChanged
        }
        return try items.compactMap { item in
            guard let text = item["markText"] as? String else { throw WeReadAPIError.contractChanged }
            guard let highlight = text.trimmedNonEmpty else {
                return nil
            }

            let chapterUid = stringValue(item["chapterUid"])
            let range = stringValue(item["range"])
            let sourceID = firstNonEmpty(
                stringValue(item["bookmarkId"]).map { "bookmark:\($0)" },
                range.map { "bookmark:\(book.bookId):\($0)" }
            )

            return ImportedNote(
                bookTitle: book.title,
                author: book.author,
                chapter: chapterUid.flatMap { chapters[$0] },
                highlight: highlight,
                userNote: nil,
                location: range,
                createdAt: dateFromUnix(item["createTime"]),
                source: "weread_skill",
                sourceID: sourceID,
                sourceURL: deepLink(bookId: book.bookId, chapterUid: chapterUid, range: range),
                noteKind: "highlight"
            )
        }
    }

    func fetchReviewNotes(for book: NotebookBook, notices: SyncNotices) async throws -> [ImportedNote] {
        guard book.reviewCount > 0 else { return [] }

        var notes: [ImportedNote] = []
        var synckey = 0
        var seen: Set<Int> = [0]

        while true {
            let response = try await post(
                apiName: "/review/list/mine",
                parameters: ["bookid": book.bookId, "count": 100, "synckey": synckey],
                notices: notices
            )

            let wrappers = response["reviews"] as? [[String: Any]] ?? []
            notes.append(contentsOf: try wrappers.compactMap { wrapper in
                guard let review = wrapper["review"] as? [String: Any],
                      let text = review["content"] as? String else { throw WeReadAPIError.contractChanged }
                guard let content = text.trimmedNonEmpty else {
                    return nil
                }

                let abstract = firstNonEmpty(
                    stringValue(review["abstract"]),
                    stringValue(review["contextAbstract"])
                )
                let chapter = firstNonEmpty(
                    stringValue(review["chapterName"]),
                    stringValue(review["chapterTitle"])
                )
                let reviewId = firstNonEmpty(
                    stringValue(review["reviewId"]),
                    stringValue(wrapper["reviewId"])
                )

                return ImportedNote(
                    bookTitle: book.title,
                    author: book.author,
                    chapter: chapter,
                    highlight: abstract ?? content,
                    userNote: abstract == nil ? nil : content,
                    location: stringValue(review["range"]),
                    createdAt: dateFromUnix(review["createTime"]),
                    source: "weread_skill",
                    sourceID: reviewId.map { "review:\($0)" },
                    sourceURL: deepLink(
                        bookId: book.bookId,
                        chapterUid: stringValue(review["chapterUid"]),
                        range: stringValue(review["range"])
                    ),
                    noteKind: abstract == nil ? "review" : "thought"
                )
            })

            try Task.checkCancellation()

            guard try morePages(response) else { break }
            guard let nextSynckey = intValue(response["synckey"]), seen.insert(nextSynckey).inserted else {
                throw WeReadAPIError.contractChanged
            }
            synckey = nextSynckey
        }

        guard !notes.isEmpty || notices.version == WeReadSkillContract.bundled else {
            throw WeReadAPIError.contractChanged
        }
        return notes
    }

    func post(apiName: String, parameters: [String: Any], notices: SyncNotices) async throws -> [String: Any] {
        var body = parameters
        body["api_name"] = apiName
        body["skill_version"] = notices.version

        let payload = try JSONSerialization.data(withJSONObject: body)
        var request = URLRequest(url: WeReadSkillContract.gateway)
        request.httpMethod = "POST"
        request.httpBody = payload
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        try Task.checkCancellation()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw WeReadAPIError.network
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw WeReadAPIError.network }
        switch http.statusCode {
        case 401, 403: throw WeReadAPIError.unauthorized
        case 400, 404, 405, 422: throw WeReadAPIError.contractChanged
        case 426: throw WeReadAPIError.upgradeRequired
        case 429: throw WeReadAPIError.rateLimited
        case 200..<300: break
        default: throw WeReadAPIError.network
        }

        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw WeReadAPIError.invalidResponse
        }
        if let rawCode = json["errcode"] {
            guard let code = intValue(rawCode) else { throw WeReadAPIError.invalidResponse }
            if code != 0 {
                if code == 401 || code == 403 { throw WeReadAPIError.unauthorized }
                if code == 429 { throw WeReadAPIError.rateLimited }
                let message = firstNonEmpty(stringValue(json["errmsg"]), stringValue(json["message"])) ?? ""
                if code == 426 || message.contains("Skill 有新版本") || message.contains("upgrade_url") {
                    throw WeReadAPIError.upgradeRequired
                }
                let safe = message.replacingOccurrences(of: apiKey, with: "[已隐藏]")
                throw WeReadAPIError.server("微信读书接口错误（\(code)）" + (safe.isEmpty ? "" : "：\(safe)"))
            }
        }

        // 腾讯 Skill 1.0.7：upgrade_info 是附带通知，不能丢弃同一回包的业务数据或重发请求。
        let upgrade = json["upgrade_info"] as? [String: Any]
        let field: String
        switch apiName {
        case "/user/notebooks": field = "books"
        case "/book/bookmarklist": field = "updated"
        case "/review/list/mine": field = "reviews"
        default: throw WeReadAPIError.invalidResponse
        }
        guard json[field] is [[String: Any]] else {
            if json[field] == nil, upgrade?.isEmpty == false { throw WeReadAPIError.upgradeRequired }
            throw WeReadAPIError.contractChanged
        }
        if upgrade?.isEmpty == false { await notices.recordUpgrade() }
        return json
    }

    func parseNotebookBook(_ item: [String: Any]) -> NotebookBook? {
        // 网关可能省略零值，但已提供的计数不应损坏，也不能缺少全部计数。
        let counts = ["noteCount", "reviewCount", "bookmarkCount"].compactMap { item[$0] }
        guard !counts.isEmpty, counts.allSatisfy({ (intValue($0) ?? -1) >= 0 }) else { return nil }
        let nestedBook = item["book"] as? [String: Any]
        guard let bookId = firstNonEmpty(stringValue(item["bookId"]), stringValue(nestedBook?["bookId"])),
              let title = firstNonEmpty(stringValue(nestedBook?["title"]), stringValue(item["title"])) else {
            return nil
        }

        return NotebookBook(
            bookId: bookId,
            title: title,
            author: stringValue(nestedBook?["author"]),
            coverURL: stringValue(nestedBook?["cover"]),
            noteCount: intValue(item["noteCount"]) ?? 0,
            reviewCount: intValue(item["reviewCount"]) ?? 0,
            bookmarkCount: intValue(item["bookmarkCount"]) ?? 0,
            sort: intValue(item["sort"])
        )
    }

}

extension WeReadAPIService {
    func merge(bookmarkNotes: [ImportedNote], reviewNotes: [ImportedNote]) -> [ImportedNote] {
        var notes = bookmarkNotes
        var indexByRange: [String: Int] = [:]

        for (index, note) in notes.enumerated() {
            if let location = note.location, !location.isEmpty {
                indexByRange[location] = index
            }
        }

        for review in reviewNotes {
            guard let location = review.location,
                  let index = indexByRange[location],
                  let userNote = review.userNote?.trimmedNonEmpty else {
                notes.append(review)
                continue
            }

            let bookmark = notes[index]
            let mergedUserNote = firstNonEmpty(bookmark.userNote, userNote).map { existing in
                if existing == userNote {
                    return existing
                }
                if let oldNote = bookmark.userNote?.trimmedNonEmpty {
                    return "\(oldNote)\n\n\(userNote)"
                }
                return userNote
            }

            notes[index] = ImportedNote(
                bookTitle: bookmark.bookTitle,
                author: bookmark.author,
                chapter: firstNonEmpty(bookmark.chapter, review.chapter),
                highlight: bookmark.highlight,
                userNote: mergedUserNote,
                location: bookmark.location,
                createdAt: bookmark.createdAt ?? review.createdAt,
                source: bookmark.source,
                sourceID: bookmark.sourceID,
                sourceURL: bookmark.sourceURL ?? review.sourceURL,
                noteKind: "highlight_thought"
            )
        }

        return notes
    }

}

private extension WeReadAPIService {
    func deepLink(bookId: String, chapterUid: String?, range: String?) -> String {
        guard let chapterUid, let range,
              let separator = range.firstIndex(of: "-") else {
            return "weread://reading?bId=\(bookId)"
        }
        let start = String(range[..<separator])
        let end = String(range[range.index(after: separator)...])
        return "weread://bestbookmark?bookId=\(bookId)&chapterUid=\(chapterUid)&rangeStart=\(start)&rangeEnd=\(end)"
    }

    func chapterMap(from chapters: [[String: Any]]) -> [String: String] {
        var map: [String: String] = [:]
        for chapter in chapters {
            guard let chapterUid = stringValue(chapter["chapterUid"]),
                  let title = stringValue(chapter["title"]) else {
                continue
            }
            map[chapterUid] = title
        }
        return map
    }

    func bookKey(title: String, author: String?) -> String {
        "\(title.normalizedForHash())|\((author ?? "").normalizedForHash())"
    }

    func dateFromUnix(_ value: Any?) -> Date? {
        guard let timestamp = intValue(value), timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    func firstNonEmpty(_ values: String?...) -> String? {
        values.compactMap { $0?.trimmedNonEmpty }.first
    }

    func stringValue(_ value: Any?) -> String? {
        switch value {
        case let value as String:
            return value
        case let value as Int:
            return String(value)
        case let value as Int64:
            return String(value)
        case let value as Double:
            return Int(exactly: value).map { String($0) } ?? String(value)
        default:
            return nil
        }
    }

    func intValue(_ value: Any?) -> Int? {
        switch value {
        case let value as Int:
            return value
        case let value as Int64:
            return Int(value)
        case let value as Double:
            return Int(exactly: value)
        case let value as String:
            return Int(value)
        default:
            return nil
        }
    }
}

enum WeReadAPIError: LocalizedError {
    case missingAPIKey
    case network
    case invalidResponse
    case contractChanged
    case server(String)
    case upgradeRequired
    case unauthorized
    case rateLimited

    var stopsSync: Bool {
        switch self {
        case .missingAPIKey, .upgradeRequired, .unauthorized, .rateLimited, .contractChanged, .invalidResponse, .network: return true
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先填写微信读书 API Key。"
        case .network:
            return "无法连接微信读书，请检查网络或稍后重试。"
        case .invalidResponse:
            return "微信读书接口返回了无法识别的数据。"
        case .contractChanged:
            return "微信读书返回的笔记格式或分页信息与当前版本不兼容，未写入本次数据。请稍后重试或检查树懒书摘更新。"
        case .server(let message):
            return message
        case .upgradeRequired:
            return "微信读书要求升级同步接口，暂未找到可用的兼容版本。请稍后重试或在设置中检查树懒书摘更新。"
        case .unauthorized:
            return "微信读书未通过授权。请检查微信读书 Skill API Key 是否有效。"
        case .rateLimited:
            return "微信读书请求过于频繁，请稍后再同步。"
        }
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
