import SwiftUI

struct AssistantPreferences: View {
    let provider: AIProvider
    @AppStorage("ai.monthLimit") private var budget = 0.0
    @AppStorage("ai.dailyEnabled") private var dailyEnabled = false
    @AppStorage("ai.dailyProvider") private var dailyProvider = ""
    @AppStorage private var price: Double
    @AppStorage private var calls: Int
    @AppStorage private var tokens: Int
    @AppStorage private var cost: Double

    init(provider: AIProvider) {
        self.provider = provider
        let month = AIUsageMeter.month()
        _price = AppStorage(wrappedValue: 0, "ai.rate." + provider.rawValue)
        _calls = AppStorage(wrappedValue: 0, "ai.calls." + month)
        _tokens = AppStorage(wrappedValue: 0, "ai.tokens." + month)
        _cost = AppStorage(wrappedValue: 0, "ai.cost." + month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("本月  \(calls) 次  ·  \(tokens.formatted()) tokens  ·  估算 ¥\(cost, specifier: "%.3f")")
                .monospacedDigit().font(.headline)
            if provider != .ollama {
                HStack {
                    Text("\(provider.label) 综合单价（元 / 千 tokens）")
                    Spacer()
                    TextField("未设置", value: $price, format: .number.precision(.fractionLength(0...6)))
                        .frame(width: 92)
                }
                HStack {
                    Text("云端月预算（元，0 不限制）")
                    Spacer()
                    TextField("不限", value: $budget, format: .number).frame(width: 92)
                }
                Text("按自填单价预估，未设单价时不计费用。按返回用量或文本长度估算，非账单硬上限。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Toggle("每天首次进入首页时生成洞察", isOn: Binding(
                get: { dailyEnabled && dailyProvider == provider.rawValue },
                set: { dailyEnabled = $0; dailyProvider = $0 ? provider.rawValue : "" }
            ))
            Text("开启后，每天最多自动向 \(provider.label) 发送 6 条书摘及想法。关闭不影响手动生成。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .onChange(of: budget) { if budget < 0 { budget = 0 } }
        .onChange(of: price) { if price < 0 { price = 0 } }
    }
}
