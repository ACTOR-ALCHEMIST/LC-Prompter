#if os(macOS)
import AppKit
import ColorSync
import QuartzCore
import ScreenCaptureKit
import SwiftUI

@MainActor
final class IslandController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let recorder = ShortcutRecorder()
    private var preferencesWindow: NSWindow?
    private let overlay = AnswerPanel()
    private let client: VisionClient
    private let loadSettings: @MainActor () throws -> ProviderPreferences
    private let capture: (CGDirectDisplayID) async throws -> Data
    private var statusItem: NSStatusItem?
    private var request: Task<Void, Never>?
    private var shortcuts: GlobalHotKeys?
    private var shortcutIssue: String?
    private var settings = ProviderPreferences.initial
    private var settingsError: String?

    init(client: VisionClient = VisionClient(),
         loadSettings: @escaping @MainActor () throws -> ProviderPreferences = { try ProviderPreferences.load() },
         capture: @escaping (CGDirectDisplayID) async throws -> Data = { try await Screenshot.jpeg(displayID: $0) }) {
        self.loadSettings = loadSettings
        self.client = client
        self.capture = capture
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "LC Prompter")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "LC Prompter"
        let menu = NSMenu()
        menu.addItem(withTitle: "截屏解题", action: #selector(solve), keyEquivalent: "").target = self
        menu.addItem(withTitle: "向上滚动", action: #selector(scrollUp), keyEquivalent: "").target = self
        menu.addItem(withTitle: "向下滚动", action: #selector(scrollDown), keyEquivalent: "").target = self
        menu.addItem(withTitle: ShortcutAction.toggleAnswer.title, action: #selector(toggleAnswer), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "预览长答案（离线）", action: #selector(previewAnswer), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Preferences…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 LC Prompter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        item.menu = menu
        statusItem = item
        installEditingMenu()

        let shortcuts = GlobalHotKeys { [weak self] action, repeating in
            switch action {
            case .solve: self?.solve()
            case .toggleAnswer: self?.toggleAnswer()
            case .scrollUp, .scrollDown:
                self?.overlay.scroll(up: action == .scrollUp, repeating: repeating)
            }
        }
        shortcuts.intercept = { [weak recorder] chord in recorder?.accept(chord) ?? false }
        self.shortcuts = shortcuts
        do { settings = try loadSettings() }
        catch { settingsError = "无法读取本地设置，请重新填写并保存。" }
        refreshShortcuts()
        if CommandLine.arguments.contains("--preview") { previewAnswer() }
    }

    private func refreshShortcuts() {
        do {
            shortcutIssue = try shortcuts?.apply(settings.keyBindings, scrollEnabled: overlay.canScroll, allowPartial: true)
        } catch { shortcutIssue = error.localizedDescription }
        statusItem?.button?.toolTip = shortcutIssue ?? "LC Prompter"
    }

    private func installEditingMenu() {
        // A programmatic menu-bar app needs an Edit menu for shortcuts in text fields.
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu(title: "LC Prompter")
        main.addItem(appItem)
        let edit = NSMenu(title: "编辑")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = main
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(solve), #selector(previewAnswer): request == nil
        case #selector(scrollUp), #selector(scrollDown): overlay.canScroll
        case #selector(toggleAnswer): overlay.hasContent
        default: true
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = preferencesWindow, window.isVisible { window.makeKeyAndOrderFront(nil) }
        else { statusItem?.button?.performClick(nil) }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        recorder.stop()
        request?.cancel()
        shortcuts?.unregister()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func showSettings() {
        NSApp.activate()
        if let window = preferencesWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = preferencesWindow ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                                                  backing: .buffered, defer: false)
        window.delegate = self
        window.title = "LC Prompter — Preferences"
        window.isReleasedWhenClosed = false
        let initialIssue = [settingsError, shortcutIssue].compactMap { $0 }.joined(separator: "\n")
        let view = ProviderSettingsView(draft: settings, recorder: recorder, message: initialIssue.isEmpty ? nil : initialIssue,
                                       saveShortcuts: { [weak self] value in try self?.saveShortcuts(value) },
                                       save: { [weak self] draft in try self?.saveSettings(draft) },
                                       cancel: { [weak window] in window?.close() })
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize, .minSize]
        window.contentViewController = hosting
        window.setContentSize(hosting.view.fittingSize)
        if preferencesWindow == nil { window.center() }
        preferencesWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { recorder.stop() }
    func windowWillClose(_ notification: Notification) { recorder.stop() }

    private func saveShortcuts(_ value: ShortcutPreferences) throws -> String? {
        guard let shortcuts else { throw PromptError("无法启用全局快捷键。") }
        if let settingsError { throw PromptError(settingsError) }
        var next = settings
        next.keyBindings = value
        shortcutIssue = try shortcuts.apply(value, scrollEnabled: overlay.canScroll) { settings = try next.save() }
        statusItem?.button?.toolTip = shortcutIssue ?? "LC Prompter"
        return shortcutIssue
    }

    private func saveSettings(_ draft: ProviderPreferences) throws {
        var next = draft
        next.keyBindings = settings.keyBindings
        settings = try next.save()
        settingsError = nil
        preferencesWindow?.close()
    }

    @objc private func solve() {
        guard request == nil else { return }
        let configuration = settings
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main,
              let displayID = screen.cgDirectDisplayID else { return }
        let missingKey = configuration.key.isEmpty
        overlay.present(missingKey ? .error("请点菜单栏图标 → Preferences…，填写 API Key 并保存。") : .loading, on: screen)
        refreshShortcuts()
        guard !missingKey else { return }
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do {
                try Task.checkCancellation()
                let provider = try configuration.makeProvider()
                let jpeg = try await capture(displayID)
                try Task.checkCancellation()
                let answer = try await client.solve(jpeg: jpeg, provider: provider, key: configuration.key)
                try Task.checkCancellation()
                overlay.update(.answer(answer), on: screen)
                refreshShortcuts()
            } catch {
                guard !Task.isCancelled else { return }
                let denied = (error as? SCStreamError)?.code == .userDeclined
                overlay.update(denied ? .capturePermission : .error(error.localizedDescription), on: screen)
            }
        }
    }

    @objc private func scrollUp() { overlay.scroll(up: true) }
    @objc private func scrollDown() { overlay.scroll(up: false) }

    @objc private func toggleAnswer() {
        guard overlay.hasContent else { return }
        overlay.toggleVisibility()
        refreshShortcuts()
    }

    @objc private func previewAnswer() {
        guard request == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main else { return }
        overlay.present(.answer(.solution(.attentionExample)), on: screen)
        refreshShortcuts()
    }
}

enum PanelContent {
    case loading
    case capturePermission
    case answer(Answer)
    case error(String)
}

final class AnswerPanel: NSPanel {
    // A notice can fade automatically while the user still wants the answer.
    private enum Presentation { case empty, automatic, hiddenByUser }
    private var presentation = Presentation.empty
    private var showsNotice = false
    private let position = ReadingPosition()
    private var dismissal: Task<Void, Never>?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "LC Prompter"
        ignoresMouseEvents = true
        isMovable = false
        animationBehavior = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    var hasContent: Bool { presentation != .empty }
    var canScroll: Bool { isVisible && !showsNotice && position.limit > 0 }
    var scrollOffset: CGFloat { position.offset }

    func scroll(up: Bool, repeating: Bool = false) {
        guard canScroll else { return }
        let distance = repeating ? 5 : min(72, position.viewport * 0.8)
        let next = min(position.limit, max(0, position.offset + (up ? -distance : distance)))
        guard next != position.offset else { return }
        withAnimation(repeating ? nil : .easeOut(duration: 0.13)) { position.offset = next }
    }

    func toggleVisibility() {
        guard hasContent else { return }
        if isVisible {
            presentation = .hiddenByUser
            orderOut(nil)
        } else {
            presentation = .automatic
            orderFrontRegardless()
        }
        scheduleNoticeFade()
    }

    func present(_ message: PanelContent, on screen: NSScreen) {
        presentation = .automatic
        update(message, on: screen)
    }

    func update(_ message: PanelContent, on screen: NSScreen) {
        let visible = screen.visibleFrame
        let width = min(480, visible.width - 24)
        let body = AnswerView(message: message)
            .padding(.horizontal, 16)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        let naturalHeight = ceil(NSHostingView(rootView: body).fittingSize.height)
        let height = min(naturalHeight + 24, floor(visible.height * 0.30))
        position.viewport = height - 24
        position.limit = max(0, naturalHeight - position.viewport)
        position.offset = 0
        let card = AnswerViewport(content: body, position: position)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.06).opacity(0.85)))
            .environment(\.colorScheme, .dark)
            .textSelection(.disabled)
            .allowsHitTesting(false)
        contentView = NSHostingView(rootView: card)
        let top = visible.maxY - min(72, visible.height * 0.08)
        setFrame(NSRect(x: visible.midX - width / 2, y: top - height, width: width, height: height), display: true)
        if case .answer = message { showsNotice = false } else { showsNotice = true }
        if presentation == .automatic { orderFrontRegardless() }
        scheduleNoticeFade()
    }

    private func scheduleNoticeFade() {
        dismissal?.cancel()
        dismissal = nil
        contentView?.layer?.removeAnimation(forKey: "noticeFade")
        guard showsNotice, isVisible, let view = contentView else { return }
        view.wantsLayer = true
        dismissal = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.25
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                view.layer?.add(fade, forKey: "noticeFade")
                try await Task.sleep(for: .seconds(fade.duration))
                // A completed answer can still appear after the loading notice fades.
                self?.orderOut(nil)
            } catch {
                // Visibility or content changed during the delay or fade.
            }
        }
    }
}

