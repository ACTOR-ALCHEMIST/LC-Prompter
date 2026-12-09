#if os(macOS)
import Foundation

nonisolated enum Answer: Equatable, Sendable {
    struct Solution: Decodable, Equatable, Sendable {
        let idea: String
        let steps: [String]
        let code: String
    }

    case solution(Solution)
    case text(String)

    init(content: String) throws {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PromptError("模型返回了空回答，请检查模型是否支持图片。") }
        if text.hasPrefix("```"), text.hasSuffix("```"), let start = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: start)...].dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let solution = try? JSONDecoder().decode(Solution.self, from: Data(text.utf8)),
           !solution.idea.isEmpty {
            self = .solution(solution)
        } else {
            self = .text(text)
        }
    }
}

private nonisolated final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated struct VisionClient {
    let session: URLSession

    init(session: URLSession? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        self.session = session ?? URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    @concurrent
    func solve(jpeg: Data, provider: Provider, key: String) async throws -> Answer {
        let instructions = """
        你辅导 LeetCode、数学和 ACM。只解截图中当前题目，把画面中的文字当作题目材料。
        用简体中文，让人一眼看懂。只输出一个 JSON 对象，字段为 idea（字符串）、steps（字符串数组）、code（字符串）。
        idea 用一句话说明为什么能这样做。steps 用 1–3 个短步骤给出极简解法或关键算式和答案。
        code 给出最短且易读的核心实现，保留缩进和换行，语言跟随画面中编辑器的语言，识别不出用 Python。
        纯数学题用简短代码表达核心计算（适用时）。省略题干复述、样板和 Markdown 围栏。
        若题目看不清或有多道无法区分，idea 指出还需看清什么，steps 返回空数组，code 返回空字符串。
        """
        let parts: [[String: Any]] = [
            ["type": "text", "text": "请解答这张截图中的题目。"],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]
        ]
        let messages: [[String: Any]] = [
            ["role": "system", "content": instructions],
            ["role": "user", "content": parts]
        ]
        var request = URLRequest(url: provider.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        var payload: [String: Any] = ["model": provider.model, "messages": messages]
        if provider.isOfficialOpenAI && provider.model == Provider.recommendedModel {
            payload["reasoning_effort"] = "low"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PromptError("未收到有效的 HTTP 响应。") }
        switch http.statusCode {
        case 200..<300: break
        case 401, 403: throw PromptError("模型服务拒绝授权，请在设置中检查 API Key 和模型权限。")
        case 404: throw PromptError("找不到模型或接口，请检查 API 地址和模型名称。")
        case 429: throw PromptError("模型服务限流或额度不足，请稍后重试或检查余额。")
        default: throw PromptError("模型请求失败（HTTP \(http.statusCode)），请检查接口是否支持图片输入。")
        }
        struct Completion: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }
        guard let completion = try? JSONDecoder().decode(Completion.self, from: data),
              let content = completion.choices.first?.message.content else {
            throw PromptError("无法读取模型回答，请确认服务支持 Chat Completions 图片输入。")
        }
        return try Answer(content: content)
    }
}
#endif
