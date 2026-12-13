# LC Prompter

在 Mac 上练习 LeetCode、ACM、数学或机器学习面试题时，把鼠标放到题目所在的显示器，按 **⌥ Option + 1**。LC Prompter 用一次视觉模型请求给出思路、原理、步骤和适用的核心代码。浮窗位于屏幕上方，不抢键盘焦点。点击、拖动、选择和滚轮操作会穿透浮窗，作用在下方的应用上。

**适用设备**　Apple 芯片 Mac · macOS 26.3 或更高版本

[下载 v1.2 DMG](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/releases/download/v1.2/LC-Prompter-1.2-macOS-arm64.dmg) · [所有版本与校验文件](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/releases)

**从 v1.1 升级**　先从菜单栏退出旧版，再替换应用。原有服务商设置继续沿用。新版改用 ⌥ 1 解题、⌥ 2 和 ⌥ 3 滚动、⌥ 0 切换显隐。要继续用原来的快捷键，请在 Preferences 中重新录制。

<img src="docs/attention-preview.png" width="480" alt="多头注意力的离线示例，包含思路、原理、步骤和可以滚动阅读的代码。">

## 安装与首次使用

1. 打开下载的 DMG，把 **LC Prompter** 拖入同一窗口的 **Applications（应用程序）**，然后从「应用程序」打开。
2. v1.2 使用临时签名，尚未通过 Apple 公证。如果 macOS 拦截首次打开，确认文件来自本仓库的 Release 后，打开「系统设置 → 隐私与安全性」，找到 LC Prompter 并点「仍要打开」。[Apple 首次打开说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)
3. 点菜单栏的对话气泡，选择 **Preferences…**，填写 **API 地址、视觉模型、API Key** 并保存。服务需要支持 HTTPS 和 OpenAI 兼容的 Chat Completions 图片输入。使用自己的服务商密钥，费用由该服务商计收。
4. 首次截图时按照系统提示，在「隐私与安全性 → 屏幕与系统录音」允许 LC Prompter。按提示退出并重新打开应用，再按一次解题快捷键。

## 阅读浮窗

可先在菜单栏选择「预览长答案（离线）」试用滚动和显隐切换。示例不截图、不访问网络，也不需要 API Key。浮窗宽度最多 480 点，高度不超过屏幕可用高度的 30%，右侧细条指示长答案的阅读位置。

| 默认快捷键 | 操作 |
| --- | --- |
| **⌥ 1** | 截取鼠标所在的整块屏幕一次，开始解新题。等待回答时重复按键只保留当前请求。 |
| **⌥ 2** | 向上滚动约四行，长按连续滚动。 |
| **⌥ 3** | 向下滚动约四行，长按连续滚动。 |
| **⌥ 0** | 显示时按一下隐藏，再按一下恢复原来的阅读位置。切换不会截图或发起新请求。等待时隐藏，解题会在后台继续，结果不会自动弹出。 |

使用键盘主区顶排数字。PC 键盘上的 Alt 通常对应 Option。解题和显隐键在应用运行期间全局生效，滚动键只在长答案可见时生效。全局按键可能覆盖其他应用的同名快捷键或特殊字符输入。快捷键冲突时也可通过菜单栏操作。

## Preferences

点菜单栏图标后选择 **Preferences…**。修改 API 地址、模型或密钥后点「保存 Provider」。

每个动作可以设置一个快捷键。点击当前组合可以选择常用修饰键和顶排数字，或选择「停用」。也可以点击旁边的 **录制**，按一次想用的组合，例如 **Control + Option + K**。可以录制带修饰键的字母、数字和符号，也可以单独使用 F1–F20（需键盘向 macOS 发送该键）。按 Esc 或点「取消」可退出录制。

快捷键录制成功即生效，下次启动还会保留。遇到重复或已占用的组合时，应用保留原设置并提示重选。某些系统级快捷键会被 macOS 先行处理，这种情况请按 Esc 后换一个组合。

## 配置与隐私

- **API 地址**可以填服务商提供的基础地址（例如 `https://api.openai.com/v1`），也可以填完整的 `/chat/completions` 接口地址。「视觉模型」填写服务商提供的模型 ID。
- **DeepSeek** 可填写 `https://api.deepseek.com` 和 `deepseek-flash`，使用高细节截图和 JSON 输出。默认关闭思考模式以缩短等待时间。遇到难题时可在 Preferences 勾选「加强推理」并保存，启用低强度思考。当前 V4-Pro 不支持图片输入。[图像理解](https://api-docs.deepseek.com/zh-cn/guides/vision/) · [模型及价格](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)
- **默认模型**为 OpenAI 的 `gpt-6.1-terra`，支持图片输入。应用在官方接口上使用低推理强度，以缩短等待并保留解题推理。升级时，官方接口上的旧默认值 `gpt-4o-mini` 会切换到新模型。自选的其他模型和第三方服务沿用已有设置。[OpenAI 模型说明](https://developers.openai.com/api/docs/models/gpt-6.1-terra)
- **截图范围**是鼠标所在显示器的完整画面，包含可见的其他窗口，排除 LC Prompter 自己的窗口。请在按键前确认这块屏幕上可以发送的内容。
- **数据流向**是从你的 Mac 直接发到设置中的模型服务。应用在内存中处理截图与答案。服务端的留存和计费规则取决于你的服务商。
- **密钥存储**使用应用沙盒内的 `provider.json`，按明文保存，文件权限为 `0600`。应用不读取钥匙串。要移除本机保存的密钥，清空「API Key」并点「保存 Provider」。

## 从源码构建

项目使用 Swift、AppKit、SwiftUI 和 ScreenCaptureKit，仅依赖系统框架。先退出其他正在运行的 LC Prompter 实例，避免占用相同的快捷键。

在只有 Xcode Command Line Tools 的 Apple 芯片 Mac 上，可以在仓库根目录运行以下命令。去掉 `--args --preview` 即可静默启动菜单栏应用。

```sh
./scripts/test-overlay.sh
./scripts/build-local.sh
open -g "build/Local/LC Prompter.app" --args --preview
```

测试会短暂显示浮窗并注册快捷键，在进程内分发测试事件，使用模拟截图和本地响应。请在有图形桌面的 macOS 会话运行。

要用命令行工具构建优化版本并生成 v1.2 安装包和校验文件，请在仓库根目录运行以下命令。

```sh
./scripts/build-local.sh --release
mkdir -p dist
./scripts/package-dmg.sh "build/Local/LC Prompter.app" "dist/LC-Prompter-1.2-macOS-arm64.dmg"
(cd dist && shasum -a 256 LC-Prompter-1.2-macOS-arm64.dmg > SHA256SUMS.txt)
```

安装完整 Xcode 后也可构建 Release 版本。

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
