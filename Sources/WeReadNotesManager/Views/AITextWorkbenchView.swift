import AppKit
import SwiftUI

struct AIModelField: View {
    let provider: AIProvider
    @AppStorage private var model: String

    init(provider: AIProvider) {
        self.provider = provider
        _model = AppStorage(wrappedValue: provider.defaultModel, provider.modelDefaultsKey)
    }

    var body: some View {
        TextField(provider.defaultModel, text: $model)
    }
}

struct AITextRequest: Identifiable {
    let id = UUID()
    let title: String
    let notes: [ReadingNote]
    let defaultQuestion: String
}

struct AITextWorkbenchView: View {
    let request: AITextRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themePalette) private var palette
    @AppStorage(AIProvider.selectionKey) private var provider = AIProvider.openAI
    @State private var apiKey = ""
    @State private var question = ""
    @State private var answer = ""
    @State private var statusMessage: String?
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(request.title)
                        .font(.system(size: 19, weight: .semibold))
                    Text(provider.label)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            providerSelector
                .disabled(isAsking)

            HStack(spacing: 10) {
                SecureField(provider.keyPlaceholder, text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                AIModelField(provider: provider)
                    .id(provider)
                    .disabled(isAsking)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Button("保存 Key") { saveKey() }
                    .flatActionButton(height: 30)
                    .disabled(isAsking || cleanedAPIKey.isEmpty)
            }

            TextEditor(text: $question)
                .font(.system(size: 14))
                .frame(height: 110)
                .scrollContentBackground(.hidden)
                .padding(8)
                .appFieldSurface()

            HStack {
                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    ask()
                } label: {
                    Label(isAsking ? "思考中..." : "提问", systemImage: "paperplane")
                }
                .flatActionButton(.accent, height: 32)
                .disabled(isAsking || cleanedAPIKey.isEmpty || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ScrollView {
                Text(answer.isEmpty ? "AI 回答会显示在这里。" : answer)
                    .font(.system(size: 14))
                    .foregroundStyle(answer.isEmpty ? .secondary : .primary)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .appFieldSurface()
        }
        .padding(22)
        .frame(width: 680, height: 720)
        .background(AppBackdrop())
        .onAppear { question = request.defaultQuestion }
        .onChange(of: provider, initial: true) { _, newProvider in
            apiKey = newProvider.savedAPIKey
            statusMessage = nil
        }
    }

    private var cleanedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var providerSelector: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3),
            spacing: 2
        ) {
            ForEach(AIProvider.allCases) { item in
                Button {
                    provider = item
                } label: {
                    Text(item.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(provider == item ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(provider == item ? palette.surfaceElevated.opacity(0.72) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.surface.opacity(0.58))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(palette.borderSubtle, lineWidth: 0.8)
        )
    }

    private func saveKey() {
        do {
            try KeychainService.saveAPIKey(cleanedAPIKey, for: provider)
            statusMessage = "\(provider.label) Key 已保存。"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func ask() {
        guard let context = try? AINoteContext.build(request.notes) else {
            statusMessage = "没有可发送的笔记。"
            return
        }
        saveKey()
        isAsking = true
        answer = ""
        statusMessage = "正在生成..."

        let input = """
        下面是阅读上下文：

        \(context)

        用户问题：
        \(question.trimmingCharacters(in: .whitespacesAndNewlines))
        """

        let service = AIChatService(provider: provider, apiKey: cleanedAPIKey, model: provider.savedModel)
        Task {
            do {
                for try await delta in service.askStream(input: input) {
                    answer += delta
                }
                statusMessage = "已完成。"
                isAsking = false
            } catch {
                answer = ""
                statusMessage = error.localizedDescription
                isAsking = false
            }
        }
    }
}
