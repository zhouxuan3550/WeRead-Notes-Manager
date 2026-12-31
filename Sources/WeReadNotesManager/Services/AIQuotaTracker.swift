import Foundation
import SwiftUI

// MARK: - 配额管理

/// 旧任务执行器的独立次数限制。实际预算在统一请求入口结算。
@MainActor
final class AIQuotaTracker {
    @AppStorage("aiCallsToday") private var callsToday: Int = 0
    @AppStorage("aiCallsResetDate") private var resetDate: String = ""
    @AppStorage("isProUser") private var isProUser: Bool = false

    var dailyLimit: Int = .max

    func consume(taskID: String) -> Bool {
        resetIfNeeded()
        if isProUser { return true }
        guard callsToday < dailyLimit else { return false }
        callsToday += 1
        return true
    }

    var remainingCalls: Int {
        resetIfNeeded()
        return isProUser ? Int.max : max(0, dailyLimit - callsToday)
    }

    var isLimitReached: Bool {
        !isProUser && callsToday >= dailyLimit
    }

    private func resetIfNeeded() {
        let today = Date().quotaDayString
        if resetDate != today {
            resetDate = today
            callsToday = 0
        }
    }
}
