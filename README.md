# LC Prompter

在 Mac 上练习 LeetCode、数学或 ACM 题目时，把鼠标放到题目所在的屏幕，按 **Fn + 1** 或 **Control + Shift + Command + 1**。LC Prompter 调用你选择的视觉模型，把一句思路、几个解题步骤和核心代码显示在屏幕上方。答案使用简体中文，浮窗不会抢走编辑器的键盘焦点。

**适用设备**　Apple 芯片 Mac · macOS 26.3 或更高版本

[下载 v1.1 DMG](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/releases/download/v1.1/LC-Prompter-1.1-macOS-arm64.dmg) · [所有版本与校验文件](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/releases)

<img src="docs/answer-preview.png" width="568" alt="两数之和的浮窗示例，依次显示哈希表思路、两个解题步骤和 Python 代码。">

## 安装与首次使用

1. 打开下载的 DMG，把 **LC Prompter** 拖入同一窗口的 **Applications（应用程序）**，然后从「应用程序」打开。
2. v1.1 使用临时签名，尚未通过 Apple 公证。如果 macOS 拦截首次打开，确认文件来自本仓库的 Release 后，打开「系统设置 → 隐私与安全性」，找到 LC Prompter 并点「仍要打开」。[Apple 首次打开说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)
3. 点菜单栏的对话气泡，选择 **Preferences…**，填写 **API 地址、视觉模型、API Key** 并保存。服务需要支持 HTTPS 和 OpenAI 兼容的 Chat Completions 图片输入。使用自己的服务商密钥，费用由该服务商计收。
4. 将鼠标移到题目所在的显示器，用下表中的任一组默认快捷键解题。首次截图时按照系统提示，在「隐私与安全性 → 屏幕与系统录音」允许 LC Prompter。按提示退出并重新打开应用，再按一次快捷键。

| 默认主用快捷键 | 默认备用快捷键（含外置键盘） | 操作 |
| --- | --- | --- |
| **Fn + 1** | **Control + Shift + Command + 1** | 截取鼠标所在的整块屏幕一次，开始解新题。等待回答时重复按键只会保留当前请求。 |
| **Fn + 0** | **Control + Shift + Command + 0** | 隐藏或恢复当前回答，可反复切换。切换时不会截图或调用模型。 |

使用键盘主区顶排的数字。部分外置键盘在固件中处理 Fn，遇到这种情况请使用通用快捷键。PC 键盘默认用 Windows 徽标键对应 Command。快捷键被其他应用占用时，可以直接使用菜单里的「截屏解题」和「显示/隐藏答案」。代码语言跟随截图中可辨认的编辑器语言，默认使用 Python。

## Preferences

点菜单栏图标后选择 **Preferences…**。修改 API 地址、模型或密钥后点「保存 Provider」。

「截屏解题」和「显示/隐藏」各有主用、备用两个快捷键。点击当前组合可以选择常用修饰键和顶排数字，或选择「停用」。也可以点击旁边的 **录制**，按一次想用的组合，例如 **Control + Option + K**。可以录制带修饰键的字母、数字和符号，也可以单独使用 F1–F20（需键盘向 macOS 发送该键）。按 Esc 或点「取消」可退出录制。

快捷键录制成功即生效，下次启动还会保留。遇到重复或已占用的组合时，应用保留原设置并提示重选。某些系统级快捷键会被 macOS 先行处理，这种情况请按 Esc 后换一个组合。

## 配置与隐私

- **API 地址**可以填服务商提供的基础地址（例如 `https://api.openai.com/v1`），也可以填完整的 `/chat/completions` 接口地址。「视觉模型」填写服务商提供的模型 ID。
- **默认模型**为 OpenAI 的 `gpt-6.1-terra`，支持图片输入。应用在官方接口上使用低推理强度，以缩短等待并保留解题推理。升级时，官方接口上的旧默认值 `gpt-4o-mini` 会切换到新模型。自选的其他模型和第三方服务沿用已有设置。[OpenAI 模型说明](https://developers.openai.com/api/docs/models/gpt-6.1-terra)
- **截图范围**是鼠标所在显示器的完整画面，包含可见的其他窗口，排除 LC Prompter 自己的窗口。请在按键前确认这块屏幕上可以发送的内容。
- **数据流向**是从你的 Mac 直接发到设置中的模型服务。应用在内存中处理截图与答案。服务端的留存和计费规则取决于你的服务商。
- **密钥存储**使用应用沙盒内的 `provider.json`，按明文保存，文件权限为 `0600`。应用不读取钥匙串。要移除本机保存的密钥，清空「API Key」并点「保存 Provider」。

## 从源码构建

已在 Xcode 26.6 和 Apple 芯片 Mac 上验证。项目使用 Swift、AppKit、SwiftUI 和 ScreenCaptureKit，仅依赖系统框架。在仓库根目录运行：

```sh
xcodebuild -project AiTerminal.xcodeproj -scheme AiTerminal \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build ONLY_ACTIVE_ARCH=YES build
open "build/Build/Products/Release/LC Prompter.app"
```

要把构建产物打包为带「应用程序」快捷方式的只读 DMG，运行：

```sh
mkdir -p dist
./scripts/package-dmg.sh "build/Build/Products/Release/LC Prompter.app" \
  "dist/LC-Prompter-macOS-arm64.dmg"
```

## 反馈与贡献

欢迎通过 Issues 报告问题，或提交 Pull Request。报告兼容性问题时，请附上 macOS 版本、芯片和复现步骤。如果与模型有关，可以提供服务商和模型名称，请隐去密钥和私人屏幕内容。[提交反馈](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/issues)

本项目采用 [MIT 许可证](LICENSE)。
