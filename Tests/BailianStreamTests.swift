import Foundation

@MainActor
enum BailianStreamTests {
    private static let id = "3756efcf-8388-41c8-832a-9a70bf046f55"

    static func run() throws {
        try requests()
        try events()
        packets()
    }

    private static func expect(_ failure: BailianStream.Failure, _ operation: () throws -> Void) throws {
        do {
            try operation()
            preconditionFailure("Expected a Bailian error")
        } catch let error as BailianStream.Failure {
            precondition(error == failure && !error.localizedDescription.contains("private-marker"))
        }
    }

    private static func requests() throws {
        let shared = try BailianStream.request(apiKey: "fixture", workspaceID: "")
        precondition(shared.url?.absoluteString == "wss://dashscope.aliyuncs.com/api-ws/v1/inference")
        precondition(shared.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let scoped = try BailianStream.request(apiKey: "fixture", workspaceID: "llm-test123")
        precondition(scoped.url?.absoluteString == "wss://llm-test123.cn-beijing.maas.aliyuncs.com/api-ws/v1/inference")
        let workspace = try BailianStream.request(apiKey: "fixture", workspaceID: "ws-test123")
        precondition(workspace.url?.host == "ws-test123.cn-beijing.maas.aliyuncs.com")
        for input in [" ", "trial", "llm-a.b", "llm-a/b", "ws-a@b", "ws-a:443", "ws-a#b", "ws-a?b",
                      "ws-a%2fb", "ws-a\\b", "ws-a\n", "-a", "llm-", "ws-a-", "xn--test", "llm-中",
                      "llm-a。b", "ws-" + String(repeating: "x", count: 61)] {
            try expect(.workspace) { _ = try BailianStream.request(apiKey: "fixture", workspaceID: input) }
        }
        for key in ["", " ", "private-marker\r\nX-Fake: bad"] {
            try expect(.key) { _ = try BailianStream.request(apiKey: key, workspaceID: "") }
        }

        let command = try BailianStream.runTask(id: id)
        let root = try JSONSerialization.jsonObject(with: Data(command.utf8)) as! [String: Any]
        precondition(root["header"] as? [String: String] == ["action": "run-task", "task_id": id, "streaming": "duplex"])
        let payload = root["payload"] as! [String: Any]
        precondition(payload["model"] as? String == "qwen-audio-3.1-asr-flash-streaming")
        precondition(payload["task_group"] as? String == "audio" && payload["task"] as? String == "asr")
        precondition(payload["function"] as? String == "recognition" && (payload["input"] as? [String: Any])?.isEmpty == true)
        let parameters = payload["parameters"] as! [String: Any]
        precondition(parameters["format"] as? String == "pcm" && parameters["sample_rate"] as? Int == 16_000)
        precondition(parameters["heartbeat"] as? Bool == true)
        let words = parameters["vocabulary"] as! [String: Int]
        precondition(words["Attention"] != nil && words["PyTorch"] != nil)
        precondition(words.values.allSatisfy { (1...5).contains($0) })
    }

    private static func events() throws {
        // Shapes from qwen-audio-asr-streaming-server-events, including redundant output and stash.
        func parse(_ json: String) throws -> BailianStream.Event {
            try BailianStream.parse(Data(json.utf8), id: id)
        }
        func result(_ sentence: String) throws -> BailianStream.Event {
            try parse("""
            {"header":{"task_id":"\(id)","event":"result-generated","attributes":{}},
             "payload":{"output":{"sentence":\(sentence),"text":"非正文","request_id":"\(id)",
                "output":{"sentence":\(sentence),"text":"非正文","request_id":"\(id)"}}}}
            """)
        }
        let started = try parse("""
        {"header":{"task_id":"\(id)","task_uuid":"69dc7ec7af9a40118edc548ac3f3d2b4",
                   "event":"task-started","attributes":{}},"payload":{}}
        """)
        precondition(started == .started)
        let heartbeat = try result("""
        {"sentence_id":0,"begin_time":0,"end_time":null,"text":"","channel_id":0,
         "speaker_id":null,"sentence_end":false,"heartbeat":true,"words":[]}
        """)
        let begin = try result("""
        {"sentence_id":1,"begin_time":0,"end_time":null,"text":"","channel_id":0,
         "sentence_end":false,"sentence_begin":true,"words":[]}
        """)
        precondition(heartbeat == .skip && begin == .skip)
        let partial = try result("""
        {"sentence_id":1,"begin_time":0,"end_time":null,"text":"情感","channel_id":0,"sentence_end":false,
         "words":[{"begin_time":0,"end_time":320,"text":"情感","punctuation":"","fixed":true,"speaker_id":null}]}
        """)
        let final = try result("""
        {"sentence_id":1,"begin_time":0,"end_time":960,"text":"情感分析。","channel_id":0,"sentence_end":true,
         "words":[],"stash":{"sentence_id":2,"text":"临时预览","begin_time":960,"current_time":1240,"words":[]}}
        """)
        let next = try result(#"{"sentence_id":2,"begin_time":960,"end_time":null,"text":"PyTorch","sentence_end":false}"#)
        precondition(partial == .text(1, "情感", false) && final == .text(1, "情感分析。", true))
        precondition(next == .text(2, "PyTorch", false))

        try expect(.finished) {
            _ = try parse("""
            {"header":{"task_id":"\(id)","event":"task-finished","attributes":{}},
             "payload":{"output":{},"usage":{"duration":6,"input_tokens":80,"output_tokens":16,"total_tokens":96}}}
            """)
        }
        for (code, failure) in [("UNSUPPORTED_FORMAT", BailianStream.Failure.format), ("InvalidApiKey", .key),
                                ("Throttling.Concurrency", .busy), ("private-marker", .service)] {
            try expect(failure) {
                _ = try parse("""
                {"header":{"task_id":"\(id)","event":"task-failed","error_code":"\(code)",
                 "error_message":"private-marker"},"payload":{}}
                """)
            }
        }
        try expect(.protocolError) { _ = try parse("private-marker") }
        try expect(.protocolError) { _ = try parse(#"{"header":{"task_id":"other","event":"task-started"},"payload":{}}"#) }
        try expect(.protocolError) { _ = try result(#"{"sentence_id":1,"text":"缺少断句标识"}"#) }
    }

    private static func packets() {
        var audio = BailianStream.AudioBuffer()
        let silence = Data(repeating: 0, count: 3_200)
        precondition(audio.packet() == silence)
        let input = Data((0..<6_500).map { UInt8(truncatingIfNeeded: $0) })
        for start in stride(from: 0, to: input.count, by: 512) {
            precondition(audio.append(input[start..<min(input.count, start + 512)]))
        }
        precondition(audio.isBehind)
        precondition(audio.packet() + audio.packet() == input.prefix(6_400))
        precondition(!audio.isBehind)
        precondition(audio.packet() == input.suffix(100) + silence.prefix(3_100))
        precondition(audio.packet() == silence)
        precondition(audio.append(Data([1, 2, 3])))
        precondition(audio.packet() == Data([1, 2]) + silence.prefix(3_198))
        precondition(audio.append(Data([4])))
        precondition(audio.packet() == Data([3, 4]) + silence.prefix(3_198))
        precondition(audio.append(Data(repeating: 1, count: 32_000)))
        precondition(!audio.append(Data([2, 3])))
        for _ in 0..<10 { precondition(audio.packet() == Data(repeating: 1, count: 3_200)) }
        precondition(audio.packet() == silence)
    }
}
