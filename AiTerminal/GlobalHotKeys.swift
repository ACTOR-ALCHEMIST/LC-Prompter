#if os(macOS)
import Carbon

@MainActor
final class GlobalHotKeys {
    enum Action: UInt32, CaseIterable {
        case solve = 1
        case toggleAnswer = 2

        var keyCode: UInt32 { UInt32(self == .solve ? kVK_ANSI_1 : kVK_ANSI_0) }
        var title: String { self == .solve ? "Fn + 1" : "Fn + 0" }
    }

    private static let signature: OSType = 0x4C435052 // LCPR
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private var held: Set<Action> = []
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
        let modifiers = UInt32(kEventKeyModifierFnMask)
        var unavailable: [String] = []
        for action in Action.allCases {
            let taken = entries.contains {
                $0[kHISymbolicHotKeyEnabled as String] as? Bool == true
                    && $0[kHISymbolicHotKeyCode as String] as? UInt32 == action.keyCode
                    && $0[kHISymbolicHotKeyModifiers as String] as? UInt32 == modifiers
            }
            let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            var ref: EventHotKeyRef?
            if !taken, RegisterEventHotKey(action.keyCode, modifiers, id, GetApplicationEventTarget(),
                                           OptionBits(kEventHotKeyExclusive), &ref) == noErr, let ref {
                hotKeys.append(ref)
            } else {
                unavailable.append(action.title)
            }
        }
        return unavailable.isEmpty ? nil : "\(unavailable.joined(separator: "、")) 不可用，可使用下方按钮。"
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout.size(ofValue: id), nil, &id) == noErr,
              id.signature == Self.signature, let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
        if GetEventKind(event) == kEventHotKeyReleased {
            held.remove(action)
        } else if held.insert(action).inserted {
            perform(action)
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
