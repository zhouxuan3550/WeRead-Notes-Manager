import Foundation
import CryptoKit

struct VaultBook: Sendable {
    let id: UUID
    let title: String
    let markdown: String

    init(_ book: Book) {
        id = book.id
        title = book.title
        let notes = book.activeNotes.sorted {
            if $0.importedAt != $1.importedAt { return $0.importedAt < $1.importedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        markdown = (["# " + book.title, book.author ?? ""] + notes.map { n in
            let heading = [n.chapter, n.location].compactMap { $0 }.joined(separator: " · ")
            let quote = n.noteKind == "review" ? "旁批：" + n.highlight : "> " + n.highlight.replacingOccurrences(of: "\n", with: "\n> ")
            return [heading.isEmpty ? nil : "## " + heading, quote, n.userNote.map { "想法：" + $0 }]
                .compactMap { $0 }.joined(separator: "\n\n")
        }).joined(separator: "\n\n")
    }

    var filename: String {
        let clean = String(title.prefix(32)).components(separatedBy:
            CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "_")
        return (clean.hasPrefix(".") ? "_" : "") + clean + "-" + id.uuidString.prefix(12) + ".md"
    }
}

struct MarkdownVault: Sendable {
    enum Status: String, Sendable { case create = "新建", update = "更新", conflict = "冲突", same = "无变化" }
    struct Entry: Codable, Sendable {
        let file: String
        let digest: Data
    }
    struct Change: Identifiable, Sendable {
        let id: UUID
        let name: String
        let status: Status
        let reason: String
    }
    struct Write: Sendable {
        let file: URL
        let before: Data?
        let after: Data?
        var reversed: Write { Write(file: file, before: after, after: before) }
    }
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    let folder: URL
    let changes: [Change]
    let writes: [Write]

    private static func existing(_ url: URL) throws -> Data? {
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.referenceCount] as? Int ?? 1) == 1 else { throw Failure(reason: "拒绝写入链接或目录：" + url.lastPathComponent) }
            return try Data(contentsOf: url)
        } catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile { return nil }
    }

    static func preview(_ books: [VaultBook], folder url: URL) throws -> MarkdownVault {
        let folder = url.resolvingSymlinksInPath().standardizedFileURL
        let manifest = folder.appendingPathComponent(".sloth-reading-v1.json")
        let base = try existing(manifest)
        var index = try base.map { try JSONDecoder().decode([UUID: Entry].self, from: $0) } ?? [:]
        var changes = [Change]()
        var writes = [Write]()
        for book in books {
            try Task.checkCancellation()
            let name = book.filename
            let file = folder.appendingPathComponent(name)
            let old = index[book.id]
            func record(_ status: Status, _ reason: String = "") {
                changes.append(Change(id: book.id, name: name, status: status, reason: reason))
            }
            guard old == nil || old?.file == name else { record(.conflict, "书名或文件名已改变"); continue }
            let start = "<!-- sloth:\(book.id.uuidString):begin -->"
            let end = "<!-- sloth:\(book.id.uuidString):end -->"
            guard !book.markdown.contains(start), !book.markdown.contains(end) else {
                record(.conflict, "正文含保留标记"); continue
            }
            let block = start + "\n" + book.markdown + "\n" + end
            let data: Data?
            do { data = try existing(file) } catch { record(.conflict, error.localizedDescription); continue }
            let output: String
            if let old {
                guard let data, let text = String(data: data, encoding: .utf8),
                      text.components(separatedBy: start).count == 2, text.components(separatedBy: end).count == 2,
                      let first = text.range(of: start), let last = text.range(of: end), first.upperBound <= last.lowerBound,
                      Data(SHA256.hash(data: Data(text[first.lowerBound..<last.upperBound].utf8))) == old.digest else {
                    record(.conflict, "文件缺失、改名或生成区已被修改"); continue
                }
                output = String(text[..<first.lowerBound]) + block + text[last.upperBound...]
                if Data(output.utf8) == data { record(.same); continue }
                record(.update)
            } else {
                guard data == nil else { record(.conflict, "已有同名文件，无法确认归属"); continue }
                output = block + "\n"
                record(.create)
            }
            index[book.id] = Entry(file: name, digest: Data(SHA256.hash(data: Data(block.utf8))))
            writes.append(Write(file: file, before: data, after: Data(output.utf8)))
        }
        if !writes.isEmpty {
            writes.append(Write(file: manifest, before: base, after: try JSONEncoder().encode(index)))
        }
        return MarkdownVault(folder: folder, changes: changes, writes: writes)
    }

    private func validate(_ write: Write) throws {
        guard folder.resolvingSymlinksInPath().standardizedFileURL.path == folder.path,
              try Self.existing(write.file) == write.before else {
            throw Failure(reason: "文件已变化，停止写入：" + write.file.lastPathComponent)
        }
    }

    private func commit(_ write: Write) throws {
        try validate(write)
        if let next = write.after {
            try next.write(to: write.file, options: write.before == nil ? .withoutOverwriting : .atomic)
        } else { try FileManager.default.removeItem(at: write.file) }
    }

    // 同一预览既是写入清单，也是本次撤销所需的前后快照。
    func apply(undo: Bool = false) throws {
        let batch = undo ? writes.reversed().map(\.reversed) : writes
        for item in batch { try validate(item) }
        var completed = [Write]()
        do {
            for item in batch {
                try Task.checkCancellation()
                try commit(item)
                completed.append(item)
            }
        } catch {
            let reason = error.localizedDescription
            var uncertain = [String]()
            for done in completed.reversed() {
                do { try commit(done.reversed) } catch { uncertain.append(done.file.lastPathComponent) }
            }
            if !uncertain.isEmpty { throw Failure(reason: reason + "。未能回滚：" + uncertain.joined(separator: "、")) }
            throw error
        }
    }
}
