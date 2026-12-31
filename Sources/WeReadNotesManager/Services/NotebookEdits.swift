import Foundation
import SwiftData

extension Notification.Name {
    static let libraryContentChanged = Notification.Name("library.content.changed")
}

@MainActor
enum NotebookEdits {
    static func capture(book: Book?, newTitle: String, highlight: String, thought: String, chapter: String,
                        context: ModelContext, save: () throws -> Void) throws -> Book {
        let target = book ?? Book(title: newTitle)
        let previous = target.updatedAt
        if book == nil { context.insert(target) }
        let note = ReadingNote(book: target, chapter: chapter.isEmpty ? nil : chapter, highlight: highlight,
                               userNote: thought.isEmpty ? nil : thought, source: "quick_capture",
                               sourceHash: "qc-" + UUID().uuidString)
        context.insert(note)
        target.updatedAt = .now
        do { try save() } catch {
            note.book = nil
            context.delete(note)
            if book == nil { context.delete(target) } else { target.updatedAt = previous }
            throw error
        }
        NotificationCenter.default.post(name: .libraryContentChanged, object: nil)
        return target
    }
}
