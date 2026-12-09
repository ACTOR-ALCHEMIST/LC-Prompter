#if os(macOS)
import AppKit
import ColorSync
import QuartzCore
import ScreenCaptureKit
import SwiftUI

@MainActor
final class IslandController: NSObject, NSApplicationDelegate {
    private let popover = NSPopover()
    private var overlay: AnswerPanel?
    private let client: VisionClient
    private let capture: (CGDirectDisplayID) async throws -> Data
    private var statusItem: NSStatusItem?
    private var request: Task<Void, Never>?
    private var shortcuts: GlobalHotKeys?
    private var shortcutIssue: String?
    private var settings = ProviderPreferences.initial
    private var settingsError: String?

    init(client: VisionClient = VisionClient(), capture: @escaping (CGDirectDisplayID) async throws -> Data = Screenshot.jpeg) {
        self.client = client
        self.capture = capture
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "LC Prompter")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "LC Prompter · Fn + 1 截屏解新题 · Fn + 0 显示/隐藏答案"
        item.button?.target = self
        item.button?.action = #selector(toggleSettings)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        popover.behavior = .transient

        let shortcuts = GlobalHotKeys { [weak self] action in
            switch action {
            case .solve: self?.solve()
            case .toggleAnswer: self?.toggleAnswer()
            }
        }
        self.shortcuts = shortcuts
        shortcutIssue = shortcuts.register()
        do { settings = try ProviderPreferences.load() }
        catch { settingsError = "无法读取本地设置，请重新填写并保存。" }
        if settings.key.isEmpty || shortcutIssue != nil { showSettings() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        request?.cancel()
        shortcuts?.unregister()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func toggleSettings() {
        if popover.isShown { popover.close() } else { showSettings() }
    }

    private func showSettings() {
        guard !popover.isShown, let button = statusItem?.button else { return }
        let view = ProviderSettingsView(draft: settings, stored: settings, loadError: settingsError,
                                       shortcutIssue: shortcutIssue, saved: { [weak self] value in
            self?.settings = value
            self?.settingsError = nil
            if !value.key.isEmpty { self?.popover.close() }
        }, solve: { [weak self] in self?.solve() }, canToggleAnswer: overlay != nil,
           toggleAnswer: { [weak self] in self?.toggleAnswer() })
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        hosting.view.window?.makeKey()
    }

    private func solve() {
        guard request == nil else { return }
        let configuration = settings
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main,
              let displayID = screen.cgDirectDisplayID else { return }
        let panel = overlay ?? AnswerPanel()
        overlay = panel
        let missingKey = configuration.key.isEmpty
        panel.update(missingKey ? .error("请在设置中填写 API Key 并保存。") : .loading, on: screen)
        panel.setShown(true)
        guard !missingKey else { showSettings(); return }
        popover.close()
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do {
                let provider = try Provider(address: configuration.address, model: configuration.model)
                let jpeg = try await capture(displayID)
                try Task.checkCancellation()
                let answer = try await client.solve(jpeg: jpeg, provider: provider, key: configuration.key)
                try Task.checkCancellation()
                panel.update(.answer(answer), on: screen)
            } catch {
                guard !Task.isCancelled else { return }
                let denied = (error as? SCStreamError)?.code == .userDeclined
                panel.update(denied ? .capturePermission : .error(error.localizedDescription), on: screen)
            }
        }
    }

    private func toggleAnswer() {
        guard let overlay else { return }
        popover.close()
        overlay.setShown(!overlay.isVisible)
    }
}

enum PanelContent {
    case loading
    case capturePermission
    case answer(Answer)
    case error(String)
}

final class AnswerPanel: NSPanel {
    private var showsNotice = false
    private var wantsPresentation = false
    private var dismissal: Task<Void, Never>?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "LC Prompter"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setShown(_ shown: Bool) {
        wantsPresentation = shown
        if shown { orderFrontRegardless() } else { orderOut(nil) }
        scheduleNoticeFade()
    }

    func update(_ message: PanelContent, on screen: NSScreen) {
        let visible = screen.visibleFrame
        let width = min(520, visible.width - 24)
        let body = AnswerView(message: message).padding(16).frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        let naturalHeight = ceil(NSHostingView(rootView: body).fittingSize.height)
        let height = min(naturalHeight, visible.height * 0.52)
        let card = ScrollView { body }
            .scrollDisabled(naturalHeight <= height)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.08).opacity(0.87)))
            .environment(\.colorScheme, .dark)
        contentView = NSHostingView(rootView: card)
        let top = visible.maxY - min(72, visible.height * 0.08)
        setFrame(NSRect(x: visible.midX - width / 2, y: top - height, width: width, height: height), display: true)
        switch message {
        case .answer: showsNotice = false
        case .loading, .capturePermission, .error: showsNotice = true
        }
        if wantsPresentation { orderFrontRegardless() }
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

private struct AnswerView: View {
    let message: PanelContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch message {
            case .loading:
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("正在解题…") }
            case .capturePermission:
                Text("请在系统设置 → 隐私与安全性 → 屏幕与系统录音中允许 LC Prompter，重新打开应用后再按 Fn + 1。")
            case .error(let message):
                Text(verbatim: message)
            case .answer(.text(let text)):
                Text(verbatim: text)
            case .answer(.solution(let solution)):
                section("思路", solution.idea)
                if !solution.steps.isEmpty {
                    section("极简解法", solution.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                }
                if !solution.code.isEmpty {
                    section("简单代码", solution.code, monospaced: true)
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
