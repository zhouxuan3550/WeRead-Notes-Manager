import Foundation

actor WeReadSkillUpdates {
    static let shared = WeReadSkillUpdates()
    typealias Check = @Sendable () async throws -> String?
    private static let storageKey = "weread.skill.compatibility.v1"

    private struct State: Codable {
        var current = WeReadSkillContract.bundled
        var previous: String?
        var candidate: String?
        var rejected: String?
        var checkedAt: Date?
        var retrySoon = false

        var valid: Bool {
            [current, previous, candidate, rejected].compactMap { $0 }.allSatisfy(WeReadSkillContract.valid)
                && (candidate.map { AppUpdateService.isVersion($0, newerThan: current) && $0 != rejected } ?? true)
                && (previous.map { AppUpdateService.isVersion(current, newerThan: $0) } ?? true)
        }
    }

    private let defaults: UserDefaults?
    private let check: Check
    private var state: State
    private var pending: Task<Void, Never>?

    init(suite: String? = nil, check: @escaping Check = { try await WeReadSkillSource.check() }) {
        let store = suite.map { UserDefaults(suiteName: $0) } ?? UserDefaults.standard
        defaults = store
        if let data = store?.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(State.self, from: data), saved.valid {
            state = saved
        } else {
            state = State()
        }
        self.check = check
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) {
            defaults?.set(data, forKey: Self.storageKey)
        }
    }

    // 多窗口共用一次检查。只在网关明确拒绝旧协议时等待检查结果。
    func schedule(force: Bool = false, now: Date = Date()) {
        guard pending == nil else { return }
        let interval: TimeInterval = force ? 300 : (state.retrySoon ? 3600 : 86400)
        if let last = state.checkedAt, (0..<interval).contains(now.timeIntervalSince(last)) { return }
        pending = Task(priority: .utility) {
            defer { pending = nil }
            do {
                let version = try await check()
                try Task.checkCancellation()
                if let version, WeReadSkillContract.valid(version),
                   AppUpdateService.isVersion(version, newerThan: state.current), version != state.rejected {
                    state.candidate = version
                } else {
                    state.candidate = nil
                }
                state.retrySoon = false
            } catch is CancellationError {
                return
            } catch {
                state.retrySoon = true
            }
            state.checkedAt = now
            save()
        }
    }

    func waitForCheck() async { await pending?.value }

    var selected: String { state.candidate ?? state.current }

    func confirm(_ version: String) {
        guard state.candidate == version else { return }
        state.previous = state.current
        state.current = version
        state.candidate = nil
        save()
    }

    func recover(from version: String, mandatory: Bool, candidateOnly: Bool = false) async -> String? {
        if candidateOnly && version != state.candidate { return nil }
        if version == state.candidate {
            state.rejected = version
            state.candidate = nil
            save()
        } else if version == state.current, let previous = state.previous, !mandatory {
            state.rejected = version
            state.current = previous
            state.previous = previous == WeReadSkillContract.bundled ? nil : WeReadSkillContract.bundled
            save()
        }
        if mandatory, selected == version {
            schedule(force: true)
            await waitForCheck()
        }
        return selected == version ? nil : selected
    }
}
