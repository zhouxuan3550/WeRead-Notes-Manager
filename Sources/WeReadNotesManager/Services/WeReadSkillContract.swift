import Foundation

// 版本号是唯一允许从远端采用的值。网关、鉴权和请求参数始终由应用定义。
enum WeReadSkillContract {
    static let bundled = "1.0.7"
    static let gateway = URL(string: "https://i.weread.qq.com/api/agent/gateway")!

    static func valid(_ version: String) -> Bool {
        version.range(of: #"^1\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\z"#, options: .regularExpression) != nil
            && !AppUpdateService.isVersion(bundled, newerThan: version)
    }

    static func compatibleVersion(skill: String, notes: String) -> String? {
        let lines = skill.components(separatedBy: .newlines)
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        let header = lines[1..<end]
        let versions = header.filter { $0.hasPrefix("  version: ") }
        guard header.contains("name: weread-skills"), versions.count == 1,
              let index = header.firstIndex(of: "metadata:"), index + 1 < end,
              lines[index+1] == versions[0],
              lines.contains("POST " + gateway.absoluteString),
              skill.contains("Authorization: Bearer $WEREAD_API_KEY"),
              skill.contains("application/json"), skill.contains("业务参数平铺在 body 顶层"),
              skill.contains("`notes.md`") else { return nil }
        let version = String(versions[0].dropFirst("  version: ".count))
        guard valid(version), skill.contains("\"skill_version\":\"\(version)\"") else { return nil }

        let sections = ("\n" + notes).components(separatedBy: "\n### ")
        for endpoint in endpoints {
            let matches = sections.filter { $0.hasPrefix("`\(endpoint.name)`") }
            guard matches.count == 1, endpoint.matches(matches[0]) else { return nil }
        }
        return version
    }

    private static let endpoints = [
        Endpoint(name: "/user/notebooks", inputs: ["count":"int", "lastSort":"int"],
                 fields: ["hasMore", "books[].bookId", "books[].book", "books[].sort",
                          "books[].noteCount", "books[].reviewCount"]),
        Endpoint(name: "/book/bookmarklist", inputs: ["bookId":"string"],
                 fields: ["updated", "updated[].bookmarkId", "updated[].markText", "updated[].range",
                          "updated[].createTime", "updated[].chapterUid", "chapters[].chapterUid", "chapters[].title"]),
        Endpoint(name: "/review/list/mine", inputs: ["bookid":"string", "synckey":"int", "count":"int"],
                 fields: ["hasMore", "synckey", "reviews", "reviews[].review.reviewId", "reviews[].review.content",
                          "reviews[].review.abstract", "reviews[].review.range", "reviews[].review.createTime",
                          "reviews[].review.chapterUid", "reviews[].review.chapterName"])
    ]

    private struct Endpoint {
        let name: String
        let inputs: [String:String]
        let fields: Set<String>

        func matches(_ section: String) -> Bool {
            let parts = section.components(separatedBy: "**回包：**")
            guard parts.count == 2, parts[0].contains("**请求参数：**") else { return false }
            var found = Set<String>()
            for row in rows(parts[0]) {
                guard row.count == 4, found.insert(row[0]).inserted else { return false }
                if let type = inputs[row[0]] {
                    guard row[1] == type, row[2] == (type == "string" ? "是" : "否") else { return false }
                } else if row[2] != "否" { return false }
            }
            return Set(inputs.keys).isSubset(of: found) && fields.isSubset(of: rows(parts[1]).map { $0[0] })
        }

        private func rows(_ text: String) -> [[String]] {
            text.split(separator: "\n").compactMap { line in
                let row = line.trimmingCharacters(in: .whitespaces)
                guard row.hasPrefix("|") else { return nil }
                let cells = row.split(separator: "|").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " `")) }
                guard let first = cells.first, first != "参数", first != "字段", !first.hasPrefix("---") else { return nil }
                return cells
            }
        }
    }
}

final class WeReadNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum WeReadSkillSource {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 5
        return URLSession(configuration: config)
    }()

    // 固定同一个提交，避免两次读取之间 main 移动。只读公开元数据，不接受回包中的链接。
    static func check() async throws -> String? {
        let sha = try await read("https://api.github.com/repos/Tencent/WeChatReading/commits/main",
                                 accept: "application/vnd.github.sha").trimmingCharacters(in: .whitespacesAndNewlines)
        guard sha.count == 40, sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw URLError(.cannotParseResponse)
        }
        let base = "https://raw.githubusercontent.com/Tencent/WeChatReading/\(sha)/skills/"
        async let skill = read(base + "SKILL.md")
        async let notes = read(base + "notes.md")
        return try await WeReadSkillContract.compatibleVersion(skill: skill, notes: notes)
    }

    private static func read(_ path: String, accept: String = "text/plain") async throws -> String {
        guard let url = URL(string: path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request, delegate: WeReadNoRedirect())
        let limit = 128 * 1024
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.expectedContentLength <= limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }
}
