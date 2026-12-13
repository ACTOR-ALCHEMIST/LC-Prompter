#if os(macOS)
import Foundation
import Observation

enum QuestionSource: String {
    case screenshot = "截图"
    case speech = "语音"
}

@Observable final class ReadingPosition {
    var offset: CGFloat = 0
    var limit: CGFloat = 0
    var viewport: CGFloat = 0
}

final class Question: Identifiable {
    let id = UUID()
    let slot: ShortcutAction
    let source: QuestionSource
    let created = Date()
    let position = ReadingPosition()
    var title: String
    var text: String
    var answer: Answer?
    var error: String?
    var needsUpdate = false
    var request: Task<Void, Never>?

    init(slot: ShortcutAction, source: QuestionSource, title: String, text: String) {
        self.slot = slot
        self.source = source
        self.title = title
        self.text = text
    }

    func revise(title: String, text: String) {
        self.title = title
        guard self.text != text else { return }
        self.text = text
        needsUpdate = answer != nil || request != nil
    }

    func cancel() {
        request?.cancel()
        request = nil
    }
}

/// A slot is a shortcut, never an object identity or an index into the list.
final class QuestionHistory {
    private(set) var entries: [Question] = []
    private(set) var selected: Question?

    func question(for slot: ShortcutAction) -> Question? { entries.first { $0.slot == slot } }

    @discardableResult
    func add(_ source: QuestionSource, title: String, text: String) -> Question {
        let slot: ShortcutAction
        if entries.count == ShortcutAction.slots.count {
            let oldest = entries.removeFirst()
            slot = oldest.slot
            if oldest !== selected { oldest.cancel() }
        } else {
            slot = ShortcutAction.slots[entries.count]
        }
        let question = Question(slot: slot, source: source, title: title, text: text)
        entries.append(question)
        return question
    }

    func select(_ item: Question?) {
        if let previous = selected, previous !== item, !entries.contains(where: { $0 === previous }) {
            previous.cancel()
        }
        selected = item
    }

    func clear() {
        entries.forEach { $0.cancel() }
        entries.removeAll()
        select(nil)
    }
}
#endif
