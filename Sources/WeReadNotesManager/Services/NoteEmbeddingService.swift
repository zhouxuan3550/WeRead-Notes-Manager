import Foundation
import NaturalLanguage
import SwiftData

/// 给笔记生成 embedding，提供语义检索能力。
///
/// 使用 macOS 内置的 `NLEmbedding`（无需外部 API/网络），512 维向量。
/// 首次使用时会下载英文 + 中文模型（约几百 MB）。
///
/// 实际生产可用 `all-MiniLM-L6-v2` 等本地模型；这里为了零依赖选系统 API。
@MainActor
final class NoteEmbeddingService {
    static let shared = NoteEmbeddingService()

    private let embedding: NLEmbedding?

    private init() {
        // 优先尝试中文 sentence embedding；失败则降级到英文
        if let zh = NLEmbedding.sentenceEmbedding(for: .simplifiedChinese) {
            self.embedding = zh
        } else if let en = NLEmbedding.sentenceEmbedding(for: .english) {
            self.embedding = en
        } else {
            self.embedding = nil
        }
    }

    var isAvailable: Bool { embedding != nil }

    /// 给一条笔记生成 embedding；不可用时返回 nil。
    func embed(_ note: ReadingNote) -> [Double]? {
        guard let embedding else { return nil }
        let text = buildText(for: note)
        return embedding.vector(for: text)
    }

    func embed(text: String) -> [Double]? {
        guard let embedding else { return nil }
        return embedding.vector(for: text)
    }

    private func buildText(for note: ReadingNote) -> String {
        var parts: [String] = []
        if let bookTitle = note.book?.title {
            parts.append(bookTitle)
        }
        if let chapter = note.chapter, !chapter.isEmpty {
            parts.append(chapter)
        }
        parts.append(note.highlight)
        if let userNote = note.userNote, !userNote.isEmpty {
            parts.append(userNote)
        }
        return parts.joined(separator: "。")
    }
}
