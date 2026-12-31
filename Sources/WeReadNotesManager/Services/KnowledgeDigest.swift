import Foundation
import NaturalLanguage

struct KnowledgeDigest: Sendable {
    let summary: String
    let representatives: [UUID]
    let topics: [String]
}

actor KnowledgeIndex {
    static let shared = KnowledgeIndex()
    private var excerpts: [UUID:(BookPassage,[String])] = [:]
    private let tokenizer = NLTokenizer(unit: .word)
    private func terms(_ row: BookPassage) -> [String] {
        if let old = excerpts[row.id], old.0 == row { return old.1 }
        let source = row.text + " " + row.thought
        tokenizer.string = source
        var tokens = Set<String>()
        tokenizer.enumerateTokens(in: source.startIndex..<source.endIndex) { range,_ in
            let word = String(source[range]).lowercased()
            if (2...16).contains(word.count), word.first?.isLetter == true,
               !["个人","东西","里面","不是","这样","那些","于是","其中","还有","一个","我们","他们","自己","就是","什么","没有","可以","这个","因为","但是","the","and","of","to","in","is"].contains(word) {
                tokens.insert(word)
            }
            return true
        }
        let result = tokens.sorted()
        excerpts[row.id] = (row,result)
        return result
    }
    func prune(_ ids: Set<UUID>) { excerpts = excerpts.filter { ids.contains($0.key) } }
    func digest(_ rows: [BookPassage], limit: Int = 16) -> KnowledgeDigest {
        var themes = [String:Int]()
        var byBook = [String:[String:[BookPassage]]]()
        for row in rows {
            for word in terms(row) { themes[word,default:0] += 1 }
            byBook[row.book,default:[:]][row.chapter,default:[]].append(row)
        }
        let topics = themes.keys.filter { (themes[$0] ?? 0) > 1 }.sorted { lhs,rhs in
            let a = themes[lhs]!, b = themes[rhs]!
            return a == b ? lhs < rhs : a > b
        }.prefix(8).map { "\($0)（\(themes[$0]!)）" }
        var groups = [[BookPassage]](), lines = [String]()
        for name in byBook.keys.sorted() {
            guard let chapters = byBook[name] else { continue }
            let titles = chapters.keys.sorted()
            let count = chapters.values.reduce(0) { $0 + $1.count }
            var picks = [BookPassage]()
            for chapter in titles {
                guard let entries = chapters[chapter], let pick = entries.max(by: { a,b in
                    func score(_ n: BookPassage) -> Int {
                        terms(n).reduce(0) { $0 + (themes[$1] ?? 0) } / max(1,terms(n).count)
                    }
                    return score(a) < score(b)
                }) else { continue }
                picks.append(pick)
            }
            if lines.count < 30 {
                let outline = picks.prefix(byBook.count == 1 ? 20 : 2).map {
                    "\($0.chapter.prefix(20))：\($0.text.prefix(32))"
                }.joined(separator: "；")
                lines.append("《\(name.prefix(48))》\(count)条，\(chapters.count)组。\(outline)")
            }
            groups.append(picks)
        }
        var evidence = [UUID]()
        for offset in 0..<limit {
            let before = evidence.count
            for group in groups where group.indices.contains(offset) && evidence.count < limit { evidence.append(group[offset].id) }
            if evidence.count == before || evidence.count >= limit { break }
        }
        let chosen = Set(evidence)
        evidence += rows.lazy.map(\.id).filter { !chosen.contains($0) }.prefix(max(0,limit-evidence.count))
        let summary = "范围：\(byBook.count)个书名，\(rows.count)条书摘。主题（命中条数）：\(topics.joined(separator: "、"))。以下是部分章节摘句，只作线索，不是引证。仅引用本轮编号原文。\n" + lines.joined(separator:"\n")
        return KnowledgeDigest(summary: summary,representatives: evidence,topics: topics)
    }
}
