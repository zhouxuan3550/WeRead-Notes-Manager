import Foundation
import CoreSpotlight
import SwiftData
import UniformTypeIdentifiers

protocol NoteSearchIndex {
    func indexSearchableItems(_ items: [CSSearchableItem]) async throws
    func deleteSearchableItems(withDomainIdentifiers domains: [String]) async throws
    func deleteSearchableItems(withIdentifiers ids: [String]) async throws
}

extension CSSearchableIndex: NoteSearchIndex {}

// MARK: - Spotlight 索引服务
//
// 把笔记同步到系统 Spotlight，让用户在 macOS 顶部搜索
// 就能直接命中笔记内容（书名/章节/划线/想法/标签）。
//
// 索引策略：
// - 每次笔记增删改时增量更新
// - 启动时全量重建（解决数据漂移）
// - uniqueIdentifier = "wrm-note-<UUID>"

enum SpotlightService {
    static let domain = "com.weread.notesmanager.notes"

    /// 索引所有笔记。
    @MainActor
    static func indexAll(books: [Book], index: NoteSearchIndex = CSSearchableIndex.default()) async {
        do {
            // 覆写不会移除旧条目。只清理笔记域，再按最新状态重建。
            try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
            let items = books.flatMap { book in
                book.activeNotes.map { makeItem(for: $0, in: book) }
            }
            if !items.isEmpty { try await index.indexSearchableItems(items) }
        } catch {
            AppLog.error("Spotlight 索引失败", error: error, category: .general)
        }
    }

    /// 索引单条笔记。
    @MainActor
    static func index(note: ReadingNote, index: NoteSearchIndex = CSSearchableIndex.default()) async {
        guard !note.isInTrash, let book = note.book else {
            await remove(noteID: note.id, index: index)
            return
        }
        let item = makeItem(for: note, in: book)
        try? await index.indexSearchableItems([item])
    }

    /// 移除单条笔记的索引。
    @MainActor
    static func remove(noteID: UUID, index: NoteSearchIndex = CSSearchableIndex.default()) async {
        do {
            try await index.deleteSearchableItems(withIdentifiers: ["wrm-note-\(noteID.uuidString)"])
        } catch {
            AppLog.error("Spotlight 移除失败", error: error, category: .general)
        }
    }

    /// 全量清空。
    @MainActor
    static func clearAll() async {
        await indexAll(books: [])
    }

    // MARK: - 构造

    private static func makeItem(for note: ReadingNote, in book: Book) -> CSSearchableItem {
        let attrSet = CSSearchableItemAttributeSet(contentType: .text)

        attrSet.title = String(note.highlight.prefix(100))
        attrSet.contentDescription = [
            note.userNote,
            book.title,
            note.chapter
        ].compactMap { $0 }.joined(separator: "\n")

        attrSet.creator = book.author
        attrSet.keywords = note.tags.map(\.name) + [book.title, note.chapter].compactMap { $0 }
        attrSet.contentCreationDate = note.createdAt
        attrSet.contentModificationDate = note.updatedAt

        // 缩略图：书籍封面
        if let urlString = book.coverURL, let url = URL(string: urlString) {
            attrSet.thumbnailURL = url
        }

        let item = CSSearchableItem(
            uniqueIdentifier: "wrm-note-\(note.id.uuidString)",
            domainIdentifier: domain,
            attributeSet: attrSet
        )

        return item
    }
}

// MARK: - AppLog stub removed — using existing AppLog from Utilities/AppError.swift
