import SwiftUI

struct AssistantSubmit: View {
    let busy: Bool
    let ready: Bool
    var retry = false
    let stop: () -> Void
    let send: () -> Void

    var body: some View {
        if busy {
            Button("停止", systemImage: "stop.fill", action: stop).flatActionButton(height: 30)
        } else {
            Button(retry ? "重试" : "发送", systemImage: "arrow.up", action: send)
                .flatActionButton(.accent, height: 30)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!ready)
        }
    }
}

struct AssistantComposer: View {
    @Binding var question: String
    let busy: Bool
    let enabled: Bool
    var retry = false
    let stop: () -> Void
    let send: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("向所选书摘提问…", text: $question, axis: .vertical)
                .textFieldStyle(.plain).focused($focused).lineLimit(2...4).disabled(busy)
                .padding(10).appFieldSurface(isActive: focused)
            HStack {
                AssistantModelLabel()
                Spacer()
                AssistantSubmit(busy: busy, ready: enabled && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                retry: retry, stop: stop, send: send)
            }
        }
    }
}

struct AssistantModelLabel: View {
    @AppStorage(AIProvider.selectionKey) private var provider = AIProvider.openAI
    @Environment(\.themePalette) private var p
    var body: some View {
        Text(provider.label + " · " + provider.savedModel)
            .font(.callout).foregroundStyle(p.textSecondary).lineLimit(1).help(provider.savedModel)
    }
}
