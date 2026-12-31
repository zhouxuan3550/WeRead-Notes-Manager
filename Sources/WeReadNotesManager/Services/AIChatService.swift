import Foundation

enum AIProvider: String, CaseIterable, Identifiable {
    case openAI
    case deepSeek
    case glm
    case minimax
    case aliyun
    case doubao
    case ollama

    var id: String { rawValue }

    var label: String {
        switch self {
        case .openAI: return "OpenAI"
        case .deepSeek: return "DeepSeek"
        case .glm: return "GLM"
        case .minimax: return "MiniMax"
        case .aliyun: return "阿里云"
        case .doubao: return "豆包"
        case .ollama: return "Ollama"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI: return "gpt-4.1-mini"
        case .deepSeek: return "deepseek-chat"
        case .glm: return "glm-4-flash"
        case .minimax: return "MiniMax-M3"
        case .aliyun: return "qwen-plus"
        case .doubao: return "doubao-seed-1-6-flash"
        case .ollama: return "gemma4:31b"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .openAI: return "sk- 开头的 OpenAI Key"
        case .deepSeek: return "sk- 开头的 DeepSeek Key"
        case .glm: return "智谱 AI / GLM API Key"
        case .minimax: return "MiniMax API Key"
        case .aliyun: return "阿里云百炼 API Key"
        case .doubao: return "火山方舟 / 豆包 API Key"
        case .ollama: return "本机模型无需密钥"
        }
    }

    var modelDefaultsKey: String {
        switch self {
        case .openAI: return "openAIModel"
        case .deepSeek: return "deepSeekModel"
        case .glm: return "glmModel"
        case .minimax: return "minimaxModel"
        case .aliyun: return "aliyunModel"
        case .doubao: return "doubaoModel"
        case .ollama: return "ollamaModel"
        }
    }

    var endpoint: String {
        switch self {
        case .openAI:
            return "https://api.openai.com/v1/chat/completions"
        case .deepSeek:
            return "https://api.deepseek.com/chat/completions"
        case .glm:
            return "https://open.bigmodel.cn/api/paas/v4/chat/completions"
        case .minimax:
            return "https://api.minimax.io/v1/chat/completions"
        case .aliyun:
            return "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
        case .ollama: return "http://127.0.0.1:11434/v1/chat/completions"
        case .doubao:
            return "https://ark.cn-beijing.volces.com/api/v3/chat/completions"
        }
    }

    static let selectionKey = "aiProvider"

    static var selected: AIProvider {
        UserDefaults.standard.string(forKey: selectionKey).flatMap(AIProvider.init(rawValue:)) ?? .openAI
    }

    var savedModel: String { model(in: .standard) }

