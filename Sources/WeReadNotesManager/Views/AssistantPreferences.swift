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
        VStack(alignment: .leading, spacing: 0) {
            PreferenceRow(title: "本月用量", subtitle: "\(calls) 次调用  ·  \(tokens.formatted()) tokens") {
                Text("估算 ¥\(cost, specifier: "%.3f")").monospacedDigit()
            }
            if provider != .ollama {
                Divider()
                PreferenceRow(title: "\(provider.label) 综合单价", subtitle: "元 / 千 tokens，未设单价时不计费用") {
                    TextField("未设置", value: $price, format: .number.precision(.fractionLength(0...6)))
                        .preferenceField(width: 110).accessibilityLabel("每千 tokens 单价")
                }
                Divider()
                PreferenceRow(title: "云端月预算（元）", subtitle: "0 表示不限。按用量或文本长度估算，不是账单硬上限。") {
                    TextField("不限", value: $budget, format: .number)
                        .preferenceField(width: 110).accessibilityLabel("云端月预算")
                }
            }
            Divider()
            PreferenceRow(title: "每天首次进入首页时生成洞察",
                          subtitle: "开启后，每天最多自动向 \(provider.label) 发送 6 条书摘及想法。关闭不影响手动生成。") {
                Toggle("每日洞察", isOn: Binding(
                    get: { dailyEnabled && dailyProvider == provider.rawValue },
                    set: { dailyEnabled = $0; dailyProvider = $0 ? provider.rawValue : "" }
                )).labelsHidden().toggleStyle(.switch)
            }
        }
        .onChange(of: budget) { if budget < 0 { budget = 0 } }
        .onChange(of: price) { if price < 0 { price = 0 } }
    }
}
