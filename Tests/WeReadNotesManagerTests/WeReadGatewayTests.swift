import Foundation
import SwiftData
import XCTest
@testable import WeReadNotesManager

final class WeReadGatewayTests: XCTestCase {
    private static func reply(_ request: URLRequest, _ json: String, status: Int = 200) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (Data(json.utf8), response)
    }

    private func load(_ service: WeReadAPIService) async throws -> ImportResult {
        for try await event in service.fetchImportResultStream() {
            if case .completed(let result) = event { return result }
        }
        throw WeReadAPIError.invalidResponse
    }

    func testUpgradeMessageWithBooksMustNotAbortSync() async throws {
        let service = WeReadAPIService(apiKey: "fixture") { request in
            try Self.reply(request, #"{"books":[],"hasMore":0,"upgrade_info":{"message":"微信读书 Skill 有新版本","upgrade_url":"https://example.invalid"}}"#)
        }
        let result = try await load(service)
        XCTAssertTrue(result.notes.isEmpty)
        XCTAssertTrue(result.failures.isEmpty)
    }

    private actor Calls {
        var paths: [String] = []
        func add(_ name: String) { paths.append(name) }
    }

    @MainActor func testImportWithNotificationsOnEveryPage() async throws {
        let calls = Calls()
        let service = WeReadAPIService(apiKey: " fixture ") { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(body["skill_version"] as? String, "1.0.7")
            XCTAssertNil(body["params"])
            let path = try XCTUnwrap(body["api_name"] as? String)
            await calls.add(path)
            let fields: String
            switch path {
            case "/user/notebooks":
                if let lastSort = body["lastSort"] as? Int {
                    XCTAssertEqual(lastSort, 12)
                    fields = #""books":[],"hasMore":0"#
                } else {
                    fields = #""books":[{"bookId":"bk","book":{"title":"测试书"},"noteCount":1,"reviewCount":1,"sort":12}],"hasMore":1"#
                }
            case "/book/bookmarklist":
                XCTAssertEqual(body["bookId"] as? String, "bk")
                fields = #""updated":[{"markText":"一条摘录","range":"1-5","bookmarkId":"b"}]"#
            case "/review/list/mine":
                XCTAssertEqual(body["bookid"] as? String, "bk")
                fields = #""reviews":[{"review":{"content":"我的想法","abstract":"一条摘录","range":"1-5","reviewId":"r"}}],"hasMore":0"#
            default: throw WeReadAPIError.invalidResponse
            }
            return try Self.reply(request, #"{"errcode":0,"upgrade_info":{"message":"有新版"},\#(fields)}"#)
        }
        let result = try await load(service)
        let paths = await calls.paths
        XCTAssertEqual(paths.sorted(), ["/book/bookmarklist","/review/list/mine","/user/notebooks","/user/notebooks"])
        XCTAssertEqual(result.notes.count, 1)
        XCTAssertTrue(result.failures.isEmpty)
        let container = try ModelContainer(for: LibraryStore.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let summary = try await NoteImportActor(modelContainer: container).persist(result, fileName: "同步", fileType: "api", sourceName: "weread_skill")
        XCTAssertEqual(summary.notesCreated, 1)
        XCTAssertEqual(summary.message.components(separatedBy: "有新版").count, 2)
        let saved = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<ReadingNote>()).first)
        XCTAssertEqual(saved.highlight, "一条摘录")
        XCTAssertEqual(saved.userNote, "我的想法")
    }

    func testOnlyUpgradeOrInvalidPayloadIsNotSuccess() async throws {
        for body in [#"{"upgrade_info":{"message":"需要更新"}}"#, "{}", "not JSON", #"{"books":{}}"#] {
            let service = WeReadAPIService(apiKey: "fixture") { try Self.reply($0,body) }
            do { _ = try await load(service); XCTFail("不应将空回包作为同步成功") }
            catch let error as WeReadAPIError {
                let hint = UserFacingError.message(for:error,context:"同步微信读书")
                XCTAssertFalse(hint.contains("API Key"))
                XCTAssertEqual(hint.contains("检查树懒书摘更新"), body.contains("upgrade_info"))
            }
        }
    }

    func testErrorsTakePriorityOverAdvisory() async throws {
        for (status,body,expected) in [
            (401,"","授权"), (403,"","授权"), (429,"","频繁"), (503,"","无法连接"),
            (200,#"{"errcode":"401","upgrade_info":{"message":"提示"}}"#,"授权"),
            (200,#"{"errcode":-2,"errmsg":"数据不可用","upgrade_info":{"message":"提示"}}"#,"数据不可用")
        ] {
            let service = WeReadAPIService(apiKey: "fixture") { try Self.reply($0,body,status:status) }
            do { _ = try await load(service); XCTFail("服务错误必须上报") }
            catch {
                let hint = UserFacingError.message(for:error,context:"同步微信读书")
                XCTAssertTrue(hint.contains(expected), hint)
                XCTAssertFalse(hint.contains("升级"))
            }
        }
    }

    func testRateLimitDuringBookStopsSubsequentRequests() async throws {
        let calls = Calls()
        let service = WeReadAPIService(apiKey: "fixture") { request in
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            if body["api_name"] as? String == "/user/notebooks" {
                return try Self.reply(request, #"{"books":[{"bookId":"1","title":"甲","noteCount":1},{"bookId":"2","title":"乙","noteCount":1}]}"#)
            }
            await calls.add(try XCTUnwrap(body["bookId"] as? String))
            return try Self.reply(request, "", status:429)
        }
        do { _ = try await load(service); XCTFail("限流后应停止") }
        catch WeReadAPIError.rateLimited {}
        let paths = await calls.paths
        XCTAssertEqual(paths,["1"])
    }
}
