import AppKit
import Carbon

nonisolated private final class MockVision: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        precondition(url.absoluteString == "https://example.invalid/v1/chat/completions")
        var answer: [String: Any] = ["idea": "离线测试", "principle": "原理", "steps": ["步骤"],
                                     "code": String(repeating: "print(1)\n", count: 100)]
        let dataIn = request.httpBody ?? {
            guard let stream = request.httpBodyStream else { return Data() }
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let size = stream.read(&buffer, maxLength: buffer.count)
                guard size > 0 else { break }
                data.append(contentsOf: buffer.prefix(size))
            }
            return data
        }()
        let payload = try! JSONSerialization.jsonObject(with: dataIn) as! [String: Any]
        let messages = payload["messages"] as! [[String: Any]]
        if let content = messages.last?["content"] as? String, content.contains("\"recent\"") {
            let input = try! JSONSerialization.jsonObject(with: Data(content.utf8)) as! [String: Any]
            let text = (input["recent"] as! [String]).last!
            let slot = text == "不能排序" ? 3 : 0
            answer = ["items": [["slot": slot, "title": text, "question": text]]]
        }
        let content = String(decoding: try! JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
private final class FixtureSpeech: SpeechSession {
    var onStatus: ((String?) -> Void)?
    let interpreter: VoiceInterpreter
    var ready = false
    init(_ history: QuestionHistory, _ client: VisionClient, _ settings: ProviderPreferences) throws {
        interpreter = try VoiceInterpreter(history: history, client: client, settings: settings)
    }
    func start(settings: ProviderPreferences) { ready = true; onStatus?(nil) }
    func stop() { ready = false; interpreter.stop() }
}

// Standalone macOS integration test. Only dispatch events to our own Carbon target.
@main @MainActor
enum OverlaySmoke {
    static let defaults = ShortcutPreferences()

    static func send(_ action: ShortcutAction, released: Bool = false) {
        var event: EventRef?
        let kind = released ? kEventHotKeyReleased : kEventHotKeyPressed
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind),
                                 GetCurrentEventTime(), 0, &event) == noErr)
        defer { ReleaseEvent(event) }
        var id = EventHotKeyID(signature: 0x4C435052, id: defaults[action]!.id)
        precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                       EventParamType(typeEventHotKeyID), MemoryLayout.size(ofValue: id), &id) == noErr)
        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr,
                     "Shortcut unavailable. Quit other instances of LC Prompter first.")
    }

    static func tap(_ action: ShortcutAction) {
        send(action)
        send(action, released: true)
    }

    static func scrollKeysAreFree() -> Bool { free([.scrollUp, .scrollDown]) }

    static func free(_ actions: [ShortcutAction]) -> Bool {
        for action in actions {
            let chord = defaults[action]!
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(chord.code, chord.modifiers, EventHotKeyID(signature: 1, id: chord.id),
                                             GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
            guard status == noErr, let ref else { return false }
            UnregisterEventHotKey(ref)
        }
        return true
    }

    static func checkPreferences() throws {
        let legacy = """
        {"address":"https://example.org","model":"test","key":"dummy",
         "shortcuts":{"primary":{"solve":{"keyName":"1","modifiers":131072,"code":18}}}}
        """
        var settings = try JSONDecoder().decode(ProviderPreferences.self, from: Data(legacy.utf8))
        precondition(ShortcutAction.allCases.map { settings.keyBindings[$0]?.title } == (Array(1...9) + [0]).map { "⌥ \($0)" })
        settings.keyBindings[.scrollDown] = nil
        settings.keyBindings[.solve] = .digit(7, with: .controlShift)
        let data = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(ProviderPreferences.self, from: data)
        precondition(settings == restored && restored.keyBindings[.scrollDown] == nil)
        let old = try Answer(content: #"{"idea":"a","steps":[],"code":""}"#)
        let new = try Answer(content: #"{"idea":"a","principle":"b","steps":[],"code":""}"#)
        guard case .solution(let a) = old, case .solution(let b) = new else { preconditionFailure() }
        precondition(a.principle == nil && b.principle == "b")
    }

    static func checkDeepSeek() throws {
        let client = VisionClient()
        func payload(_ provider: Provider) throws -> [String: Any] {
            let request = try client.makeRequest(jpeg: Data([1, 2, 3]), provider: provider, key: "dummy")
            return try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        }

        var settings = ProviderPreferences.initial
        settings.address = "https://api.deepseek.com"
        settings.model = Provider.deepSeekFlash
        let flash = try settings.makeProvider()
        precondition(flash.endpoint.absoluteString == "https://api.deepseek.com/chat/completions")
        let fast = try payload(flash)
        precondition((fast["thinking"] as? [String: String])?["type"] == "disabled")
        precondition(fast["reasoning_effort"] == nil)
        precondition((fast["response_format"] as? [String: String])?["type"] == "json_object")
        let messages = fast["messages"] as! [[String: Any]]
        let parts = messages[1]["content"] as! [[String: Any]]
        let image = parts[1]["image_url"] as! [String: String]
        precondition(image == ["url": "data:image/jpeg;base64,AQID", "detail": "high"])

        settings.address = "https://api.deepseek.com/v1/"
        settings.thinkingEnabled = true
        let saved = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(ProviderPreferences.self, from: saved)
        let thinking = try payload(restored.makeProvider())
        precondition((thinking["thinking"] as? [String: String])?["type"] == "enabled")
        precondition(thinking["reasoning_effort"] as? String == "low")
        settings.key = "dummy"
        settings.address = "https://api.deepseek.com.example.org"
        let other = try payload(settings.makeProvider())
        precondition(settings.key.isEmpty && other["thinking"] == nil && other["response_format"] == nil)
        let openAI = try payload(Provider(address: "https://api.openai.com", model: Provider.recommendedModel))
        precondition(openAI["thinking"] == nil && openAI["reasoning_effort"] as? String == "low")
    }

    static func checkVoice(app: NSApplication, client: VisionClient) async throws {
        var speech: FixtureSpeech!
        let controller = IslandController(client: client, makeSession: { h, c, settings in
            speech = try FixtureSpeech(h, c, settings)
            return speech
        }, loadSettings: {
            var settings = ProviderPreferences.initial
            settings.address = "https://example.invalid"
            settings.key = "dummy"
            settings.bailianKey = "fixture"
            return settings
        }, capture: { _ in preconditionFailure("Audio must not capture the screen") })
        let note = Notification(name: NSApplication.didFinishLaunchingNotification)
        controller.applicationDidFinishLaunching(note)
        defer { controller.applicationWillTerminate(note) }
        let history = controller.history
        precondition(free([.askVoice] + ShortcutAction.slots))
        controller.perform(NSSelectorFromString("toggleSpeech"))
        precondition(!free([.askVoice]))
        let live = speech.interpreter
        live.receive(id: 1, text: "两数之和", final: true)
        try await Task.sleep(for: .milliseconds(190))
        guard let panel = app.windows.compactMap({ $0 as? AnswerPanel }).first(where: { $0.isVisible }),
              let first = history.entries.first else { preconditionFailure("Missing voice sidebar") }
        precondition(panel.frame.width <= 231 && history.selected == nil && first.answer == nil)
        precondition(!free([.history3]) && free([.history4, .history5, .history6, .history7]))
        tap(.askVoice)
        try await Task.sleep(for: .milliseconds(180))
        precondition(history.selected === first && first.answer != nil && history.entries.count == 1)
        tap(.scrollDown)
        let offset = panel.scrollOffset
        tap(.toggleAnswer)
        precondition(!panel.isVisible && free(ShortcutAction.slots))
        live.receive(id: 2, text: "不能排序", final: true)
        try await Task.sleep(for: .milliseconds(160))
        precondition(first.needsUpdate && !panel.isVisible && history.entries.count == 1)
        tap(.toggleAnswer)
        precondition(panel.scrollOffset == offset)
        tap(.history3)
        try await Task.sleep(for: .milliseconds(150))
        precondition(!first.needsUpdate && first.answer != nil)
        tap(.scrollDown)
        tap(.toggleAnswer)
        live.receive(id: 3, text: "能优化吗", final: false)
        tap(.askVoice)
        try await Task.sleep(for: .milliseconds(180))
        precondition(history.entries.count == 2 && history.selected?.text == "能优化吗" && panel.isVisible)
        precondition(first.position.offset == offset)
        for id in 4...7 {
            live.receive(id: id, text: "新题\(id)", final: true)
            try await Task.sleep(for: .milliseconds(120))
        }
        precondition(history.entries.map(\.slot.rawValue) == [4, 5, 6, 7, 3])
        precondition(history.selected?.text == "能优化吗")
        controller.perform(NSSelectorFromString("toggleSpeech"))
        precondition(free([.askVoice]) && !free([.history3]) && live.window.segments.isEmpty)
        tap(.history3)
        try await Task.sleep(for: .milliseconds(160))
        precondition(history.selected?.text == "新题7" && history.selected?.answer != nil)
        tap(.toggleAnswer)
    }

    static func main() async throws {
        try checkPreferences()
        try checkDeepSeek()
        try BailianStreamTests.run()
        try SystemAudioTests.run()
        try HistoryTests.run()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        var captures = 0
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockVision.self]
        let vision = VisionClient(session: URLSession(configuration: config))
        try await checkVoice(app: app, client: vision)
        let controller = IslandController(client: vision, loadSettings: {
            var settings = ProviderPreferences.initial
            settings.address = "https://example.invalid"
            settings.key = "dummy"
            return settings
        }, capture: { _ in
            captures += 1
            // Give the user time to hide the panel before the response arrives.
            try? await Task.sleep(for: .milliseconds(200))
            return Data([0, 1, 2])
        })
        let note = Notification(name: NSApplication.didFinishLaunchingNotification)
        controller.applicationDidFinishLaunching(note)
        defer { controller.applicationWillTerminate(note) }
        precondition(scrollKeysAreFree())
        tap(.toggleAnswer)
        precondition(captures == 0 && !app.windows.contains { $0 is AnswerPanel && $0.isVisible })
        let preview = NSSelectorFromString("previewAnswer")
        controller.perform(preview)
        try await Task.sleep(for: .milliseconds(200))
        guard let panel = app.windows.compactMap({ $0 as? AnswerPanel }).first(where: { $0.isVisible }), let screen = panel.screen else {
            preconditionFailure("Missing panel")
        }
        precondition(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.canBecomeMain && !panel.isKeyWindow)
        precondition(panel.frame.width <= 711 && panel.frame.width > 480 && panel.frame.height <= screen.visibleFrame.height * 0.30)
        precondition(panel.canScroll && !scrollKeysAreFree())
        if let path = ProcessInfo.processInfo.environment["LC_PREVIEW_IMAGE"], let view = panel.contentView,
           let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        tap(.scrollUp)
        precondition(panel.scrollOffset == 0)
        tap(.scrollDown)
        let step = panel.scrollOffset
        precondition(step > 0 && step <= 72)
        tap(.history4)
        precondition(panel.scrollOffset == 0)
        tap(.history4)
        precondition(!panel.canScroll && panel.frame.width <= 231)
        tap(.history3)
        precondition(panel.scrollOffset == step && panel.canScroll)
        tap(.history7)
        tap(.history5)
        tap(.history6)
        tap(.history3)
        precondition(panel.scrollOffset == step && captures == 0)
        send(.scrollDown)
        try await Task.sleep(for: .milliseconds(470))
        send(.scrollDown, released: true)
        let stopped = panel.scrollOffset
        try await Task.sleep(for: .milliseconds(100))
        precondition(stopped > 2 * step && panel.scrollOffset == stopped)
        for _ in 0..<50 { tap(.scrollDown) }
        let bottom = panel.scrollOffset
        tap(.scrollDown)
        precondition(panel.scrollOffset == bottom)
        tap(.scrollUp)
        precondition(panel.scrollOffset < bottom)
        send(.scrollDown)
        let bookmark = panel.scrollOffset
        send(.toggleAnswer)
        send(.toggleAnswer)
        send(.toggleAnswer, released: true)
        precondition(!panel.isVisible && scrollKeysAreFree())
        tap(.toggleAnswer)
        try await Task.sleep(for: .milliseconds(400))
        precondition(panel.canScroll && !scrollKeysAreFree() && panel.scrollOffset == bookmark)
        precondition(!panel.isKeyWindow && captures == 0)
        tap(.toggleAnswer)
        precondition(!panel.isVisible && scrollKeysAreFree())
        tap(.solve)
        tap(.solve)
        try await Task.sleep(for: .milliseconds(60))
        precondition(captures == 1 && panel.isVisible && scrollKeysAreFree())
        tap(.toggleAnswer)
        try await Task.sleep(for: .milliseconds(500))
        precondition(!panel.isVisible && scrollKeysAreFree())
        tap(.toggleAnswer)
        precondition(panel.canScroll && panel.scrollOffset == 0 && captures == 1 && !scrollKeysAreFree())
        tap(.scrollDown)
        let offset = panel.scrollOffset
        tap(.toggleAnswer)
        tap(.toggleAnswer)
        precondition(offset > 0 && panel.scrollOffset == offset && captures == 1)
        tap(.solve)
        tap(.toggleAnswer)
        tap(.toggleAnswer)
        for _ in 0..<100 where !panel.canScroll { try await Task.sleep(for: .milliseconds(20)) }
        precondition(captures == 2 && panel.canScroll && !scrollKeysAreFree())
        tap(.scrollDown)
        precondition(panel.scrollOffset > 0)
        tap(.toggleAnswer)
        precondition(scrollKeysAreFree())
        precondition(controller.history.entries.count == 2)
        let first = controller.history.entries[0]
        let second = controller.history.entries[1]
        precondition(first.source == .screenshot && second.source == .screenshot)
        controller.history.add(.speech, title: "新题", text: "问题")
        tap(.toggleAnswer)
        tap(.history3)
        precondition(controller.history.selected === first && panel.scrollOffset == offset)
        tap(.history4)
        precondition(controller.history.selected === second)
        tap(.history5)
        precondition(controller.history.selected?.source == .speech)
        tap(.history3)
        try await Task.sleep(for: .milliseconds(250))
        precondition(controller.history.selected === first && controller.history.entries[2].answer != nil)
        precondition(panel.scrollOffset == offset && captures == 2)
        tap(.history3)
        precondition(controller.history.selected == nil && panel.frame.width <= 231 && scrollKeysAreFree())
        tap(.toggleAnswer)
        print("PASS: settings, provider requests, ASR, PCM, FIFO history, scrolling, toggle, cached answers, background results")
    }
}
