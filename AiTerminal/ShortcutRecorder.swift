#if os(macOS)
import AppKit
import Combine

@MainActor
final class ShortcutRecorder: ObservableObject {
    enum Slot { case primarySolve, primaryToggle, alternateSolve, alternateToggle }

    @Published private(set) var slot: Slot?
    @Published private(set) var hint: String?
    private var monitor: Any?
    private var assign: ((KeyChord) -> Void)?
    private weak var window: NSWindow?

    func begin(_ slot: Slot, in window: NSWindow?, assign: @escaping (KeyChord) -> Void) {
        stop()
        guard let window, window.isKeyWindow else { return }
        self.slot = slot
        self.window = window
        self.assign = assign
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, window.isKeyWindow, event.window == nil || event.window === window else { return event }
            if !event.isARepeat {
                if event.keyCode == 53 && event.modifierFlags.intersection([.command, .control, .option, .shift, .function]).isEmpty {
                    self.stop()
                } else {
                    do { _ = self.accept(try KeyChord(event: event)) }
                    catch { self.hint = error.localizedDescription }
                }
            }
            return nil
        }
    }

    // Carbon owns already-registered combinations; the local AppKit monitor never sees them.
    func accept(_ chord: KeyChord) -> Bool {
        guard let assign, window?.isKeyWindow == true else { return false }
        stop()
        assign(chord)
        return true
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        slot = nil
        hint = nil
        assign = nil
        window = nil
    }
}
#endif
