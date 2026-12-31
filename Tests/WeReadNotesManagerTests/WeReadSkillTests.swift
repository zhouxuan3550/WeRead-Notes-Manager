import Foundation
import XCTest
@testable import WeReadNotesManager

final class WeReadSkillTests: XCTestCase {
    private let skill = """
    ---
    name: weread-skills
    metadata:
      version: 1.0.8
    ---
    `notes.md`
    POST https://i.weread.qq.com/api/agent/gateway
    Authorization: Bearer $WEREAD_API_KEY
    application/json
    业务参数平铺在 body 顶层
    {"api_name":"/user/notebooks","count":100,"skill_version":"1.0.8"}
    """

    private var notes: String {
        func table(_ path: String, _ parameters: [String], _ fields: String) -> String {
            let rows = parameters.map { "| `\($0)` | \($0.lowercased() == "bookid" ? "string | 是" : "int | 否") | 参数 |" }
            let outputs = fields.split(separator: " ").map { "| `\($0)` | 字段 |" }
            return "\n### `\(path)`\n**请求参数：**\n" + rows.joined(separator: "\n")
                + "\n**回包：**\n" + outputs.joined(separator: "\n")
        }
        return table("/user/notebooks", ["count","lastSort"],
                     "books[].book books[].bookId books[].noteCount books[].reviewCount books[].sort hasMore")
            + table("/book/bookmarklist", ["bookId"],
                    "updated updated[].markText updated[].range updated[].bookmarkId updated[].chapterUid updated[].createTime chapters[].chapterUid chapters[].title")
            + table("/review/list/mine", ["bookid","count","synckey"],
                    "reviews reviews[].review.reviewId reviews[].review.content reviews[].review.abstract reviews[].review.range reviews[].review.chapterName reviews[].review.chapterUid reviews[].review.createTime synckey hasMore")
    }

    func testContractRequiresTheThreeMatchingTables() {
        XCTAssertEqual(WeReadSkillContract.compatibleVersion(skill: skill, notes: notes), "1.0.8")
        for field in ["noteCount", "lastSort", "updated[].markText", "review.content", "bookid", "synckey", "/review/list/mine"] {
            let changed = notes.replacingOccurrences(of: field, with: "different")
            XCTAssertNil(WeReadSkillContract.compatibleVersion(skill: skill, notes: changed), field)
        }
        for extra in ["| `required` | int | 是 | 新增 |", "| `bookId` | string | 是 | 重复 |"] {
            let changed = notes.replacingOccurrences(of: "**回包：**", with: extra + "\n**回包：**")
            XCTAssertNil(WeReadSkillContract.compatibleVersion(skill: skill, notes: changed))
        }
        let extra = notes.replacingOccurrences(of: "**回包：**", with: "| `extra` | int | 否 | 选填 |\n**回包：**")
        XCTAssertEqual(WeReadSkillContract.compatibleVersion(skill: skill, notes: extra), "1.0.8")
    }

    func testRejectUntrustedVersionsAndGatewayChanges() {
        for bad in ["0.1.2","1.0.6","2.0.0","1.2.3.4","1.2","1.2.3/other","1.2.3-beta","1.2.03","1.2.3\n"] {
            XCTAssertFalse(WeReadSkillContract.valid(bad))
        }
        for field in ["i.weread.qq.com", "Bearer", "metadata:", "skill_version", "业务参数平铺"] {
            XCTAssertNil(WeReadSkillContract.compatibleVersion(skill: skill.replacingOccurrences(of: field, with: "changed"), notes: notes))
        }
    }

