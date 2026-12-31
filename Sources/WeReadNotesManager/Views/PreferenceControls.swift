import SwiftUI

struct PreferenceRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var control: () -> Control
    @Environment(\.themePalette) private var p

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(p.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.callout).foregroundStyle(p.textSecondary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            control().fixedSize(horizontal: true, vertical: false)
        }.padding(.vertical, 15)
    }
}

struct PreferenceKeyField: View {
    let title: String
    let placeholder: String
    @Binding var value: String
    let saved: String
    let message: String?
    let paste: () -> Void
    let save: () -> Void
    let clear: () -> Void
    @Environment(\.themePalette) private var p
    @FocusState private var focused: Bool

    var body: some View {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = trimmed != saved
        VStack(alignment: .leading, spacing: 12) {
            PreferenceRow(title: title, subtitle: "保存在这台 Mac 的系统钥匙串中") {
                Text(changed ? "未保存" : (saved.isEmpty ? "未配置" : "已保存"))
                    .foregroundStyle(changed ? p.warning : p.textSecondary)
            }
            SecureField(placeholder, text: $value)
                .accessibilityLabel(title).focused($focused)
                .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 36)
                .appFieldSurface(isActive: focused)
            HStack(spacing: 10) {
                Button("粘贴", systemImage: "doc.on.clipboard", action: paste).flatActionButton(height: 30)
                Button("保存", systemImage: "key", action: save).flatActionButton(.accent, height: 30)
                    .disabled(trimmed.isEmpty || !changed)
                Spacer()
                KeyRemoval(title: title, input: $value, saved: saved, remove: clear)
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.bottom, 12)
    }
}

extension View {
    func preferenceField(width: CGFloat) -> some View {
        textFieldStyle(.plain).padding(.horizontal, 10).frame(width: width, height: 32).appFieldSurface()
    }
}

struct KeyRemoval: View {
    let title: String
    @Binding var input: String
    let saved: String
    let remove: () -> Void
    @State private var confirm = false

    var body: some View {
        if input != saved {
            Button(saved.isEmpty ? "清空输入" : "撤销更改") { input = saved }
                .flatActionButton(height: 30)
        } else if !saved.isEmpty {
            Button("删除密钥", role: .destructive) { confirm = true }
                .flatActionButton(.destructive, height: 30)
                .confirmationDialog("删除本机保存的" + title + "？", isPresented: $confirm, titleVisibility: .visible) {
                    Button("删除密钥", role: .destructive, action: remove)
                    Button("取消", role: .cancel) {}
                } message: { Text("不会删除书摘。下次使用此服务需要重新输入密钥。") }
        }
    }
}
