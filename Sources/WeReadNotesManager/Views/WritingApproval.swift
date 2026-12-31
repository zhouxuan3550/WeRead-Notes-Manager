import SwiftUI

struct WritingApproval: View {
    let draft: WritingDocument
    let automatic: Bool
    let approve: (String, AIProvider, String) -> Void
    let build: (String) -> String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var p
    @State private var thoughts = false
    @State private var provider = AIProvider.selected
    @State private var model = AIProvider.selected.model(in: .standard)

    var body: some View {
        let materials = draft.materials(includeThoughts: thoughts)
        let prompt = build(materials)
        VStack(alignment: .leading, spacing: 14) {
            ReadingHeader("核对初稿材料", detail: automatic ? "自动匹配" : "手动选材") {}
            Text(provider.label + " · " + model).foregroundStyle(p.textSecondary)
            Toggle("附带个人想法与书评", isOn: $thoughts)
            Text("以下是将发送的完整内容。未勾选时，纯想法不参与生成。")
                .font(.callout).foregroundStyle(p.textSecondary)
            Divider()
            ScrollView {
                Text(materials.isEmpty ? "没有可发送的原文，请重新选材或允许附带想法。" : prompt)
                    .lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("确认生成") { dismiss(); approve(prompt, provider, model) }
                    .flatActionButton(.accent).disabled(materials.isEmpty)
            }
        }.padding(.horizontal, 24).padding(.bottom, 20).frame(width: 540, height: 480)
        .background(p.background).foregroundStyle(p.textPrimary)
    }
}
