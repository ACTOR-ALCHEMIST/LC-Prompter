#if os(macOS)
import SwiftUI

struct ProviderSettingsView: View {
    @State var draft: ProviderPreferences
    @ObservedObject var recorder: ShortcutRecorder
    @State var message: String?
    let saveShortcuts: (ShortcutPreferences) throws -> String?
    let save: (ProviderPreferences) throws -> Void
    let cancel: () -> Void

    private var shortcuts: Binding<ShortcutPreferences> {
        Binding(get: { draft.keyBindings }, set: { newValue in
            do {
                let issue = try saveShortcuts(newValue)
                draft.keyBindings = newValue
                message = issue
            } catch { message = error.localizedDescription }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Provider") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow { Text("API 地址"); TextField("https://api.openai.com/v1", text: $draft.address) }
                    GridRow { Text("视觉模型"); TextField(Provider.recommendedModel, text: $draft.model) }
                    GridRow { Text("API Key"); SecureField("输入服务商密钥", text: $draft.key) }
                }
                .textFieldStyle(.roundedBorder)
                .padding(8)
            }
            GroupBox("快捷键") {
                VStack(alignment: .leading, spacing: 10) {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            Text("主用")
                            Text("备用")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        GridRow {
                            Text("截屏解题")
                            shortcutCell(.primarySolve, shortcuts.primary.solve)
                            shortcutCell(.alternateSolve, shortcuts.alternate.solve)
                        }
                        GridRow {
                            Text("显示/隐藏")
                            shortcutCell(.primaryToggle, shortcuts.primary.toggle)
                            shortcutCell(.alternateToggle, shortcuts.alternate.toggle)
                        }
                    }
                    if recorder.slot != nil {
                        Text(recorder.hint ?? "按下想使用的组合键，按 Esc 取消录制。")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("快捷键更改立即生效。⌃ Control　⇧ Shift　⌥ Option　⌘ Command")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button("恢复默认快捷键") {
                        recorder.stop()
                        shortcuts.wrappedValue = ShortcutPreferences()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            if let issue = message {
                Text(verbatim: issue).foregroundStyle(.red).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("关闭", action: cancel).keyboardShortcut(.cancelAction)
                Button("保存 Provider") {
                    do { try save(draft) }
                    catch { message = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(recorder.slot != nil)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    private func shortcutCell(_ slot: ShortcutRecorder.Slot, _ chord: Binding<KeyChord?>) -> some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(ShortcutModifier.allCases, id: \.self) { modifier in
                    Menu(modifier.title) {
                        ForEach(0...9, id: \.self) { digit in
                            Button(String(digit)) {
                                recorder.stop()
                                chord.wrappedValue = .digit(digit, with: modifier)
                            }
                        }
                    }
                }
                Divider()
                Button("停用") { recorder.stop(); chord.wrappedValue = nil }
            } label: {
                Text(verbatim: chord.wrappedValue?.title ?? "停用")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(recorder.slot == slot ? "取消" : "录制") {
                if recorder.slot == slot { recorder.stop() }
                else {
                    recorder.begin(slot, in: NSApp.keyWindow) { chord.wrappedValue = $0 }
                }
            }
        }
    }
}
#endif
