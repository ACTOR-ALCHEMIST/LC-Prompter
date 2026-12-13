import Foundation
@MainActor enum HistoryTests {
    static func run() throws {
        var prefs = ProviderPreferences.initial
        precondition(prefs.historyMinutes == 3)
        prefs.historyMinutes = 8
        precondition(prefs.historyMinutes == 5)
        prefs.historyMinutes = 0
        precondition(prefs.historyMinutes == 1)
        let legacy = """
        {"bindings":{"0":{"code":29,"modifiers":2048,"keyName":"0"},"1":{"code":26,"modifiers":2048,"keyName":"7"},
        "2":{"code":19,"modifiers":2048,"keyName":"2"}}}
        """
        let old = try JSONDecoder().decode(ShortcutPreferences.self, from: Data(legacy.utf8))
        precondition(old[.history7] == nil && old[.solve] == .digit(7, with: .option))
        precondition(old[.scrollUp] == .digit(8, with: .option) && old[.scrollDown] == nil)
        precondition(old[.askVoice] == .digit(2, with: .option))

        let now = ContinuousClock.now
        var window = SpeechWindow(minutes: 1)
        window.receive(id: 1, text: "不", final: false, now: now)
        window.receive(id: 1, text: "不能用内置算子", final: true, now: now)
        precondition(!window.receive(id: 1, text: "重复", final: true, now: now))
        precondition(window.segments.count == 1 && window.segments[0].text == "不能用内置算子")
        for n in 0...60 { window.append(Data(count: 32000), now: now + .seconds(n)) }
        precondition(window.byteCount == 60 * 32000 && window.segments.isEmpty)
        window.expire(now: now + .seconds(125))
        precondition(window.byteCount == 0)
        let history = QuestionHistory()
        let live = try VoiceInterpreter(history: history, client: VisionClient(), settings: prefs)
        defer { live.stop() }
        let first = live.merge([DetectedQuestion(slot: 0, title: "手写", question: "手写 softmax")],
                               previous: [], time: now)!
        first.answer = .text("已有回答")
        first.position.offset = 50
        history.select(first)
        let changed = DetectedQuestion(slot: 3, title: "手写", question: "手写 softmax，不要使用 exp")
        let revision = live.merge([changed], previous: [first], time: now)
        precondition(first === revision && first.needsUpdate && first.position.offset == 50 && first.answer == .text("已有回答"))
        for n in 0...4 { history.add(.screenshot, title: "\(n)", text: "示例") }
        precondition(history.selected === first && history.entries.map(\.slot.rawValue) == [4,5,6,7,3])
        precondition(history.question(for: .history3) !== first)
        precondition(live.merge([changed], previous: [first], time: now) == nil)
        precondition(history.entries.last?.text == "示例")
        live.append(Data(count: 500))
        live.receive(id: 5, text: "一段临时转写", final: false)
        live.stop()
        precondition(live.window.byteCount == 0 && live.window.segments.isEmpty && history.entries.count == 5)
    }
}
