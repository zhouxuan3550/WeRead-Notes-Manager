import Foundation
import Observation

@Observable
final class DailyPlan {
    enum Mode: String, Codable, CaseIterable {
        case light = "轻量 5", deep = "深入 15", free = "自由"
        var limit: Int { self == .light ? 5 : self == .deep ? 15 : .max }
    }
    struct Record: Codable {
        var day = Date.distantPast
        var queue = [UUID]()
        var completed = Set<UUID>()
        var deferred = Set<UUID>()
        var mastered = Set<UUID>()
        var hidden = Set<UUID>()
        var mode = Mode.light
    }
    static let shared = DailyPlan(defaults: ProcessInfo.processInfo.processName.contains("xctest") ||
        ProcessInfo.processInfo.environment["SLOTH_PREVIEW_DIR"] != nil ? nil : .standard)
    private let defaults: UserDefaults?
    private(set) var recent = [UUID]()
    private let key = "reader.plan.32"
    private(set) var state: Record { didSet {
        if let data = try? JSONEncoder().encode(state) { defaults?.set(data, forKey: key) }
    } }
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        recent = defaults?.stringArray(forKey: "reader.recent.32")?.compactMap(UUID.init(uuidString:)) ?? []
        state = defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? Record()
    }
    var mode: Mode {
        get { state.mode }
        set { state.mode = newValue }
    }
    func visit(_ note: ReadingNote) {
        guard recent.first != note.id else { return }
        recent = [note.id] + recent.filter { $0 != note.id }.prefix(99)
        defaults?.set(recent.map(\.uuidString),forKey:"reader.recent.32")
    }
    func prepare(_ due: [ReadingNote], now: Date = .now) {
        var next = state
        if !Calendar.current.isDate(next.day, inSameDayAs: now) {
            next.day = now
            next.queue = []
            next.completed = []
            next.deferred = []
        }
        let known = Set(next.queue)
        let eligible = due.filter { !known.contains($0.id) && !next.hidden.contains($0.id) && !next.mastered.contains($0.id) }
        var scored: [(ReadingNote, Int)] = eligible.map { n -> (ReadingNote, Int) in
            let late = n.nextReviewAt.map { max(0, min(30, Int(now.timeIntervalSince($0) / 86400))) } ?? 0
            let score = (n.isFavorite ? 12 : 0) + ((n.userNote ?? "").isEmpty ? 0 : 8)
                + late + (n.reviewCount > 0 && n.repetitions == 0 ? 20 : 0)
            return (n, score)
        }
        scored.sort { a,b in
            if a.1 == b.1 { return a.0.id.uuidString < b.0.id.uuidString }
            return a.1 > b.1
        }
        let ordered: [ReadingNote] = scored.map { $0.0 }
        let old = ordered.filter { $0.reviewCount > 0 }
        let fresh = ordered.filter { $0.reviewCount == 0 }
        // 有旧卡时每五条最多穿插一条新卡。
        var added = [UUID]()
        var index = 0
        for (i,n) in old.enumerated() {
            added.append(n.id)
            if i % 4 == 3, index < fresh.count { added.append(fresh[index].id); index += 1 }
        }
        next.queue += added + fresh.dropFirst(index).map(\.id)
        if next.day != state.day || next.queue != state.queue { state = next }
    }
    func remaining(_ due: [ReadingNote]) -> [ReadingNote] {
        let map = Dictionary(due.map { ($0.id, $0) },uniquingKeysWith: { a,_ in a })
        return state.queue.lazy.filter { !self.state.hidden.contains($0) && !self.state.mastered.contains($0) &&
            !self.state.completed.contains($0) && !self.state.deferred.contains($0) }.compactMap { map[$0] }
            .prefix(max(0, mode.limit - state.completed.count)).map { $0 }
    }
    func complete(_ id: UUID, master: Bool = false) {
        state.completed.insert(id)
        if master { state.mastered.insert(id) }
    }
    func skip(_ id: UUID) { state.deferred.insert(id) }
    func hide(_ id: UUID) { state.hidden.insert(id) }
    func resetExclusions() { state.hidden = []; state.mastered = [] }
}
