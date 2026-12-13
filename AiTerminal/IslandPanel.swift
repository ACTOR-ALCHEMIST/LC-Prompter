#if os(macOS)
import AppKit
import ColorSync
import ScreenCaptureKit
import SwiftUI

@MainActor
final class IslandController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let recorder = ShortcutRecorder()
    private var preferencesWindow: NSWindow?
    private let overlay = AnswerPanel()
    private let client: VisionClient
    private let loadSettings: @MainActor () throws -> ProviderPreferences
    private let capture: (CGDirectDisplayID) async throws -> Data
    private var statusItem: NSStatusItem?
    private let speechSwitch = NSSwitch()
    private let speechStatus = NSMenuItem()
    private let historyMenu = NSMenu()
    private var shortcuts: GlobalHotKeys?
    private var shortcutIssue: String?
    private var settings = ProviderPreferences.initial
    private var settingsError: String?
    private var speechIssue: String?
    private var practice: SpeechSession?
    private let makeSession: (QuestionHistory, VisionClient, ProviderPreferences) throws -> SpeechSession
    private var preview: QuestionHistory?
    let history = QuestionHistory()
    private var displayed: QuestionHistory { preview ?? history }
    private var selection = UUID()
    private var notice: String?
    private var noticeTimer: Task<Void, Never>?

    init(client: VisionClient = VisionClient(),
         makeSession: @escaping @MainActor (QuestionHistory, VisionClient, ProviderPreferences) throws -> SpeechSession = {
             try SpeechPractice(history: $0, client: $1, settings: $2)
         },
         loadSettings: @escaping @MainActor () throws -> ProviderPreferences = { try ProviderPreferences.load() },
         capture: @escaping (CGDirectDisplayID) async throws -> Data = { try await Screenshot.jpeg(displayID: $0) }) {
        self.loadSettings = loadSettings
        self.client = client
        self.makeSession = makeSession
        self.capture = capture
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        let menu = NSMenu()
        menu.delegate = self
        func add(_ title: String, _ selector: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: selector, keyEquivalent: key).target = self
        }
        let toggle = NSMenuItem()
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 249, height: 34))
        let label = NSTextField(labelWithString: "云端语音识别")
        label.frame = NSRect(x: 15, y: 8, width: 166, height: 19)
        label.font = .menuFont(ofSize: 0)
        row.addSubview(label)
        speechSwitch.controlSize = .small
        speechSwitch.sizeToFit()
        speechSwitch.setFrameOrigin(NSPoint(x: 198, y: (34 - speechSwitch.frame.height)/2))
        speechSwitch.target = self
        speechSwitch.action = #selector(toggleSpeech)
        speechSwitch.setAccessibilityLabel("云端语音识别")
        row.addSubview(speechSwitch)
        toggle.view = row
        menu.addItem(toggle)
        speechStatus.isEnabled = false
        menu.addItem(speechStatus)
        menu.addItem(.separator())
        add("截图提问", #selector(solve))
        add("语音提问", #selector(askVoice))
        let previous = NSMenuItem(title: "问题历史", action: nil, keyEquivalent: "")
        previous.submenu = historyMenu
        menu.addItem(previous)
        add("向上滚动", #selector(scrollUp))
        add("向下滚动", #selector(scrollDown))
        add("显示 / 隐藏", #selector(toggleAnswer))
        menu.addItem(.separator())
        add("预览问题历史（离线）", #selector(previewAnswer))
        add("Preferences…", #selector(showSettings), ",")
        menu.addItem(.separator())
        add("退出 LC Prompter", #selector(NSApplication.terminate(_:)), "q")
        menu.items.last?.target = NSApp
        item.menu = menu
        installEditingMenu()

        let shortcuts = GlobalHotKeys { [weak self] action, repeating in
            switch action {
            case .solve: self?.solve()
            case .askVoice: self?.askVoice()
            case .toggleAnswer: self?.toggleAnswer()
            case .scrollUp, .scrollDown: self?.overlay.scroll(up: action == .scrollUp, repeating: repeating)
            default: self?.choose(action)
            }
        }
        shortcuts.intercept = { [weak recorder] chord in recorder?.accept(chord) ?? false }
        self.shortcuts = shortcuts
        do { settings = try loadSettings() }
        catch { settingsError = "无法读取本地设置，请重新填写并保存。" }
        refreshStatus()
        refreshShortcuts()
        if CommandLine.arguments.contains("--preview") { previewAnswer() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        historyMenu.removeAllItems()
        for item in displayed.entries {
            let key = settings.keyBindings[item.slot]?.title ?? "—"
            let row = historyMenu.addItem(withTitle: "\(key)    \(item.source.rawValue) · \(item.title)",
                                          action: #selector(menuSelect(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = item.id
            row.state = displayed.selected === item ? .on : .off
        }
        menu.item(withTitle: "问题历史")?.isEnabled = !displayed.entries.isEmpty
        menu.items.first(where: { $0.action == #selector(previewAnswer) })?.title =
            preview == nil ? "预览问题历史（离线）" : "退出离线预览"
    }

    @objc private func menuSelect(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID, let item = displayed.entries.first(where: { $0.id == id }) {
            choose(item.slot)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(askVoice): practice?.ready == true
        case #selector(previewAnswer): practice == nil
        case #selector(scrollUp), #selector(scrollDown): overlay.canScroll
        case #selector(toggleAnswer): overlay.hasContent
        default: true
        }
    }

    private var enabled: Set<ShortcutAction> {
        var actions: Set<ShortcutAction> = [.solve, .toggleAnswer]
        if practice?.ready == true { actions.insert(.askVoice) }
        if overlay.isVisible { actions.formUnion(displayed.entries.map(\.slot)) }
        if overlay.canScroll { actions.formUnion([.scrollUp, .scrollDown]) }
        return actions
    }

    private func refreshShortcuts() {
        do {
            shortcutIssue = try shortcuts?.apply(settings.keyBindings, enabled: enabled, allowPartial: true)
        } catch { shortcutIssue = error.localizedDescription }
        statusItem?.button?.toolTip = shortcutIssue ?? speechIssue ?? "LC Prompter"
    }

    private func refreshStatus() {
        let active = practice != nil
        let button = statusItem?.button
        let image = NSImage(systemSymbolName: active ? "waveform.circle.fill" : "text.bubble",
                            accessibilityDescription: "LC Prompter")
        image?.isTemplate = true
        button?.image = image
        button?.imagePosition = .imageLeading
        button?.title = active ? (practice?.ready == true ? " 转写" : " 连接中") : (speechIssue == nil ? "" : " !")
        speechSwitch.state = active ? .on : .off
        speechStatus.title = speechIssue ?? (active ? "百炼 · 最近 \(settings.historyMinutes) 分钟 · 全部播放声" : "已关闭 · 仅采集系统播放声")
    }

    private func render(reveal: Bool = false) {
        let status = preview != nil ? "离线预览" : practice?.ready == true ? "转写中" : ""
        overlay.render(displayed, keys: settings.keyBindings, status: status, notice: notice,
                       revealOn: reveal ? NSScreen.pointerScreen : nil)
        refreshShortcuts()
    }

    private func select(_ item: Question?) {
        selection = UUID()
        noticeTimer?.cancel()
        notice = nil
        displayed.select(item)
    }

    private func showNotice(_ text: String, reveal: Bool = false) {
        noticeTimer?.cancel()
        notice = text
        render(reveal: reveal)
        noticeTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            self?.notice = nil
            self?.render()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        recorder.stop()
        practice?.stop()
        practice = nil
        noticeTimer?.cancel()
        history.clear()
        preview?.clear()
        shortcuts?.unregister()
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = preferencesWindow, window.isVisible { window.makeKeyAndOrderFront(nil) }
        else { statusItem?.button?.performClick(nil) }
        return false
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
        let initialIssue = [settingsError, shortcutIssue, speechIssue].compactMap { $0 }.joined(separator: "\n")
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
        shortcutIssue = try shortcuts.apply(value, enabled: enabled) { settings = try next.save() }
        render()
        return shortcutIssue
    }

    private func saveSettings(_ draft: ProviderPreferences) throws {
        var next = draft
        next.keyBindings = settings.keyBindings
        if !next.bailianKey.isEmpty {
            _ = try BailianStream.request(apiKey: next.bailianKey, workspaceID: next.workspaceID)
        }
        let saved = try next.save()
        if saved != settings { stopSpeech() }
        settings = saved
        settingsError = nil
        refreshStatus()
        preferencesWindow?.close()
    }

    @objc private func solve() {
        if let pending = history.entries.last(where: { $0.source == .screenshot && $0.request != nil }) {
            preview = nil
            select(pending)
            render(reveal: true)
            return
        }
        guard let display = NSScreen.pointerScreen?.cgDirectDisplayID else { return }
        guard !settings.key.isEmpty else { showNotice("请在 Preferences 填写解题 API Key。", reveal: true); return }
        preview = nil
        let item = history.add(.screenshot, title: "识别截图中…", text: "正在读取当前屏幕上的题目…")
        select(item)
        answer(item, display: display)
        render(reveal: true)
    }

    private func answer(_ item: Question, display: CGDirectDisplayID? = nil) {
        guard item.request == nil, item.answer == nil || item.needsUpdate else { return }
        guard !settings.key.isEmpty else { item.error = "请先配置解题 API Key。"; return }
        let question = item.text
        item.needsUpdate = false
        item.error = nil
        item.position.offset = 0
        item.request = Task { [weak self, settings, client, capture] in
            do {
                let provider = try settings.makeProvider()
                let result: Answer
                if let display {
                    let data = try await capture(display)
                    try Task.checkCancellation()
                    result = try await client.solve(jpeg: data, provider: provider, key: settings.key)
                } else {
                    result = try await client.solve(question: question, provider: provider, key: settings.key)
                }
                try Task.checkCancellation()
                item.answer = result
                if item.source == .screenshot {
                    if case .solution(let solution) = result {
                        let title = solution.title.flatMap { $0.isEmpty ? nil : $0 } ?? String(solution.idea.prefix(16))
                        item.title = title
                        item.text = solution.question.flatMap { $0.isEmpty ? nil : $0 } ?? title
                    } else {
                        item.title = "截图提问"
                        item.text = "截图中的问题"
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                let denied = (error as? SCStreamError)?.code == .userDeclined
                item.error = denied ? "请在「隐私与安全性 → 屏幕与系统录音」允许 LC Prompter，重新打开后再截屏。" : error.localizedDescription
                if item.source == .screenshot {
                    item.title = "截图提问未完成"
                    item.text = "请重新截图提问。"
                }
                if item.answer != nil { item.needsUpdate = true }
            }
            item.request = nil
            self?.render()
        }
    }

    private func choose(_ slot: ShortcutAction) {
        guard let item = displayed.question(for: slot) else { return }
        if displayed.selected === item && !item.needsUpdate && notice == nil {
            if item.request != nil { return }
            if item.error == nil || item.source == .screenshot {
                select(nil)
                render()
                return
            }
        }
        select(item)
        if item.source == .speech && preview == nil { answer(item) }
        render(reveal: !overlay.isVisible)
    }

    @objc private func toggleSpeech() {
        if practice != nil { stopSpeech(); return }
        guard !settings.bailianKey.isEmpty, !settings.key.isEmpty else {
            speechIssue = "请先填写百炼及解题模型密钥。"
            refreshStatus()
            statusItem?.menu?.cancelTracking()
            showSettings()
            return
        }
        do {
            let live = try makeSession(history, client, settings)
            preview = nil
            practice = live
            speechIssue = nil
            live.onStatus = { [weak self] issue in
                if let issue { self?.stopSpeech(issue: issue) }
                else { self?.refreshStatus(); self?.render() }
            }
            live.interpreter.onResult = { [weak self] item, token, issue in
                self?.received(item, token: token, issue: issue)
            }
            refreshStatus()
            render()
            live.start(settings: settings)
        } catch { stopSpeech(issue: error.localizedDescription) }
    }

    private func stopSpeech(issue: String? = nil) {
        practice?.stop()
        practice = nil
        speechIssue = issue
        noticeTimer?.cancel()
        notice = nil
        refreshStatus()
        render()
        if let issue { showNotice(issue) }
    }

    @objc private func askVoice() {
        guard let practice, practice.ready else { return }
        select(history.selected)
        notice = "正在提取最近的语音问题…"
        render(reveal: true)
        practice.interpreter.ask(selection)
    }

    private func received(_ item: Question?, token: UUID?, issue: String?) {
        speechIssue = issue
        refreshStatus()
        if let token {
            if let item {
                if selection == token { select(item) }
                answer(item)
            } else if selection == token, let issue {
                showNotice(issue)
                return
            }
        }
        render()
    }

    @objc private func scrollUp() { overlay.scroll(up: true) }
    @objc private func scrollDown() { overlay.scroll(up: false) }

    @objc private func toggleAnswer() {
        overlay.toggleVisibility()
        refreshShortcuts()
    }

    @objc private func previewAnswer() {
        guard practice == nil else { return }
        preview = preview == nil ? .example() : nil
        select(displayed.selected)
        render(reveal: true)
    }
}
#endif
