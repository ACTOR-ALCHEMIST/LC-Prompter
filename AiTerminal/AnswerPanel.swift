#if os(macOS)
import AppKit
import SwiftUI

final class AnswerPanel: NSPanel {
    private var position: ReadingPosition?
    private(set) var hasContent = false
    private var hiddenByUser = false
    private var target: NSScreen?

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
    var canScroll: Bool { isVisible && (position?.limit ?? 0) > 0 }
    var scrollOffset: CGFloat { position?.offset ?? 0 }

    func scroll(up: Bool, repeating: Bool = false) {
        guard canScroll, let position else { return }
        let distance = repeating ? 5 : min(72, position.viewport * 0.8)
        let next = min(position.limit, max(0, position.offset + (up ? -distance : distance)))
        guard next != position.offset else { return }
        withAnimation(repeating ? nil : .easeOut(duration: 0.13)) { position.offset = next }
    }

    func toggleVisibility() {
        guard hasContent else { return }
        hiddenByUser = isVisible
        if hiddenByUser { orderOut(nil) } else { orderFrontRegardless() }
    }

    func render(_ history: QuestionHistory, keys: ShortcutPreferences, status: String, notice: String?,
                revealOn screen: NSScreen? = nil) {
        let entries = history.entries
        let selected = history.selected
        hasContent = !entries.isEmpty || notice != nil
        if let screen { hiddenByUser = false; target = screen }
        guard hasContent else {
            orderOut(nil)
            position = nil
            contentView = nil
            return
        }
        if target == nil || !NSScreen.screens.contains(where: { $0 == target }) { target = .pointerScreen }
        guard let visible = target?.visibleFrame else { return }
        let available = max(1, visible.width - 24)
        let left = entries.isEmpty ? 0 : min(231, floor(available * 0.36))
        let right = selected == nil && notice == nil ? 0 : min(480, available - left)
        let limit = floor(visible.height * 0.30)
        let height = entries.isEmpty ? min(limit, 88) : min(limit, 284)
        let slot = selected.flatMap { item in entries.contains { $0 === item } ? item.slot : nil }
        let state = notice == nil ? (selected?.position ?? ReadingPosition()) : ReadingPosition()
        let content = ThreadView(item: selected, slot: slot, keys: keys, notice: notice)
            .frame(width: max(1, right - 34), alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
        if right > 0 {
            let measured = NSHostingView(rootView: content).fittingSize.height
            state.viewport = max(1, height - 28)
            state.limit = max(0, ceil(measured) - state.viewport)
            state.offset = min(state.offset, state.limit)
            position = state
        } else { position = nil }
        let card = HStack(spacing: 0) {
            if left > 0 {
                HistoryBar(entries: entries, selected: selected, keys: keys, status: status, height: height)
                    .frame(width: left, height: height)
                    .background(.white.opacity(0.045))
                    .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.09)).frame(width: 1) }
            }
            if right > 0 {
                ReadingViewport(content: content, position: state)
                    .frame(width: right, height: height)
            }
        }
        .frame(width: left + right, height: height)
        .background(Color(red: 0.061, green: 0.075, blue: 0.095).opacity(0.94))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .environment(\.colorScheme, .dark)
        .textSelection(.disabled)
        .allowsHitTesting(false)
        contentView = NSHostingView(rootView: card)
        let top = visible.maxY - min(72, visible.height * 0.08)
        // Keep the narrow bar stationary when the answer opens on the right.
        let x = visible.midX - (left == 0 ? right : min(available, left + 480)) / 2
        setFrame(NSRect(x: x, y: top - height, width: left + right, height: height), display: true)
        if !hiddenByUser && !isVisible { orderFrontRegardless() }
    }
}

extension NSScreen {
    static var pointerScreen: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(pointer) } ?? main
    }
}

private struct ReadingViewport<Content: View>: View {
    let content: Content
    let position: ReadingPosition

    var body: some View {
        content.offset(y: -position.offset)
            .frame(maxWidth: .infinity)
            .frame(height: position.viewport, alignment: .top)
            .clipped()
            .overlay(alignment: .topTrailing) { ReadingIndicator(position: position) }
    }
}

private struct ReadingIndicator: View {
    let position: ReadingPosition
    var body: some View {
        if position.limit > 0 {
            let height = position.viewport
            let thumb = max(12, height * height / (height + position.limit))
            Capsule().fill(.white.opacity(0.43)).frame(width: 3, height: thumb)
                .offset(x: -5, y: (height - thumb) * position.offset / position.limit)
        }
    }
}

