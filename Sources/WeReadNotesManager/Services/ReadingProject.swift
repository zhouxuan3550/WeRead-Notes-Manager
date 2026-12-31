import SwiftData
import Foundation

enum StudyRoute: Identifiable {
    case library, selection, project(UUID), ask([UUID])
    var id: String {
        switch self {
        case .library: "library"
        case .selection: "selection"
        case .project(let id): id.uuidString
        case .ask: "ask"
        }
    }
}

struct ProjectSource: Identifiable, Codable, Equatable {
    let id: UUID
    var digest: Data
    var reason = ""
    var relation = ""
    var against = ""
    var explanation = ""

    init(_ note: ReadingNote) throws {
        id = note.id
        digest = try HashService.contentDigest(note)
    }
}

struct Judgment: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    let previous: String
    let current: String
    let verdict: String
}

struct ProjectContent: Codable, Equatable {
    var sources = [ProjectSource]()
    var position: UUID?
    var judgment = ""
    var history = [Judgment]()
    var keyword = ""
    var since: Date?
    var ignored = Set<UUID>()

    var index: Int { sources.firstIndex { $0.id == position } ?? 0 }

    mutating func append(_ notes: [ReadingNote]) throws {
        var seen = Set(sources.map(\.id))
        for note in notes where !note.isInTrash && !note.isDemo && seen.insert(note.id).inserted {
            sources.append(try ProjectSource(note))
        }
        if position == nil { position = sources.first?.id }
    }

    mutating func decide(_ text: String, _ verdict: String) {
        history.append(Judgment(previous: judgment, current: text, verdict: verdict))
        judgment = text
    }

    func candidates(_ ids: [UUID], in map: [UUID: ReadingNote]) -> [ReadingNote] {
        guard since != nil, !keyword.isEmpty else { return [] }
        var seen = ignored.union(sources.map(\.id))
        return ids.compactMap { id in
            guard seen.insert(id).inserted, let n = map[id], let row = BookPassage(n),
                  row.fullText.localizedCaseInsensitiveContains(keyword) else { return nil }
            return n
        }
    }
}

@Model
final class ReadingProject {
    var id: UUID
    var title: String
    var archived: Bool
    var modified: Date
    var payload: Data

    init(title: String, content: ProjectContent) throws {
        id = UUID()
        self.title = title
        archived = false
        modified = Date()
        payload = try JSONEncoder().encode(content)
    }

    func decode() throws -> ProjectContent {
        try JSONDecoder().decode(ProjectContent.self, from: payload)
    }

    func write(_ value: ProjectContent, title: String, expected: Date, in context: ModelContext) throws {
        guard modelContext != nil, !isDeleted, modified == expected else {
            throw AIChatServiceError.requestFailed("问题已在其他窗口更改，请另存副本。")
        }
        let original = (payload, self.title, modified)
        payload = try JSONEncoder().encode(value)
        self.title = title
        modified = Date()
        do { try context.save() }
        catch { (payload, self.title, modified) = original; throw error }
    }
}
