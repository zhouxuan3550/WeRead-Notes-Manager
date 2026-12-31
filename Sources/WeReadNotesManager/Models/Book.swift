import Foundation
import SwiftData

@Model
final class Book {
    var id: UUID
    var title: String
    var author: String?
    var coverPath: String?
    var coverURL: String?
    var createdAt: Date
    var updatedAt: Date
    var lastImportedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \ReadingNote.book)
    var notes: [ReadingNote]

    // 保留原始关系供回收站恢复和彻底删除使用。
    var activeNotes: [ReadingNote] { notes.filter { !$0.isInTrash } }

    init(
        id: UUID = UUID(),
        title: String,
        author: String? = nil,
        coverPath: String? = nil,
        coverURL: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastImportedAt: Date? = nil,
        notes: [ReadingNote] = []
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.coverPath = coverPath
        self.coverURL = coverURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastImportedAt = lastImportedAt
        self.notes = notes
    }
}

extension ReadingNote {
    // SwiftData 保存后，同一上下文的 isDeleted 可能变回 false，需同时检查删除时间。
    var isInTrash: Bool { deletedAt != nil || isDeleted }
}
