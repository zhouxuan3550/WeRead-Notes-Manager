import Foundation
import NaturalLanguage
import Accelerate
import CryptoKit

struct BookPassage: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let book: String
    let chapter: String
    let text: String
    let thought: String
    let date: Date
    let author: String
    let personal: Bool?
    var label: String { chapter.isEmpty ? book : book + " · " + chapter }
    var allowsExcerptOnly: Bool {
        personal == false && !text.isEmpty && text != thought
    }
    var fullText: String { [label, author, text, thought].joined(separator: " ") }

    init?(_ note: ReadingNote) {
        guard !note.isInTrash, !note.isDemo else { return nil }
        id = note.id
        personal = note.noteKind == "review" || note.source == "ai-writing-draft" || note.highlight == note.userNote
        book = note.book?.title ?? "未分类"
        author = note.book?.author ?? ""
        chapter = note.chapter ?? ""
        text = note.highlight
        thought = note.userNote ?? ""
        date = note.createdAt ?? note.importedAt
    }

    func source(_ number: Int, includeThought: Bool = true) -> String {
        var result = "[\(number)]《\(book)》\(author) · \(chapter) · \(date.formatted(date: .numeric, time: .omitted))\n原文：\(text.prefix(800))"
        if includeThought && !thought.isEmpty { result += "\n读者想法：\(thought.prefix(350))" }
        return result
    }
}

