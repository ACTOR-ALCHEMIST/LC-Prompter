#if os(macOS)
import SwiftUI

struct ProviderSettingsView: View {
    @State var draft: ProviderPreferences
    @State var stored: ProviderPreferences
    let loadError: String?
    let shortcutIssue: String?
    let saved: (ProviderPreferences) -> Void
    let solve: () -> Void
    let canToggleAnswer: Bool
    let toggleAnswer: () -> Void
    @State private var error: String?
    @FocusState private var keyFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LC Prompter").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow { Text("API 地址"); TextField("https://api.openai.com/v1", text: $draft.address) }
                GridRow { Text("视觉模型"); TextField("模型名称", text: $draft.model) }
                GridRow { Text("API Key"); SecureField("输入密钥", text: $draft.key).focused($keyFocused) }
            }
            .textFieldStyle(.roundedBorder)
            if draft.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("请填写 API Key 并保存后再截屏解题。").font(.callout)
            }
            if let message = error ?? loadError { Text(message).foregroundStyle(.red).font(.callout) }
            Button("保存设置") {
                do {
                    let value = try draft.save()
                    stored = value
                    draft = value
                    error = nil
                    saved(value)
                    keyFocused = value.key.isEmpty
                } catch { self.error = error.localizedDescription }
            }
            Divider()
            Text("按住 Fn 或 Control + Shift + Command，按 1 解题，按 0 显示或隐藏答案。")
                .font(.callout)
            if let shortcutIssue { Text(shortcutIssue).font(.callout).foregroundStyle(.orange) }
            HStack {
                Button("截屏解题", action: solve).disabled(stored.key.isEmpty || draft != stored)
                Button("显示/隐藏", action: toggleAnswer).disabled(!canToggleAnswer)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 390)
        .onAppear { keyFocused = draft.key.isEmpty }
    }
}
#endif
