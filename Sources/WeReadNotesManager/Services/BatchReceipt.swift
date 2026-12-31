import Foundation

struct BatchEntry: Codable, Sendable {
    enum Kind: String, CaseIterable, Codable {
        case added = "新增", changed = "更新", kept = "保留本地", same = "重复", filtered = "过滤", failed = "失败"
    }
    let kind: Kind
    let key: String
    let title: String
    let noteID: UUID?
    let detail: String

    init(_ kind: Kind, _ n: ImportedNote, _ id: UUID? = nil, _ detail: String = "") {
        self.kind = kind
        key = n.filterKey
        title = [n.bookTitle, n.author].compactMap { $0 }.joined(separator: " · ")
        noteID = id
        self.detail = detail
    }

    init(_ failure: ImportFailure) {
        kind = .failed
        key = ""
        title = "读取失败"
        noteID = nil
        detail = (failure.lineNumber.map { "第 \($0) 行：" } ?? "") + failure.reason
    }
}

extension BatchEntry {
    static func newIDs(_ data: [Data]) -> [UUID] {
        data.flatMap { batch in
            ((try? JSONDecoder().decode([BatchEntry].self, from: batch)) ?? []).compactMap {
                $0.kind == .added ? $0.noteID : nil
            }
        }
    }
}

extension ImportRecord {
    var entries: [BatchEntry] {
        guard let changes else { return [] }
        return (try? JSONDecoder().decode([BatchEntry].self, from: changes)) ?? []
    }
}

enum BookRule {
    static let setting = "bookFilterExceptions40"
    static var exceptions: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: setting) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: setting) }
    }
    static func remote(_ url: String?) -> String? {
        guard let url, let c = URLComponents(string: url), c.scheme == "weread",
              let id = c.queryItems?.first(where: { ["bookId","bId"].contains($0.name) })?.value,
              !id.isEmpty else { return nil }
        return id
    }
    static func key(_ title: String, _ author: String?, _ remote: String?) -> String {
        if let remote { return "weread:" + remote }
        return title.normalizedForHash() + "|" + (author ?? "").normalizedForHash()
    }
}

extension ImportedNote {
    var remoteID: String? { BookRule.remote(sourceURL) }
    var filterKey: String { BookRule.key(bookTitle, author, remoteID) }
}

extension Book {
    var filterKey: String {
        BookRule.key(title, author, remoteID ?? notes.lazy.compactMap { BookRule.remote($0.sourceURL) }.first)
    }
}