    func model(in defaults: UserDefaults) -> String {
        let value = defaults.string(forKey: modelDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? defaultModel : value
    }

    var savedAPIKey: String {
        KeychainService.loadAPIKey(for: self)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

enum AINoteContext {
    static func build(_ notes: [ReadingNote]) throws -> String {
        let parts = notes.compactMap { note -> String? in
            guard !note.isInTrash, !note.isDemo else { return nil }
            let chapter = note.chapter.map { " · \($0)" } ?? ""
            var text = "【\(note.book?.title ?? "未知")\(chapter)】\n\(note.highlight)"
            if let thought = note.userNote, !thought.isEmpty {
                text += "\n我的想法：\(thought)"
            }
            return text
        }
        guard !parts.isEmpty else { throw AIChatServiceError.requestFailed("没有可发送的笔记。") }
        return parts.joined(separator: "\n\n")
    }
}

struct AIChatService {
    let provider: AIProvider
    let apiKey: String
    let model: String

    static func configured(
        defaults: UserDefaults = .standard,
        loadKey: (AIProvider) -> String? = { $0.savedAPIKey }
    ) throws -> Self {
        let raw = defaults.string(forKey: AIProvider.selectionKey) ?? AIProvider.openAI.rawValue
        guard let provider = AIProvider(rawValue: raw) else {
            throw AIChatServiceError.requestFailed("请在设置中重新选择 AI 供应商。")
        }
        if provider == .ollama {
            return Self(provider: provider, apiKey: "", model: provider.model(in: defaults))
        }
        guard let key = loadKey(provider)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw AIChatServiceError.requestFailed("请先在设置中配置 \(provider.label) API Key。")
        }
        return Self(provider: provider, apiKey: key, model: provider.model(in: defaults))
    }

    /// 兼容旧调用方：把流式结果聚合成一个完整字符串返回。
    @available(*, deprecated, message: "Use askStream for incremental rendering")
    func ask(input: String) async throws -> String {
        var collected = ""
        for try await chunk in askStream(input: input) {
            collected += chunk
        }
        return collected
    }

    /// RAG 增强：先检索相关笔记，再用 AI 回答。
    /// - Parameters:
    ///   - question: 用户问题
    ///   - context: 检索出来的相关笔记（已经格式化）
    /// - Returns: 流式文本流
    func askWithContext(question: String, context: String) -> AsyncThrowingStream<String, Error> {
        let input = """
        下面是用户笔记库中与问题最相关的片段：

        \(context)

        用户问题：
        \(question)

        要求：
        1. 仅基于上述片段回答，不要编造笔记中不存在的内容
        2. 引用具体片段时标注 [片段 N]
        3. 如果片段不足以回答，明确告知用户
        """
        return askStream(input: input)
    }

    /// 整本书总结（Feature 9）。
    func summarizeBook(title: String, author: String?, context: String) -> AsyncThrowingStream<String, Error> {
        let authorLine = author.map { "（作者：\($0)）" } ?? ""
        let input = """
        请基于以下用户从《\(title)》\(authorLine)中记录的划线和想法，整理出一份结构化的读书总结。

        要求：
        1. 【核心思想】用 3-5 个 bullet 提炼全书的中心论点
        2. 【关键主题】列出 3-5 个反复出现的主题，每个主题配 1-2 条最有代表性的原文摘录
        3. 【思考脉络】根据用户的「我的想法」梳理出他们的思考演化
        4. 【金句】挑出 5 条最值得反复回味的划线
        5. 【行动启发】基于用户想法，给出 3 条可执行的行动建议

        用户笔记：
        \(context)
        """
        return askStream(input: input)
    }
    ///
    /// 用法：
    /// ```swift
    /// for try await delta in service.askStream(input: prompt) {
    ///     answer += delta
    /// }
    /// ```
    func askStream(input: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var ticket: AIUsageMeter.Ticket?
                var output = ""
                var parser = AIChatResponseParser()
                do {
                    try Task.checkCancellation()
                    guard let url = URL(string: provider.endpoint) else {
                        throw AIChatServiceError.invalidURL
                    }

                    let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard provider == .ollama || !key.isEmpty else { throw AITaskError.noAPIKey }
                    let model = self.model.trimmingCharacters(in: .whitespacesAndNewlines)
                    if provider == .ollama && model.lowercased().hasSuffix("cloud") {
                        throw AIChatServiceError.requestFailed("请选择已下载的 Ollama 本地模型。")
                    }
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.timeoutInterval = provider == .ollama ? 240 : 75
                    if provider != .ollama { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: [
                        "model": model.isEmpty ? provider.defaultModel : model,
                        "messages": [
                            [
                                "role": "system",
                                "content": "你是一个帮助用户深度理解阅读笔记的中文阅读伙伴。回答要具体、有判断，不要空泛总结。"
                            ],
                            [
                                "role": "user",
                                "content": input
                            ]
                        ],
                        "temperature": 0.7,
                        "max_tokens": AIUsageMeter.outputLimit,
                        "stream": true
                    ])

                    ticket = try await AIUsageMeter.shared.reserve(input, provider: provider)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request, delegate: NoAIRedirect())
                    if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
                        var errorData = Data()
                        for try await byte in bytes.prefix(16_384) { errorData.append(byte) }
                        let message = AIChatResponseParser.errorMessage(from: errorData) ?? "请求失败，状态码 \(httpResponse.statusCode)。"
                        throw AIChatServiceError.requestFailed(message)
                    }

                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        if let delta = try parser.consume(line) { output += delta; continuation.yield(delta) }
                        if parser.done { break }
                    }
                    try Task.checkCancellation()
                    try parser.validateCompletion()
                    if let ticket { await AIUsageMeter.shared.finish(ticket, output: output, reported: parser.tokens) }
                    continuation.finish()
                } catch {
                    if let ticket { await AIUsageMeter.shared.finish(ticket, output: output, reported: parser.tokens) }
                    if provider == .ollama, error is URLError, !Task.isCancelled {
                        continuation.finish(throwing: AIChatServiceError.requestFailed("无法连接本机 Ollama，请确认服务已启动并检查模型名。"))
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private final class NoAIRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct AIChatResponseParser {
    private(set) var tokens: Int?
    private(set) var done = false
    private var stopped = false
    private var hasText = false
    private var errorEvent = false

    mutating func consume(_ line: String) throws -> String? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty || line.hasPrefix(":") || line.hasPrefix("id:") || line.hasPrefix("retry:") { return nil }
        if line.hasPrefix("event:") {
            errorEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces) == "error"
            return nil
        }

        let payload = line.hasPrefix("data:") ? line.dropFirst(5).trimmingCharacters(in: .whitespaces) : line
        if payload.isEmpty { return nil }
        let data = Data(payload.utf8)
        if errorEvent {
            throw AIChatServiceError.requestFailed(Self.errorMessage(from: data) ?? "AI 服务返回错误。")
        }
        if payload == "[DONE]" {
            done = true
            return nil
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIChatServiceError.invalidResponse
        }
        if let message = Self.errorMessage(from: json) {
            throw AIChatServiceError.requestFailed(message)
        }
        if let usage = json["usage"] as? [String: Any], let total = usage["total_tokens"] as? Int, total > 0 { tokens = total }
        guard let choices = json["choices"] as? [[String: Any]] else {
            if json["usage"] != nil { return nil }
            throw AIChatServiceError.invalidResponse
        }
        guard let first = choices.first else { return nil }
        if let reason = first["finish_reason"] as? String, !reason.isEmpty {
            guard reason == "stop" else { throw AIChatServiceError.incompleteResponse }
            stopped = true
        }

        let delta = first["delta"] as? [String: Any]
        let message = first["message"] as? [String: Any]
        let content = delta?["content"] ?? delta?["text"] ?? message?["content"] ?? first["text"]
        guard let content, !(content is NSNull) else { return nil }
        guard let text = content as? String else { throw AIChatServiceError.invalidResponse }
        guard !text.isEmpty else { return nil }
        if !hasText { hasText = text.contains { !$0.isWhitespace } }
        return text
    }

    func validateCompletion() throws {
        guard !errorEvent else { throw AIChatServiceError.invalidResponse }
        guard hasText else { throw AIChatServiceError.emptyResponse }
        // 部分兼容接口只返回 finish_reason，不再发送 [DONE]。
        guard done || stopped else { throw AIChatServiceError.incompleteResponse }
    }

    static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return errorMessage(from: json)
    }

    private static func errorMessage(from json: [String: Any]) -> String? {
        if let error = json["error"], !(error is NSNull) {
            return (error as? [String: Any])?["message"] as? String ?? error as? String ?? "AI 服务返回错误。"
        }
        if let base = json["base_resp"] as? [String: Any], let code = base["status_code"] as? Int, code != 0 {
            return base["status_msg"] as? String ?? "AI 服务返回错误（\(code)）。"
        }
        if let message = json["message"] as? String, json["choices"] == nil || json["code"] != nil {
            return message
        }
        return nil
    }
}

enum AIChatServiceError: LocalizedError {
    case invalidURL
    case requestFailed(String)
    case emptyResponse
    case invalidResponse
    case incompleteResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "AI 接口地址无效。"
        case .requestFailed(let message):
            return message
        case .invalidResponse:
            return "AI 返回的数据格式异常，请重试。"
        case .incompleteResponse:
            return "AI 回答被截断，请减少发送内容或重试。"
        case .emptyResponse:
            return "AI 没有返回可显示的内容。"
        }
    }
}
