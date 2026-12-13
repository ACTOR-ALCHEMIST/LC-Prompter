#if os(macOS)
import AppKit
import Carbon

enum ShortcutModifier: CaseIterable {
    case option, fn, controlShiftCommand, controlOptionShift, controlShift

    var title: String {
        switch self {
        case .option: "Option"
        case .fn: "Fn"
        case .controlShiftCommand: "Control + Shift + Command"
        case .controlOptionShift: "Control + Option + Shift"
        case .controlShift: "Control + Shift"
        }
    }

    var mask: UInt32 {
        switch self {
        case .option: UInt32(optionKey)
        case .fn: UInt32(kEventKeyModifierFnMask)
        case .controlShiftCommand: UInt32(controlKey | shiftKey | cmdKey)
        case .controlOptionShift: UInt32(controlKey | optionKey | shiftKey)
        case .controlShift: UInt32(controlKey | shiftKey)
        }
    }
}

struct KeyChord: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let keyName: String

    // Carbon's modifier bits begin above the byte containing the virtual key code.
    var id: UInt32 { modifiers | code }
    var title: String {
        let prefix = Self.flags.filter { modifiers & $0.mask != 0 }.map(\.symbol).joined()
        return prefix.isEmpty ? keyName : "\(prefix) \(keyName)"
    }

    private static let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
                                 kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    private static let flags: [(flag: NSEvent.ModifierFlags, mask: UInt32, symbol: String)] = [
        (.function, UInt32(kEventKeyModifierFnMask), "Fn"),
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]
    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                                       kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16,
                                       kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    private static let specialKeys = [
        kVK_Space: "Space", kVK_Tab: "Tab", kVK_Return: "Return", kVK_Escape: "Esc",
        kVK_Delete: "Delete", kVK_ForwardDelete: "⌦", kVK_Home: "Home", kVK_End: "End",
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_ANSI_KeypadEnter: "Enter",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→"
    ]

    static func digit(_ digit: Int, with modifier: ShortcutModifier) -> Self {
        Self(code: UInt32(digits[digit]), modifiers: modifier.mask, keyName: String(digit))
    }

    var isUsable: Bool {
        let knownMask = Self.flags.reduce(UInt32(0)) { $0 | $1.mask }
        return code < 128 && modifiers & ~knownMask == 0 && !keyName.isEmpty
            && (modifiers & ~UInt32(shiftKey) != 0 || Self.functionKeys.contains(Int(code)))
    }

    init(event: NSEvent) throws {
        let key = Int(event.keyCode)
        let functionIndex = Self.functionKeys.firstIndex(of: key)
        var flags = event.modifierFlags
        // macOS sets .function for function and navigation keys even without a held Fn.
        if functionIndex != nil || (event.specialKey != nil && Self.specialKeys[key] != nil) {
            flags.remove(.function)
        }
        let name: String
        if let index = functionIndex { name = "F\(index + 1)" }
        else if let special = Self.specialKeys[key] { name = special }
        else if let characters = event.characters(byApplyingModifiers: []), !characters.isEmpty,
                characters.rangeOfCharacter(from: .controlCharacters) == nil {
            name = (flags.contains(.numericPad) ? "Num " : "") + characters.uppercased()
        } else { throw PromptError("无法识别这个按键，请换一个组合。") }
        self.init(code: UInt32(key), modifiers: Self.flags.reduce(UInt32(0)) {
            flags.contains($1.flag) ? $0 | $1.mask : $0
        }, keyName: name)
        guard isUsable else {
            throw PromptError("请加上 Control、Option、Command 或 Fn，也可以直接按 F1–F20。")
        }
    }

    private init(code: UInt32, modifiers: UInt32, keyName: String) {
        self.code = code
        self.modifiers = modifiers
        self.keyName = keyName
    }
}

enum ShortcutAction: Int, CaseIterable {
    case solve = 1, askVoice, history3, history4, history5, history6, history7, scrollUp, scrollDown
    case toggleAnswer = 0

    static let slots: [Self] = [.history3, .history4, .history5, .history6, .history7]

    var isScroll: Bool { self == .scrollUp || self == .scrollDown }

    var title: String {
        switch self {
        case .solve: "截图提问"
        case .askVoice: "语音提问"
        case .scrollUp: "向上滚动"
        case .scrollDown: "向下滚动"
        case .toggleAnswer: "显示 / 隐藏"
        default: "历史键 \(rawValue)"
        }
    }
}

struct ShortcutPreferences: Codable, Equatable {
    private var version = 2
    private var bindings = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map {
        ($0.rawValue, KeyChord.digit($0.rawValue, with: .option))
    })

    init() {}

    // v1.2 stored the scrolling actions as 2 and 3. Preserve custom and disabled
    // bindings before assigning any new defaults, including after a downgrade.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decode([Int: KeyChord].self, forKey: .bindings)
        if try container.decodeIfPresent(Int.self, forKey: .version) != nil {
            bindings = stored
            return
        }
        bindings.removeAll()
        for (old, action) in [(1, ShortcutAction.solve), (0, .toggleAnswer), (2, .scrollUp), (3, .scrollDown)] {
            if let chord = stored[old], chord != .digit(old, with: .option) { self[action] = chord }
        }
        for action in ShortcutAction.allCases {
            let old = action == .scrollUp ? 2 : action == .scrollDown ? 3 : action.rawValue
            if (action.isScroll || action == .solve || action == .toggleAnswer) && stored[old] == nil { continue }
            let chord = KeyChord.digit(action.rawValue, with: .option)
            if self[action] == nil && !bindings.values.contains(where: { $0.id == chord.id }) { self[action] = chord }
        }
    }

    subscript(action: ShortcutAction) -> KeyChord? {
        get { bindings[action.rawValue] }
        set { bindings[action.rawValue] = newValue }
    }
}
#endif
