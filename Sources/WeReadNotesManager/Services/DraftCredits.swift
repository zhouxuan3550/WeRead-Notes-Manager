import Foundation

extension BookPassage {
    var credit: String {
        let metadata = ["《" + book + "》", author, chapter, "摘录 " + id.uuidString.prefix(12)]
        return "〔" + metadata.filter { !$0.isEmpty }.joined(separator: " · ") + "〕"
    }
    var quotation: String { (personal == true ? "我的想法：" : "> ") + text + "\n" + credit }
}

enum DraftCredits {
    // 只解释刚生成的 AI 段落，不对编辑器里的普通数字、链接或旧稿做全局重写。
    static func resolve(_ answer: String, order: [UUID], map: [UUID: BookPassage]) -> String {
        let pattern = #"(?<![!\[\\])\[(?:笔记|片段|来源)?\s*(\d+)\](?![\(\[:\]])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return answer }
        let result = NSMutableString(string: answer)
        for match in regex.matches(in: answer, range: NSRange(location: 0, length: result.length)).reversed() {
            let number = Int(result.substring(with: match.range(at: 1))) ?? 0
            let row = number > 0 && number <= order.count ? map[order[number - 1]] : nil
            result.replaceCharacters(in: match.range, with: row?.credit ?? "〔出处待确认〕")
        }
        return result as String
    }
}

extension WritingDocument {
    func forExport(_ map: [UUID: ReadingNote]) -> WritingDocument {
        var copy = self
        copy.sources = sources.filter { row in
            guard let n = map[row.id] else { return false }
            return !n.isInTrash && !n.isDemo
        }
        return copy
    }

    func checks(_ map: [UUID: ReadingNote]) -> [String] {
        var warnings = [String]()
        if body.contains("出处待确认") || body.range(of: #"\[(笔记|片段|来源)?\s*\d+\](?!\()"#, options: .regularExpression) != nil {
            warnings.append("出处待确认：正文内的旧编号或无法解析的标记不会自动配对。可在素材菜单补入署名。")
        }
        for row in sources {
            guard let n = map[row.id], let live = BookPassage(n) else {
                warnings.append("来源不可用，略过文末快照：" + row.label)
                continue
            }
            if row.fullText != live.fullText || row.personal != live.personal {
                warnings.append("来源已修改，保留草稿版本：" + row.label)
            } else if !body.contains(row.credit) {
                warnings.append("仅选材、未引用：" + row.label)
            } else if body.contains(row.quotation) {
                warnings.append("与保存的书摘一致：" + row.label)
            } else { warnings.append("仅有署名，请核对归纳：" + row.label) }
        }
        return warnings
    }

    mutating func insert(_ block: String, rows: [BookPassage]) {
        checkpoint()
        var known = Set(sources.map(\.id))
        for row in rows where known.insert(row.id).inserted { sources.append(row) }
        body += (body.isEmpty ? "" : "\n\n") + block
    }
}
