import Foundation

// 同一时刻的多个窗口共享预留额。只存计数，不存提示词、密钥或返回内容。
actor AIUsageMeter {
    static let shared = AIUsageMeter()
    static let outputLimit = 4096
    private let defaults: UserDefaults
    private var pending = [UUID: Double]()
    init(suite: String? = nil) {
        defaults = suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    struct Ticket {
        let id: UUID
        let input: Int
        let rate: Double
        let month: String
    }

    static func month(_ date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    static func units(_ text: String) -> Int {
        max(1, (text.utf8.count + 2) / 3)
    }

    func reserve(_ input: String, provider: AIProvider) throws -> Ticket {
        let month = Self.month()
        let id = UUID()
        let budget = max(0, defaults.double(forKey: "ai.monthLimit"))
        let rate = provider == .ollama ? 0 : max(0, defaults.double(forKey: "ai.rate." + provider.rawValue))
        if budget > 0 && provider != .ollama && rate == 0 {
            throw AIChatServiceError.requestFailed("已开启预算，请先在 AI 设置中填写当前服务的估算单价。")
        }
        let tokens = Self.units(input) + 64
        let amount = Double(tokens + Self.outputLimit) * rate / 1000
        let used = defaults.double(forKey: "ai.cost." + month) + pending.values.reduce(0, +)
        if budget > 0 && provider != .ollama && used + amount > budget {
            throw AIChatServiceError.requestFailed("本次请求预计会超出月度预算，请缩短上下文或调整 AI 设置。")
        }
        pending[id] = amount
        return Ticket(id: id, input: tokens, rate: rate, month: month)
    }

    func finish(_ ticket: Ticket, output: String, reported: Int?) {
        guard pending.removeValue(forKey: ticket.id) != nil, !output.isEmpty || reported != nil else { return }
        let tokens = max(0, reported ?? (ticket.input + Self.units(output)))
        for (key, amount) in [("ai.tokens.", tokens), ("ai.calls.", 1)] {
            defaults.set(defaults.integer(forKey: key + ticket.month) + amount, forKey: key + ticket.month)
        }
        let key = "ai.cost." + ticket.month
        defaults.set(defaults.double(forKey: key) + Double(tokens) * ticket.rate / 1000, forKey: key)
    }
}