    func testOfficialContractWhenRequested() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SLOTH_CHECK_WEREAD_DOCS"] == "1")
        let version = try await WeReadSkillSource.check()
        print("Official WeRead Skill:", version ?? "not compatible")
        XCTAssertNotNil(version)
    }

    private actor Log {
        var values: [String] = []
        func record(_ value: String) { values.append(value) }
    }

    private func isolated(_ check: @escaping WeReadSkillUpdates.Check = { "1.0.8" }) -> WeReadSkillUpdates {
        let suite = "test.weread." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return WeReadSkillUpdates(suite: suite, check: check)
    }

    func testSingleFlightDailyCacheAndOfflineRecovery() async {
        let log = Log()
        let updates = isolated {
            await log.record("check")
            if await log.values.count == 1 { throw URLError(.notConnectedToInternet) }
            return "1.0.8"
        }
        let now = Date()
        for _ in 0..<10 { await updates.schedule(now: now) }
        await updates.waitForCheck()
        let offline = await updates.selected
        XCTAssertEqual(offline, "1.0.7")
        for delta: Double in [3599, 3601, 4000, 86000] {
            await updates.schedule(now: now.addingTimeInterval(delta))
            await updates.waitForCheck()
        }
        let calls = await log.values
        let selected = await updates.selected
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(selected, "1.0.8")
    }

    func testLastKnownGoodSurvivesRestartAndRejection() async {
        let suite = "test.weread." + UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let updates = WeReadSkillUpdates(suite: suite) { "1.0.8" }
        await updates.schedule()
        await updates.waitForCheck()
        await updates.confirm("1.0.8")
        let restored = WeReadSkillUpdates(suite: suite) { "1.0.9" }
        await restored.schedule(now: Date().addingTimeInterval(90000))
        await restored.waitForCheck()
        let selected = await restored.selected
        XCTAssertEqual(selected, "1.0.9")
        let fallback = await restored.recover(from: "1.0.9", mandatory: false)
        XCTAssertEqual(fallback, "1.0.8")
        let again = WeReadSkillUpdates(suite: suite) { "1.0.9" }
        await again.schedule(now: Date().addingTimeInterval(180000))
        await again.waitForCheck()
        let after = await again.selected
        XCTAssertEqual(after, "1.0.8")
    }

    private func sync(_ updates: WeReadSkillUpdates, _ log: Log,
                      respond: @escaping @Sendable (String,String) throws -> (Int,String)) async throws -> ImportResult {
        let service = WeReadAPIService(apiKey: "fixture", updates: updates) { request in
            XCTAssertEqual(request.url, WeReadSkillContract.gateway)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String:Any])
            let version = try XCTUnwrap(body["skill_version"] as? String)
            let name = try XCTUnwrap(body["api_name"] as? String)
            await log.record(version)
            let (status,text) = try respond(version,name)
            return (Data(text.utf8), HTTPURLResponse(url: WeReadSkillContract.gateway, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        for try await event in service.fetchImportResultStream() {
            if case .completed(let result) = event { return result }
        }
        throw WeReadAPIError.invalidResponse
    }

    func testNoReplayOnAdvisoryAndVersionPinnedForAllPages() async throws {
        let updates = isolated()
        let log = Log()
        let result = try await sync(updates, log) { _, path in
            if path == "/user/notebooks" {
                return (200,#"{"books":[{"bookId":"1","title":"甲","noteCount":1}],"upgrade_info":{"upgrade_url":"https://example.invalid"}}"#)
            }
            return (200,#"{"updated":[{"markText":"原文"}]}"#)
        }
        await updates.waitForCheck()
        let versions = await log.values
        let next = await updates.selected
        XCTAssertEqual(result.notes.count, 1)
        XCTAssertEqual(versions, ["1.0.7","1.0.7"])
        XCTAssertEqual(next, "1.0.8")
    }

    func testMandatoryUpgradeRetriesOnceWithCheckedVersion() async throws {
        let updates = isolated()
        let log = Log()
        let result = try await sync(updates,log) { version, _ in
            version == "1.0.7" ? (426,"") : (200,#"{"books":[]}"#)
        }
        let calls = await log.values
        XCTAssertTrue(result.notes.isEmpty)
        XCTAssertEqual(calls, ["1.0.7","1.0.8"])
    }

    func testBrokenCandidateDiscardsItsWholeAttempt() async throws {
        let updates = isolated()
        let log = Log()
        await updates.schedule()
        await updates.waitForCheck()
        let result = try await sync(updates,log) { version, path in
            if path == "/user/notebooks" { return (200,#"{"books":[{"bookId":"1","title":"甲","noteCount":1}]}"#) }
            return version == "1.0.8" ? (200,#"{"updated":[{"markText":"不应导入"},{"renamed":"坏数据"}]}"#)
                                      : (200,#"{"updated":[{"markText":"正常数据"}]}"#)
        }
        let calls = await log.values
        let after = await updates.selected
        XCTAssertEqual(result.notes.map(\.highlight), ["正常数据"])
        XCTAssertEqual(calls, ["1.0.8","1.0.8","1.0.7","1.0.7"])
        XCTAssertEqual(after, "1.0.7")
    }

    func testNeverRetryCredentialNetworkOrRateLimitErrors() async {
        for status in [0,401,403,429,503] {
            let updates = isolated()
            await updates.schedule()
            await updates.waitForCheck()
            let log = Log()
            do {
                _ = try await sync(updates,log) { _,_ in
                    if status == 0 { throw URLError(.timedOut) }
                    return (status,"")
                }
                XCTFail()
            } catch {
                XCTAssertFalse(error.localizedDescription.contains("升级"))
            }
            let calls = await log.values
            XCTAssertEqual(calls, ["1.0.8"])
        }
    }

    func testFailedFallbackIsBoundedAndNoResultsEscape() async {
        for bad in ["not json", #"{"books":[{"bookId":"x","title":"甲","reviewCount":"changed","noteCount":1}]}"#] {
            let updates = isolated()
            await updates.schedule()
            await updates.waitForCheck()
            let log = Log()
            do {
                _ = try await sync(updates,log) { _,_ in (200,bad) }
                XCTFail("不能返回不完整的数据")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains("API Key"))
            }
            let calls = await log.values
            let selected = await updates.selected
            XCTAssertEqual(calls, ["1.0.8","1.0.7"])
            XCTAssertEqual(selected, "1.0.7")
        }
    }

    func testConfirmedVersionCanRollBackAfterLaterSchemaChange() async throws {
        let updates = isolated()
        await updates.schedule()
        await updates.waitForCheck()
        let log = Log()
        _ = try await sync(updates,log) { _,path in
            path == "/user/notebooks" ? (200,#"{"books":[{"bookId":"a","title":"书","reviewCount":1}]}"#)
                : (200,#"{"reviews":[{"review":{"content":"我的想法"}}]}"#)
        }
        let result = try await sync(updates,log) { version,_ in
            version == "1.0.8" ? (200,#"{"renamed":[]}"#) : (200,#"{"books":[]}"#)
        }
        let calls = await log.values
        XCTAssertEqual(calls, ["1.0.8","1.0.8","1.0.8","1.0.7"])
        XCTAssertTrue(result.notes.isEmpty)
    }

    func testPaginationFailureCannotBecomePartialSuccess() async {
        for body in [#"{"books":[],"hasMore":1}"#, #"{"books":[{"bookId":"1","title":"甲","noteCount":1,"sort":10}],"hasMore":1}"#] {
            let log = Log()
            do {
                _ = try await sync(isolated { nil },log) { _,_ in
                    (200,body)
                }
                XCTFail()
            } catch WeReadAPIError.contractChanged {} catch { XCTFail(error.localizedDescription) }
            let calls = await log.values
            XCTAssertLessThanOrEqual(calls.count, 2)
        }
    }
}
