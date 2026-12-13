import Foundation

private nonisolated final class BailianNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class BailianStream {
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var reader: Task<Void, Never>?
    private var writer: Task<Void, Never>?
    private var onFailure: (@MainActor (String) -> Void)?
    private var audio = AudioBuffer()
    private var lastEvent = ContinuousClock.now
    private var pingPending = false
    private var sendingSince: ContinuousClock.Instant?

    init() {}
    isolated deinit { stop() }

    func start(apiKey: String, workspaceID: String,
               onText: @escaping @MainActor (_ id: Int, _ text: String, _ isFinal: Bool) -> Void,
               onFailure: @escaping @MainActor (String) -> Void) async throws {
        stop()
        try Task.checkCancellation()
        let request = try Self.request(apiKey: apiKey, workspaceID: workspaceID)
        let id = UUID().uuidString.lowercased()
        let command = try Self.runTask(id: id)
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: BailianNoRedirect(), delegateQueue: nil)
        let socket = session.webSocketTask(with: request)
        self.session = session
        self.socket = socket

        // Bound the entire upgrade + run-task exchange, even if the peer never replies.
        let deadline = ContinuousClock.now + .seconds(12)
        let timeout = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            try Task.checkCancellation()
            socket.cancel()
        }
        defer { timeout.cancel() }
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                socket.resume()
                try await socket.send(.string(command))
                guard try await Self.receive(socket, id: id) == .started else { throw Failure.protocolError }
            } onCancel: {
                socket.cancel()
            }
            try Task.checkCancellation()
            guard self.socket === socket else { throw CancellationError() }
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
        } catch {
            guard self.socket === socket else { throw CancellationError() }
            let failure = Self.failure(error, socket: socket)
            stop()
            try Task.checkCancellation()
            throw ContinuousClock.now >= deadline ? Failure.timeout : failure
        }

        self.onFailure = onFailure
        lastEvent = .now
        reader = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    let event = try await Self.receive(socket, id: id)
                    guard let self, self.socket === socket else { return }
                    self.lastEvent = .now
                    switch event {
                    case .text(let id, let text, let isFinal): onText(id, text, isFinal)
                    case .skip: continue
                    case .started: throw Failure.protocolError
                    }
                }
            } catch {
                self?.fail(Self.failure(error, socket: socket), socket: socket)
            }
        }

        // A little startup slack absorbs capture jitter. Keep sending silence when
        // a system audio source produces no buffers, so heartbeat stays effective.
        writer = Task { [weak self] in
            var next = ContinuousClock.now + .milliseconds(150)
            while !Task.isCancelled {
                do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
                guard let self, self.socket === socket else { return }
                self.tick(socket)
                next = max(next + .milliseconds(100), .now)
            }
        }
    }

    func send(_ pcm: Data) {
        guard let socket, writer != nil, !pcm.isEmpty else { return }
        if !audio.append(pcm) { fail(.backlog, socket: socket) }
    }

    private func tick(_ socket: URLSessionWebSocketTask) {
        let now = ContinuousClock.now
        guard now - lastEvent < .seconds(30) else { return fail(.timeout, socket: socket) }
        // Quiet audio can legitimately produce no ASR events for minutes.
        // Check the transport independently rather than timing out a healthy stream.
        if !pingPending && now - lastEvent >= .seconds(12) {
            pingPending = true
            socket.sendPing { [weak self] error in
                Task { @MainActor in
                    guard let self, self.socket === socket else { return }
                    self.pingPending = false
                    if let error { self.fail(Self.failure(error, socket: socket), socket: socket) }
                    else { self.lastEvent = .now }
                }
            }
        }
        if let sendingSince {
            if now - sendingSince >= .seconds(5) { fail(.timeout, socket: socket) }
            return
        }
        sendingSince = now
        socket.send(.data(audio.packet())) { [weak self] error in
            Task { @MainActor in
                guard let self, self.socket === socket else { return }
                self.sendingSince = nil
                if let error {
                    self.fail(Self.failure(error, socket: socket), socket: socket)
                } else if self.audio.isBehind {
                    // Recover missed ticks after a temporary stall without parallel sends.
                    self.tick(socket)
                }
            }
        }
    }

    private func fail(_ failure: Failure, socket: URLSessionWebSocketTask) {
        guard self.socket === socket else { return }
        let callback = onFailure
        stop()
        callback?(failure.rawValue)
    }

    // Immediate privacy stop. Do not flush audio or wait for finish-task.
    func stop() {
        let active = socket
        socket = nil
        reader?.cancel()
        writer?.cancel()
        reader = nil
        writer = nil
        active?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        session = nil
        onFailure = nil
        sendingSince = nil
        pingPending = false
        audio = AudioBuffer()
    }
}

extension BailianStream {
    struct AudioBuffer {
        // 100 ms of 16 kHz mono PCM16. At most one second queued, plus one frame in flight.
        static let size = 3_200
        private var bytes = Data()
        var isBehind: Bool { bytes.count >= 2 * Self.size }

        mutating func append(_ pcm: Data) -> Bool {
            guard pcm.count <= 10 * Self.size - bytes.count else { return false }
            bytes.append(pcm)
            return true
        }