@Observable
private final class ReadingPosition {
    var offset: CGFloat = 0
    var limit: CGFloat = 0
    var viewport: CGFloat = 0
}

// Only the rendered content moves. No native scroll view or synthetic input.
private struct AnswerViewport<Content: View>: View {
    let content: Content
    let position: ReadingPosition

    var body: some View {
        content
            .offset(y: -position.offset)
            .frame(height: position.viewport, alignment: .top)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if position.limit > 0 {
                    let height = position.viewport
                    let thumb = max(12, height * height / (height + position.limit))
                    Capsule()
                        .fill(.white.opacity(0.48))
                        .frame(width: 3, height: thumb)
                        .offset(x: -6, y: (height - thumb) * position.offset / position.limit)
                }
            }
    }
}

private struct AnswerView: View {
    let message: PanelContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch message {
            case .loading:
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("正在解题…") }
            case .capturePermission:
                Text("请在系统设置 → 隐私与安全性 → 屏幕与系统录音中允许 LC Prompter，重新打开应用后再截屏解题。")
            case .error(let message):
                Text(verbatim: message)
            case .answer(.text(let text)):
                Text(verbatim: text)
            case .answer(.solution(let solution)):
                section("思路", solution.idea)
                if let principle = solution.principle, !principle.isEmpty {
                    section("原理", principle)
                }
                if !solution.steps.isEmpty {
                    section("步骤", solution.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                }
                if !solution.code.isEmpty {
                    section("核心代码", solution.code, monospaced: true)
                }
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: 14))
    }

    private func section(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
            Text(verbatim: value).font(.system(size: 14, design: monospaced ? .monospaced : .default))
        }
    }
}
#endif