// SwiftData 实体不跨线程。后台增量计算；磁盘只存摘要指纹和向量，不复制书摘。
actor LibrarySearch {
    static let shared = LibrarySearch()
    struct Entry: Codable {
        let key: Data
        let language: String
        let chunks: [[Float]]
    }
    private var vectors = [UUID: Entry]()
    private var words = [UUID: (String, Set<String>)]()
    private var loaded = false
    private var dirty = false
    private let customCache: URL?
    private var cache: URL? {
        if let customCache { return customCache }
        guard useVectors, !ProcessInfo.processInfo.processName.contains("xctest"),
              ProcessInfo.processInfo.environment["SLOTH_PREVIEW_DIR"] == nil else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("sloth-embeddings-32.plist")
    }
    private func flush() {
        guard dirty, let cache else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try encoder.encode(vectors).write(to: cache, options: .atomic)
            dirty = false
        } catch { /* 磁盘缓存不可用时仍可在本次会话内搜索。 */ }
    }
    static func segments(_ input: String) -> [String] {
        var rest = input[...], chunks = [String]()
        while !rest.isEmpty {
            let part = rest.prefix(200)
            chunks.append(String(part))
            rest = rest[part.endIndex...]
        }
        return chunks
    }
    func prepare(_ rows: [BookPassage]) async {
        guard useVectors else { return }
        if !loaded {
            loaded = true
            if let cache, let data = try? Data(contentsOf: cache),
               let old = try? PropertyListDecoder().decode([UUID:Entry].self,from: data) { vectors = old }
        }
        let ids = Set(rows.map(\.id))
        await KnowledgeIndex.shared.prune(ids)
        let count = vectors.count
        vectors = vectors.filter { ids.contains($0.key) }
        words = words.filter { ids.contains($0.key) }
        dirty = dirty || count != vectors.count
        for (i,row) in rows.enumerated() {
            if Task.isCancelled { return }
            let source = row.fullText
            let key = Data(SHA256.hash(data: Data(source.utf8)))
            if words[row.id]?.0 != source { words[row.id] = (source,Self.terms(source)) }
            if vectors[row.id]?.key != key {
                let model = source.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) } ? chinese : english
                if let model {
                    let chunks = Self.segments(source).compactMap { model.vector(for: $0).map(Self.normalized) }
                    vectors[row.id] = Entry(key: key,language: model.language?.rawValue ?? "",chunks: chunks)
                    dirty = true
                }
            }
            if i % 8 == 0 { await Task.yield() }
        }
        flush()
    }
    private lazy var chinese = NLEmbedding.sentenceEmbedding(for: .simplifiedChinese)
    private lazy var english = NLEmbedding.sentenceEmbedding(for: .english)
    private let useVectors: Bool
    init(useVectors: Bool = true, cacheURL: URL? = nil) {
        self.useVectors = useVectors
        customCache = cacheURL
    }
    var indexedCount: Int { vectors.values.filter { !$0.chunks.isEmpty }.count }
    private static func normalized(_ vector:[Double]) -> [Float] {
        let v = vector.map(Float.init)
        guard !v.isEmpty else { return [] }
        let norm = sqrt(vDSP.dot(v,v))
        return norm > 0 ? vDSP.divide(v,norm) : v
    }

    private static let groups = [
        ["焦虑","不安","紧张","担忧","恐惧","忧虑"], ["幸福","快乐","满足","开心"],
        ["财富","金钱","理财","投资","财务"], ["习惯","自律","坚持","行动"],
        ["思考","判断","决策","选择"], ["成长","学习","进步"], ["时间","效率","拖延"],
        ["压力","放松","休息"], ["孤独","独处","寂寞"], ["失败","挫折","困境"]
    ]

    private static func terms(_ raw: String) -> Set<String> {
        var query = raw.lowercased()
        for stop in ["我以前","哪些","什么","关于","帮我","有没有","笔记","书摘","如何","想找","书里","一个","观点","可以","怎么"] {
            query = query.replacingOccurrences(of: stop, with: " ")
        }
        var set = Set<String>()
        for word in query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let letters = Array(word)
            if letters.allSatisfy({ $0.isASCII }) {
                if letters.count > 2 { set.insert(String(letters)) }
            } else if letters.count > 1 {
                for i in 1..<letters.count { set.insert(String(letters[(i-1)...i])) }
            }
        }
        return set
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count else { return 0 }
        var dot = 0.0, aa = 0.0, bb = 0.0
        for i in a.indices {
            dot += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i]
        }
        return aa * bb > 0 ? dot / sqrt(aa * bb) : 0
    }

    func rank(_ rows: [BookPassage], query: String, limit: Int, excluding: UUID? = nil) throws -> [BookPassage] {
        let q = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)).lowercased()
        guard !q.isEmpty, !rows.isEmpty, limit > 0 else { return [] }
        let keywords = Self.terms(q)
        let synonyms = Self.groups.filter { $0.contains(where: q.contains) }.flatMap { $0 }
        let model: NLEmbedding? = !useVectors || q.count < 2 ? nil :
            (q.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? chinese : english)
        let queryVector = model?.vector(for: q).map(Self.normalized)
        var scores = [(BookPassage, Double)]()
        for row in rows where row.id != excluding {
            try Task.checkCancellation()
            let source = row.fullText
            let body = source.lowercased()
            var score: Double = body.contains(q) ? 20 : 0
            if score == 0 {
                let hits: Int
                if let indexed = words[row.id], indexed.0 == source {
                    hits = keywords.intersection(indexed.1).count
                } else {
                    hits = keywords.reduce(0) { $0 + (body.contains($1) ? 1 : 0) }
                }
                score += Double(hits) / sqrt(Double(max(1, keywords.count)))
                if synonyms.contains(where: body.contains) { score += 0.6 }
            }
            if let queryVector, let entry = vectors[row.id], entry.language == model?.language?.rawValue,
               words[row.id]?.0 == source, entry.key == Data(SHA256.hash(data: Data(source.utf8))) {
                let similarity = Double(entry.chunks.lazy.filter { !$0.isEmpty && $0.count == queryVector.count }
                    .map { vDSP.dot($0,queryVector) }.max() ?? 0)
                if similarity > 0.53 { score += similarity - 0.3 }
            }
            if score > 0 { scores.append((row,score)) }
        }
        return scores.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    @MainActor static func matches(_ notes: [ReadingNote], query: String, limit: Int = 12, excluding: UUID? = nil) async throws -> [ReadingNote] {
        var rows = [BookPassage]()
        for (i,note) in notes.enumerated() {
            if i % 160 == 0 { try Task.checkCancellation(); await Task.yield() }
            if let row = BookPassage(note) { rows.append(row) }
        }
        let hits = try await shared.rank(rows, query: query, limit: limit, excluding: excluding)
        let byID = Dictionary(notes.filter { !$0.isInTrash }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return hits.compactMap { byID[$0.id] }
    }
}