        mutating func packet() -> Data {
            // Carry a split 16-bit sample into the next packet.
            let count = min(bytes.count - bytes.count % 2, Self.size)
            var frame = Data(bytes.prefix(count))
            bytes = Data(bytes.dropFirst(count))
            frame.append(Data(repeating: 0, count: Self.size - count))
            return frame
        }
    }

    // Beijing's shared DashScope endpoint remains supported alongside workspace hosts.
    // https://help.aliyun.com/zh/model-studio/qwen-audio-asr-streaming-websocket-sdk-ios
    static func request(apiKey: String, workspaceID: String) throws -> URLRequest {
        let host: String
        if workspaceID.isEmpty {
            host = "dashscope.aliyuncs.com"
        } else {
            // https://help.aliyun.com/zh/model-studio/obtain-the-app-id-and-workspace-id
            // Accept only a single ASCII workspace label, never an API host or URL.
            guard workspaceID.utf8.count <= 63,
                  workspaceID.hasPrefix("llm-") || workspaceID.hasPrefix("ws-"),
                  workspaceID.last != "-",
                  workspaceID.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 })
            else { throw Failure.workspace }
            host = "\(workspaceID).cn-beijing.maas.aliyuncs.com"
        }
        guard let url = URL(string: "wss://\(host)/api-ws/v1/inference"), url.host == host else {
            throw Failure.workspace
        }
        guard !apiKey.isEmpty, apiKey.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Failure.key }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func runTask(id: String) throws -> String {
        let message: [String: Any] = [
            "header": ["action": "run-task", "task_id": id, "streaming": "duplex"],
            "payload": [
                "task_group": "audio", "task": "asr", "function": "recognition",
                "model": "qwen-audio-3.1-asr-flash-streaming",
                "parameters": [
                    "sample_rate": 16_000, "format": "pcm", "heartbeat": true,
                    "vocabulary": ["Attention": 3, "PyTorch": 3, "Transformer": 3, "CUDA": 3]
                ],
                "input": [:]
            ]
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
    }

    private struct Response: Decodable {
        struct Header: Decodable {
            let task_id: String
            let event: String
            let error_code: String?
        }
        struct Payload: Decodable {
            struct Output: Decodable { let sentence: Sentence? }
            let output: Output?
        }
        struct Sentence: Decodable {
            let sentence_id: Int
            let text: String
            let sentence_end: Bool
            let heartbeat: Bool?
        }
        let header: Header
        let payload: Payload?
    }

    enum Event: Equatable {
        case started, skip
        case text(Int, String, Bool)
    }

    private static func receive(_ socket: URLSessionWebSocketTask, id: String) async throws -> Event {
        switch try await socket.receive() {
        case .string(let json): return try parse(Data(json.utf8), id: id)
        case .data(let data): return try parse(data, id: id)
        @unknown default: throw Failure.protocolError
        }
    }

    static func parse(_ data: Data, id: String) throws -> Event {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.header.task_id == id else { throw Failure.protocolError }
        switch response.header.event {
        case "task-started": return .started
        case "result-generated":
            // Ignore the duplicate output.output, word-level text and next-sentence stash.
            guard let s = response.payload?.output?.sentence else { throw Failure.protocolError }
            if s.heartbeat == true { return .skip }
            guard s.sentence_id > 0 else { throw Failure.protocolError }
            if s.text.isEmpty && !s.sentence_end { return .skip }
            return .text(s.sentence_id, s.text, s.sentence_end)
        case "task-finished": throw Failure.finished
        case "task-failed":
            switch response.header.error_code {
            case "InvalidApiKey", "UNAUTHORIZED", "FORBIDDEN", "AccessDenied": throw Failure.key
            case "Throttling", "Throttling.RateQuota", "Throttling.Concurrency": throw Failure.busy
            case "UNSUPPORTED_FORMAT": throw Failure.format
            default: throw Failure.service
            }
        default: throw Failure.protocolError
        }
    }

    // Never surface a server message, close reason, URL or NSError description.
    private static func failure(_ error: Error, socket: URLSessionWebSocketTask) -> Failure {
        if let failure = error as? Failure { return failure }
        switch (socket.response as? HTTPURLResponse)?.statusCode {
        case 401, 403: return .key
        case 429: return .busy
        default: return (error as? URLError)?.code == .timedOut ? .timeout : .network
        }
    }

    nonisolated enum Failure: String, LocalizedError {
        case workspace = "百炼业务空间 ID 无效，请填写北京地域的业务空间 ID 或留空。"
        case key = "百炼鉴权失败，请核对北京地域 API Key、业务空间和模型权限。"
        case busy = "百炼语音识别请求过于频繁，请稍后重试。"
        case timeout = "百炼语音识别超时，请检查网络后重试。"
        case backlog = "语音发送积压过多，已停止识别，请检查网络后重试。"
        case format = "百炼不支持当前音频格式，请使用 16 kHz 单声道 PCM16。"
        case network = "百炼语音连接失败，请检查网络和北京地域 API Key 后重试。"
        case protocolError = "百炼返回了无法解析的语音识别响应，请重试。"
        case service = "百炼语音识别失败，请检查模型权限及账户额度后重试。"
        case finished = "百炼已结束本次语音识别，请重新开始。"

        var errorDescription: String? { rawValue }
    }
}
