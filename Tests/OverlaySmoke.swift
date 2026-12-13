import AppKit
import Carbon

nonisolated private final class MockVision: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        precondition(url.absoluteString == "https://example.invalid/v1/chat/completions")
        let answer: [String: Any] = ["idea": "离线测试", "principle": "原理", "steps": ["步骤"],
                                     "code": String(repeating: "print(1)\n", count: 100)]
        let content = String(decoding: try! JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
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

    static func scrollKeysAreFree() -> Bool {
        for action in [ShortcutAction.scrollUp, .scrollDown] {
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
        precondition(ShortcutAction.allCases.map { settings.keyBindings[$0]?.title } == ["⌥ 1", "⌥ 2", "⌥ 3", "⌥ 0"])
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

    static func main() async throws {
        try checkPreferences()
        try checkDeepSeek()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        var captures = 0
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockVision.self]
        let vision = VisionClient(session: URLSession(configuration: config))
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
        guard let panel = app.windows.compactMap({ $0 as? AnswerPanel }).first, let screen = panel.screen else {
            preconditionFailure("Missing panel")
        }
        precondition(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.canBecomeMain && !panel.isKeyWindow)
        precondition(panel.frame.width <= 480 && panel.frame.height <= screen.visibleFrame.height * 0.30)
        precondition(panel.canScroll && !scrollKeysAreFree())
        tap(.scrollUp)
        precondition(panel.scrollOffset == 0)
        tap(.scrollDown)
        let step = panel.scrollOffset
        precondition(step > 0 && step <= 72)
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
        panel.present(.answer(.text("短答案")), on: screen)
        precondition(!panel.canScroll && panel.frame.height < screen.visibleFrame.height * 0.30)
        tap(.toggleAnswer)
        tap(.toggleAnswer)
        precondition(panel.isVisible && !panel.canScroll && scrollKeysAreFree())
        tap(.toggleAnswer)
        print("PASS: settings, provider requests, scrolling, toggle, reading position, background results")
    }
}
