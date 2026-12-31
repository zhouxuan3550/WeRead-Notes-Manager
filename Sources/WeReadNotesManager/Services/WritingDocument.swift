import Foundation
import SwiftData

struct WritingDocument: Identifiable, Codable, Equatable {
    var id = UUID()
    var topic = ""
    var genre = "读书札记"
    var body = ""
    var sources = [BookPassage]()
    var modified = Date()
    var revisions = [Revision]()

    struct Revision: Identifiable, Codable, Equatable {
        var id = UUID()
        let date: Date
        let body: String
        let sources: [BookPassage]
        let topic: String
        let genre: String
    }

    var materials: String {
        sources.enumerated().map { "[笔记 \($0.offset + 1)] 《\($0.element.label)》\n原文：\($0.element.text)\n想法：\($0.element.thought)" }
            .joined(separator: "\n\n")
    }
    var markdown: String {
        var output = "# \(genre) · \(topic)\n\n\(body)"
        if !sources.isEmpty { output += "\n\n## 参考笔记\n" }
        for (index, note) in sources.enumerated() {
            output += "\n[笔记 \(index+1)] 《\(note.book)》 \(note.author) · \(note.chapter)\n> \(note.text)\n"
        }
        return output
    }

    @MainActor func saveAsNote(context: ModelContext) throws {
        let notes = try context.fetch(FetchDescriptor<ReadingNote>(predicate: #Predicate { $0.source == "ai-writing-draft" }))
        let book = notes.compactMap(\.book).first ?? Book(title: "我的写作")
        let created = book.modelContext == nil
        if created { context.insert(book) }
        let note = ReadingNote(book: book, chapter: genre, highlight: topic.isEmpty ? "写作草稿" : topic,
                               userNote: markdown, source: "ai-writing-draft", sourceHash: UUID().uuidString)
        context.insert(note)
        do { try context.save() } catch {
            context.delete(note)
            if created { context.delete(book) }
            throw error
        }
        NotificationCenter.default.post(name: .libraryContentChanged, object: nil)
    }

    mutating func checkpoint() {
        guard !body.isEmpty else { return }
        let last = revisions.last
        if last?.body == body && last?.topic == topic && last?.genre == genre && last?.sources == sources { return }
        revisions.append(Revision(date:.now,body:body,sources:sources,topic:topic,genre:genre))
        revisions = Array(revisions.suffix(20))
    }
    mutating func restore(_ snapshot: Revision) {
        checkpoint()
        body = snapshot.body
        topic = snapshot.topic
        genre = snapshot.genre
        sources = snapshot.sources
    }
    @MainActor mutating func persist(in context: ModelContext) throws {
        let key = "writing.32:" + id.uuidString
        let record = try context.fetch(FetchDescriptor<AIGeneratedResult>(predicate: #Predicate { $0.id == key })).first
        if let record, record.createdAt > modified {
            // 另一扇窗口已保存新版，分支另存而不是覆盖。
            var fork = self
            fork.id = UUID()
            try fork.persist(in:context)
            self = fork
            return
        }
        var updated = self
        updated.modified = Date()
        let data = try JSONEncoder().encode(updated)
        let target = record ?? AIGeneratedResult(taskID:"writing.32",cacheKey:id.uuidString,rawJSON:"")
        if record == nil { context.insert(target) }
        let old = (target.rawJSON,target.createdAt)
        target.rawJSON = String(decoding:data,as:UTF8.self)
        target.createdAt = updated.modified
        do { try context.save(); self = updated }
        catch {
            if record == nil { context.delete(target) } else { (target.rawJSON,target.createdAt) = old }
            throw error
        }
    }
}
