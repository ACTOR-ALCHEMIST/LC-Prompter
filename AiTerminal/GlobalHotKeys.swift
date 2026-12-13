#if os(macOS)
import Carbon

@MainActor
final class GlobalHotKeys {
    private struct Binding {
        let ref: EventHotKeyRef
        let action: ShortcutAction
        let chord: KeyChord
    }

    private static let signature: OSType = 0x4C435052 // LCPR
    private var handler: EventHandlerRef?
    private var active: [UInt32: Binding] = [:]
    private var unavailableIDs: Set<UInt32> = []
    private var held: Set<UInt32> = []
    private var repeatingID: UInt32?
    private var repeatTask: Task<Void, Never>?
    var intercept: ((KeyChord) -> Bool)?
    private let perform: (ShortcutAction, _ repeating: Bool) -> Void

    init(perform: @escaping (ShortcutAction, _ repeating: Bool) -> Void) { self.perform = perform }

    private func installHandler() throws {
        guard handler == nil else { return }
        let eventTypes = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue().handle(event)
            }
        }, eventTypes.count, eventTypes, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw PromptError("无法启用全局快捷键，请使用菜单栏操作。") }
    }

    /// Keep the previous shortcuts live until both registration and persistence succeed.
    func apply(_ preferences: ShortcutPreferences, enabled: Set<ShortcutAction>, allowPartial: Bool = false,
               persist: () throws -> Void = {}) throws -> String? {
        try installHandler()
        var systemKeys: Unmanaged<CFArray>?
        CopySymbolicHotKeys(&systemKeys)
        let system = systemKeys?.takeRetainedValue() as? [[String: Any]] ?? []
        var next: [UInt32: Binding] = [:]
        var requested: Set<UInt32> = []
        var unavailable: [String] = []
        var stillUnavailable: Set<UInt32> = []
        do {
            for action in ShortcutAction.allCases {
                guard let chord = preferences[action] else { continue }
                guard chord.isUsable else { throw PromptError("请重新选择有效的快捷键。") }
                let id = chord.id
                let title = chord.title
                guard requested.insert(id).inserted else { throw PromptError("\(title) 重复，请选择不同的快捷键。") }
                // Probe inactive bindings only when the user explicitly edits them.
                if !enabled.contains(action) && allowPartial { continue }
                if let existing = active[id] {
                    next[id] = Binding(ref: existing.ref, action: action, chord: chord)
                    continue
                }
                let taken = system.contains {
                    $0[kHISymbolicHotKeyEnabled as String] as? Bool == true
                        && $0[kHISymbolicHotKeyCode as String] as? UInt32 == chord.code
                        && $0[kHISymbolicHotKeyModifiers as String] as? UInt32 == chord.modifiers
                }
                var ref: EventHotKeyRef?
                let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
                if !taken, RegisterEventHotKey(chord.code, chord.modifiers, hotKeyID, GetApplicationEventTarget(),
                                               OptionBits(kEventHotKeyExclusive), &ref) == noErr, let ref {
                    next[id] = Binding(ref: ref, action: action, chord: chord)
                } else {
                    if !allowPartial && !unavailableIDs.contains(id) {
                        throw PromptError("\(title) 已被占用或不可用，请选择其他组合。")
                    }
                    unavailable.append(title)
                    stillUnavailable.insert(id)
                }
            }
            try persist()
        } catch {
            for (id, binding) in next where active[id] == nil { UnregisterEventHotKey(binding.ref) }
            throw error
        }
        for (id, binding) in next where !enabled.contains(binding.action) {
            if active[id] == nil { UnregisterEventHotKey(binding.ref) }
            next[id] = nil
        }
        if let id = repeatingID, next[id]?.action != active[id]?.action { stopRepeating() }
        for (id, binding) in active where next[id] == nil { UnregisterEventHotKey(binding.ref) }
        active = next
        unavailableIDs = stillUnavailable
        held.formIntersection(next.keys)
        return unavailable.isEmpty ? nil : "快捷键不可用：\(unavailable.joined(separator: "、"))。"
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout.size(ofValue: id), nil, &id) == noErr,
              id.signature == Self.signature, let binding = active[id.id] else { return OSStatus(eventNotHandledErr) }
        if GetEventKind(event) == kEventHotKeyReleased {
            held.remove(id.id)
            if repeatingID == id.id { stopRepeating() }
        } else if held.insert(id.id).inserted, intercept?(binding.chord) != true {
            if binding.action.isScroll { startRepeating(binding) }
            perform(binding.action, false)
        }
        return noErr
    }

    private func startRepeating(_ binding: Binding) {
        stopRepeating()
        repeatingID = binding.chord.id
        repeatTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(320))
                while !Task.isCancelled {
                    self?.perform(binding.action, true)
                    try await Task.sleep(for: .milliseconds(16))
                }
            } catch { /* Released, hidden, or rebound. */ }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
        repeatingID = nil
    }

    func unregister() {
        stopRepeating()
        for binding in active.values { UnregisterEventHotKey(binding.ref) }
        active.removeAll()
        unavailableIDs.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        held.removeAll()
    }
}
#endif