private struct SourceBadge: View {
    let source: QuestionSource
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: source == .speech ? "waveform" : "display")
            Text(source.rawValue)
        }
        .foregroundStyle(source == .speech ? Color.mint : Color(red: 0.64, green: 0.82, blue: 1))
        .font(.system(size: 11, weight: .medium))
    }
}

private struct HistoryBar: View {
    let entries: [Question]
    let selected: Question?
    let keys: ShortcutPreferences
    let status: String
    let height: CGFloat

    var body: some View {
        let row = (height - 40) / CGFloat(ShortcutAction.slots.count)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("问题历史").font(.system(size: 13, weight: .semibold))
                Spacer()
                if !status.isEmpty {
                    Label(status, systemImage: status == "转写中" ? "waveform" : "circle.dotted")
                        .foregroundStyle(status == "转写中" ? Color.mint : Color.secondary)
                        .font(.system(size: 11))
                }
            }.padding(.horizontal, 7).frame(height: 34)
            ForEach(entries) { item in
                let active = item === selected
                HStack(spacing: 9) {
                    Text(verbatim: keys[item.slot]?.title ?? "—")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.62)
                        .frame(minWidth: 34, maxWidth: 45, minHeight: 22)
                        .foregroundStyle(active ? Color.black : Color.white.opacity(0.87))
                        .background(active ? Color(red: 0.77, green: 0.88, blue: 0.99) : Color.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 5))
                    if row >= 35 {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                SourceBadge(source: item.source)
                                Text(item.created, style: .time).monospacedDigit()
                                Spacer(minLength: 1)
                                Text(state(item)).foregroundStyle(item.needsUpdate || item.error != nil ? Color.orange : .secondary)
                            }.font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Text(verbatim: item.title).font(.system(size: 13, weight: active ? .semibold : .regular))
                                .foregroundStyle(.white.opacity(active ? 1 : 0.9))
                        }.lineLimit(1)
                    } else {
                        SourceBadge(source: item.source).fixedSize()
                        Text(verbatim: item.title).lineLimit(1).font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if item.needsUpdate { Image(systemName: "arrow.clockwise").foregroundStyle(.orange) }
                    }
                }
                .padding(.horizontal, 7)
                .frame(height: max(1, row - 2))
                .background(.blue.opacity(active ? 0.17 : 0), in: RoundedRectangle(cornerRadius: 8))
                .frame(height: row)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 7)
    }

    private func state(_ item: Question) -> String {
        if item.needsUpdate { return "条件更新" }
        if item.request != nil { return "解答中" }
        if item.error != nil { return "失败" }
        if item === selected { return "阅读中" }
        return item.answer == nil ? "待答" : "已答"
    }
}

private struct ThreadView: View {
    let item: Question?
    let slot: ShortcutAction?
    let keys: ShortcutPreferences
    let notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let notice {
                Text(verbatim: notice).foregroundStyle(.orange).font(.callout)
            } else if let item {
                HStack(spacing: 6) {
                    Spacer()
                    SourceBadge(source: item.source)
                    if let slot, let chord = keys[slot] {
                        Text(chord.title + (item.needsUpdate ? " 按新条件重答" : " 收起"))
                    } else if slot == nil { Text("已移出历史 · 继续阅读") }
                }.foregroundStyle(.secondary).font(.caption)
                HStack {
                    Spacer(minLength: 12)
                    Text(verbatim: item.text)
                        .padding(.vertical, 7).padding(.horizontal, 11)
                        .background(Color(red: 0.13, green: 0.22, blue: 0.3),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                if let error = item.error { Text(verbatim: error).foregroundStyle(.orange) }
                if item.request != nil {
                    HStack { ProgressView().controlSize(.small); Text("正在解题…") }.foregroundStyle(.secondary)
                } else if let answer = item.answer {
                    switch answer {
                    case .text(let text):
                        section("回答", text)
                    case .solution(let solution):
                        section("思路", solution.idea)
                        if let principle = solution.principle, !principle.isEmpty { section("原理", principle) }
                        if !solution.steps.isEmpty {
                            section("步骤", solution.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                        }
                        if !solution.code.isEmpty {
                            Text("核心代码").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(verbatim: solution.code)
                                .font(.system(size: 13, design: .monospaced)).foregroundStyle(Color.mint)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white).font(.system(size: 14))
    }

    private func section(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: "sparkles").font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.8, green: 0.76, blue: 1))
            Text(verbatim: value).lineSpacing(2)
        }
    }
}
#endif
