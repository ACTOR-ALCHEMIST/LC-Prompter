#if os(macOS)
import Carbon

@MainActor
final class GlobalHotKeys {
    enum Action {
        case solve, toggleAnswer

        var keyCode: UInt32 { UInt32(self == .solve ? kVK_ANSI_1 : kVK_ANSI_0) }
    }

    enum Shortcut: UInt32, CaseIterable {
        case fnSolve = 1, fnToggle, universalSolve, universalToggle

        var action: Action {
            switch self {
            case .fnSolve, .universalSolve: .solve
            case .fnToggle, .universalToggle: .toggleAnswer
            }
        }

        private var usesFn: Bool { self == .fnSolve || self == .fnToggle }
        var modifiers: UInt32 {
            usesFn ? UInt32(kEventKeyModifierFnMask) : UInt32(controlKey | shiftKey | cmdKey)
        }
        var title: String {
            let prefix = usesFn ? "Fn" : "⌃⇧⌘"
            return "\(prefix) + \(action == .solve ? "1" : "0")"
        }
    }

    private static let signature: OSType = 0x4C435052 // LCPR
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private var held: Set<Shortcut> = []
    private let perform: (Action) -> Void

    init(perform: @escaping (Action) -> Void) { self.perform = perform }

    func register() -> String? {
        let eventTypes = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue().handle(event)
            }
        }, eventTypes.count, eventTypes, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else { return "无法启用全局快捷键，可使用下方按钮。" }

        var systemKeys: Unmanaged<CFArray>?
        CopySymbolicHotKeys(&systemKeys)
        let entries = systemKeys?.takeRetainedValue() as? [[String: Any]] ?? []
        var unavailable: [String] = []
        for shortcut in Shortcut.allCases {
            let taken = entries.contains {
                $0[kHISymbolicHotKeyEnabled as String] as? Bool == true
                    && $0[kHISymbolicHotKeyCode as String] as? UInt32 == shortcut.action.keyCode
                    && $0[kHISymbolicHotKeyModifiers as String] as? UInt32 == shortcut.modifiers
            }
            let id = EventHotKeyID(signature: Self.signature, id: shortcut.rawValue)
            var ref: EventHotKeyRef?
            if !taken, RegisterEventHotKey(shortcut.action.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(),
                                           OptionBits(kEventHotKeyExclusive), &ref) == noErr, let ref {
                hotKeys.append(ref)
            } else {
                unavailable.append(shortcut.title)
            }
        }
        return unavailable.isEmpty ? nil : "\(unavailable.joined(separator: "、")) 不可用，可使用下方按钮。"
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout.size(ofValue: id), nil, &id) == noErr,
              id.signature == Self.signature, let shortcut = Shortcut(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
        if GetEventKind(event) == kEventHotKeyReleased {
            held.remove(shortcut)
        } else if held.insert(shortcut).inserted {
            perform(shortcut.action)
        }
        return noErr
    }

    func unregister() {
        for ref in hotKeys { UnregisterEventHotKey(ref) }
        hotKeys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        held.removeAll()
    }
}
#endif
