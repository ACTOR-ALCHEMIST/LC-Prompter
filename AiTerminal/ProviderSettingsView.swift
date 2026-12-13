#if os(macOS)
import SwiftUI

struct ProviderSettingsView: View {
    @State var draft: ProviderPreferences
    @State private var showKeys = false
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
            Picker("偏好设置", selection: $showKeys) {
                Text("模型与语音").tag(false)
                Text("快捷键").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            .frame(maxWidth: .infinity)
            if showKeys {
                shortcutSettings
            } else {
                provider
                speech
            }
            if let issue = message {
                Text(verbatim: issue).foregroundStyle(.red).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("关闭", action: cancel).keyboardShortcut(.cancelAction)
                Button("保存设置") {
                    do { try save(draft) }
                    catch { message = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(recorder.slot != nil)
            }
        }
        .padding(20)
        .frame(width: 570)
    }

    private var provider: some View {
        GroupBox("解题和问题提取") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow { Text("API 地址"); TextField("https://api.openai.com/v1", text: $draft.address) }
                GridRow { Text("模型"); TextField(Provider.recommendedModel, text: $draft.model) }
                GridRow { Text("API Key"); SecureField("输入服务商密钥", text: $draft.key) }
                if (try? draft.makeProvider().usesDeepSeekFlash) == true {
                    GridRow {
                        Text("DeepSeek")
                        Toggle("加强推理（适合难题，等待时间更长）", isOn: $draft.thinkingEnabled)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .padding(8)
        }
    }

    private var speech: some View {
        GroupBox("实时语音识别 · 阿里云百炼（北京）") {
            VStack(alignment: .leading, spacing: 12) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow { Text("百炼 API Key"); SecureField("填写北京地域的 API Key", text: $draft.bailianKey) }
                    GridRow { Text("业务空间 ID"); TextField("可选，默认使用公共接入点", text: $draft.workspaceID) }
                    GridRow {
                        Text("语音回看")
                        Picker("回看时长", selection: $draft.historyMinutes) {
                            ForEach(1...5, id: \.self) { n in Text("\(n) 分钟").tag(n) }
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                }.textFieldStyle(.roundedBorder)
                Text("从菜单栏打开「云端语音识别」后，所有应用的播放声将实时发给百炼，转写内容会发给上方模型提取问题。两项服务均可能计费。请先取得相关人员同意。")
                Text("不采集麦克风。关闭后清空音频与转写，最近五道题保留至退出。保存服务或时长变更会停止采集。")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
        }
    }

    private var shortcutSettings: some View {
        GroupBox("快捷键") {
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(ShortcutAction.allCases, id: \.self) { action in
                        GridRow {
                            Text(action.title)
                            shortcutCell(action, shortcuts[action])
                        }
                    }
                }
                Text("历史键仅在对应题目可见时生效。长按滚动键可连续翻阅。")
                    .font(.callout).foregroundStyle(.secondary)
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
        .onDisappear { recorder.stop() }
    }

    private func shortcutCell(_ slot: ShortcutAction, _ chord: Binding<KeyChord?>) -> some View {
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
            .frame(width: 180)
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
