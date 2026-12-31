import XCTest
@testable import WeReadNotesManager

final class AIConfigurationAndStreamTests: XCTestCase {
    func testProviderKeyAndModelStayTogether() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for provider in AIProvider.allCases {
            defaults.set(provider.rawValue, forKey: "aiProvider")
            defaults.set("  \(provider.rawValue)-custom\n", forKey: provider.modelDefaultsKey)
            if provider == .ollama {
                let service = try AIChatService.configured(defaults: defaults) { _ in XCTFail("本地模型不应读取密钥"); return nil }
                XCTAssertTrue(service.apiKey.isEmpty)
                XCTAssertEqual(service.model, "ollama-custom")
                XCTAssertEqual(URL(string: service.provider.endpoint)?.host, "127.0.0.1")
                continue
            }
            let service = try AIChatService.configured(defaults: defaults) { "  test-\($0.rawValue)\n" }
            XCTAssertEqual(service.provider, provider)
            XCTAssertEqual(service.apiKey, "test-\(provider.rawValue)")
            XCTAssertEqual(service.model, "\(provider.rawValue)-custom")
            defaults.set(" ", forKey: provider.modelDefaultsKey)
            XCTAssertEqual(provider.model(in: defaults), provider.defaultModel)
            XCTAssertThrowsError(try AIChatService.configured(defaults: defaults) { _ in " \n" })
        }
        defaults.set("unknown", forKey: "aiProvider")
        XCTAssertThrowsError(try AIChatService.configured(defaults: defaults) { _ in XCTFail(); return nil })
    }

    func testContextIncludesLastSelectionButNeverTrash() throws {
        let notes = (1...25).map { ReadingNote(highlight: "摘录#\($0)#", userNote: "想法#\($0)#") }
        notes[5].isDeleted = true
        let context = try AINoteContext.build(notes)
        for i in 1...25 {
            XCTAssertEqual(context.contains("摘录#\(i)#"), i != 6)
            XCTAssertEqual(context.contains("想法#\(i)#"), i != 6)
        }
        XCTAssertThrowsError(try AINoteContext.build([notes[5]]))
        XCTAssertThrowsError(try AINoteContext.build([]))
    }

    private let chunk = #"data: {"choices":[{"delta":{"content":"正文 "}}]}"#

    private func parse(_ lines: [String]) throws -> String {
        var parser = AIChatResponseParser()
        var result = ""
        for line in lines {
            result += try parser.consume(line) ?? ""
            if parser.done { break }
        }
        try parser.validateCompletion()
        return result
    }

    func testStreamCompletionAndWhitespace() throws {
        XCTAssertEqual(try parse([": ping", chunk, #"data: {"choices":[],"usage":{}}"#, "data:[DONE]"]), "正文 ")
        XCTAssertEqual(try parse([chunk, #"data: {"choices":[{"text":"结束","finish_reason":"stop"}]}"#]), "正文 结束")
    }

    func testEmptyMalformedAndTruncatedStreamsFail() {
        XCTAssertThrowsError(try parse([]))
        XCTAssertThrowsError(try parse([": ping", "data: [DONE]"]))
        XCTAssertThrowsError(try parse([#"data: {"choices":[{"delta":{"content":"  "}}]}"#, "data: [DONE]"]))
        XCTAssertThrowsError(try parse([chunk]))
        XCTAssertThrowsError(try parse([chunk, "data: {", "data: [DONE]"]))
        XCTAssertThrowsError(try parse([chunk, #"data: {"choices":[{"delta":{"content":5}}]}"#, "data: [DONE]"]))
        XCTAssertThrowsError(try parse([chunk, #"data: {"choices":[{"finish_reason":"length"}]}"#, "data: [DONE]"]))
    }

    func testProviderErrorsEvenAfterText() {
        for line in [#"data: {"error":{"message":"失败"}}"#, #"{"message":"失败"}"#,
                     #"data: {"base_resp":{"status_code":1,"status_msg":"失败"}}"#] {
            XCTAssertThrowsError(try parse([chunk, line, "data: [DONE]"])) {
                XCTAssertEqual($0.localizedDescription, "失败")
            }
        }
        XCTAssertThrowsError(try parse(["event: error", "data: failure"]))
    }

    func testHTTPErrorPayloads() {
        let nested = Data(#"{"error":{"message":"额度不足"}}"#.utf8)
        XCTAssertEqual(AIChatResponseParser.errorMessage(from: nested), "额度不足")
        XCTAssertNil(AIChatResponseParser.errorMessage(from: Data("<html>502</html>".utf8)))
    }
}
