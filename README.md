# LC Prompter

在 Mac 上练习 LeetCode、ACM 或机器学习面试题。按 **⌥1** 问屏幕上的题，或开启云端语音识别后按 **⌥2** 问刚听到的题。截图题和语音题共用五条历史，题目和解答分栏显示。浮窗不抢焦点，点击、拖动、选择和滚轮操作都穿透到下方应用。

**适用设备**　Apple 芯片 Mac · macOS 26.3 或更高版本

[GitHub Releases 与安装包](https://github.com/ACTOR-ALCHEMIST/LC-Prompter/releases)

**升级到 v1.3**　退出旧版再替换应用。原有服务商设置继续沿用。默认滚动键从 ⌥2 / ⌥3 改为 ⌥8 / ⌥9。自定义和已停用的旧动作优先保留，与旧组合冲突的新键位可在 Preferences 另行设置。

<img src="docs/history-preview.png" width="711" alt="五条题目历史包含截图和语音来源，右侧展示多头注意力问题和解答。">

## 安装与首次使用

1. 打开下载的 DMG，把 **LC Prompter** 拖入同一窗口的 **Applications（应用程序）**，然后从「应用程序」打开。
2. 本地构建使用临时签名，尚未通过 Apple 公证。如果 macOS 拦截首次打开，确认文件来自本仓库的 Release 后，打开「系统设置 → 隐私与安全性」，找到 LC Prompter 并点「仍要打开」。[Apple 首次打开说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)
3. 点菜单栏的对话气泡，选择 **Preferences…**，填写 **API 地址、模型、API Key** 并保存。服务需要支持 HTTPS 和 OpenAI 兼容的 Chat Completions 图片输入。使用自己的服务商密钥，费用由该服务商计收。
4. 首次截图时按照系统提示，在「隐私与安全性 → 屏幕与系统录音」允许 LC Prompter。按提示退出并重新打开应用，再按一次解题快捷键。

## 云端语音识别

1. 在 Preferences 的「模型与语音」中填写[阿里云百炼北京地域 API Key](https://bailian.console.aliyun.com/?tab=model#/api-key)。默认走公共接入点，必要时指定北京地域的业务空间 ID。设置语音回看时长（1–5 分钟，默认 3 分钟）。点击「保存设置」。
2. 在有权处理相关音频并获得参与者同意后，打开菜单栏的「云端语音识别」开关，按 macOS 提示允许系统音频录制。菜单栏显示「转写」后才开始处理。每次启动时开关都处于关闭状态。
3. 应用通过 Core Audio 采集所有其他应用的播放声，持续发送给百炼 `qwen-audio-3.1-asr-flash-streaming`，用已配置的解题模型从分句转写和上下文中提取问题。系统通知、其他网页和通话也可能被转写。麦克风保持关闭。语音路径不截图。
4. 有新题时左栏更新，补充条件合并到原题，独立追问另列。只有主动提问或选题时才生成答案。请核对识别出的术语、数字和限制条件。
5. **隐藏浮窗不会停止采集**。练习结束时关闭开关，立即停止上传，清空内存中的音频和转写。停止或修改服务设置后，题目、答案和阅读位置仍可使用。最近五题只在本次运行中保留，退出时清空。

实时转写和问题提取在按键前就会产生云端请求，两项服务均可能计费。关闭开关不能撤回已发送的数据。服务端的数据留存和收费由服务商决定。[百炼实时语音识别](https://help.aliyun.com/zh/model-studio/real-time-speech-recognition-user-guide) · [计费说明](https://help.aliyun.com/zh/model-studio/model-pricing#qwen-audio-asr-streaming)

## 阅读浮窗

在菜单栏选择「预览问题历史（离线）」可试用五道示例题，不会截图、开麦或联网。选择「退出离线预览」可恢复自己的历史。浮窗高度不超过屏幕可用高度的 30%，长答案右侧显示阅读位置。

| 默认快捷键 | 操作 |
| --- | --- |
| **⌥1** | 截取鼠标所在屏幕一次并提问。截图请求尚未完成时，重复按键回到该请求。 |
| **⌥2** | 从当前回看窗口中提取最近的问题，包括按键时已收到的未断句文字。仅转写期间启用。 |
| **⌥3–7** | 选中左栏相应题目。再按同一键收起答案，重新展开恢复阅读位置。有条件更新时按原键重答。 |
| **⌥8 / ⌥9** | 上翻或下翻约四行，长按连续滚动。只在长答案可见时生效。 |
| **⌥0** | 隐藏整组浮窗，再按恢复。等待期间隐藏，结果到达不会自动弹出。 |

第六题复用最早题目的键位，其他题目不换键。正在看的题目即使被移出历史，也能继续读到切换为止。后台完成的请求不会切走当前答案。隐藏时释放选题键，主动按 ⌥1 或 ⌥2 会重新打开浮窗。

使用主键盘顶排数字。PC 键盘上的 Alt 通常对应 Option。全局快捷键可能覆盖其他应用的相同组合或特殊字符输入。发生冲突时可通过菜单栏选题和操作。v1.3 不保证第三方整屏共享时排除浮窗。

## Preferences

点菜单栏图标后选择 **Preferences…**。修改 API 地址、模型或密钥后点「保存设置」。

每个动作可以设置一个快捷键。点击当前组合可以选择常用修饰键和顶排数字，或选择「停用」。也可以点击旁边的 **录制**，按一次想用的组合，例如 **Control + Option + K**。可以录制带修饰键的字母、数字和符号，也可以单独使用 F1–F20（需键盘向 macOS 发送该键）。按 Esc 或点「取消」可退出录制。

快捷键录制成功即生效，下次启动还会保留。遇到重复或已占用的组合时，应用保留原设置并提示重选。某些系统级快捷键会被 macOS 先行处理，这种情况请按 Esc 后换一个组合。

## 配置与隐私

- **API 地址**可以填服务商提供的基础地址（例如 `https://api.openai.com/v1`），也可以填完整的 `/chat/completions` 接口地址。「模型」填写服务商提供的模型 ID。
- **DeepSeek** 可填写 `https://api.deepseek.com` 和 `deepseek-flash`，使用高细节截图和 JSON 输出。默认关闭思考模式以缩短等待时间。遇到难题时可在 Preferences 勾选「加强推理」并保存，启用低强度思考。当前 V4-Pro 不支持图片输入。[图像理解](https://api-docs.deepseek.com/zh-cn/guides/vision/) · [模型及价格](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)
- **默认模型**为 OpenAI 的 `gpt-6.1-terra`，支持图片输入。应用在官方接口上使用低推理强度，以缩短等待并保留解题推理。升级时，官方接口上的旧默认值 `gpt-4o-mini` 会切换到新模型。自选的其他模型和第三方服务沿用已有设置。[OpenAI 模型说明](https://developers.openai.com/api/docs/models/gpt-6.1-terra)
- **截图范围**是鼠标所在显示器的完整画面，包含可见的其他窗口，排除 LC Prompter 自己的窗口。请在按键前确认这块屏幕上可以发送的内容。
- **数据流向**是从你的 Mac 直接发到设置中的模型服务。应用在内存中处理截图与答案。服务端的留存和计费规则取决于你的服务商。
- **密钥存储**使用应用沙盒内的 `provider.json`，按明文保存，文件权限为 `0600`。应用不读取钥匙串。要移除本机保存的密钥，清空对应的密钥并点「保存设置」。

## 从源码构建

项目使用 Swift、AppKit、SwiftUI、Core Audio 和 ScreenCaptureKit，仅依赖系统框架。先退出其他正在运行的 LC Prompter 实例，避免占用相同的快捷键。

在只有 Xcode Command Line Tools 的 Apple 芯片 Mac 上，可以在仓库根目录运行以下命令。去掉 `--args --preview` 即可静默启动菜单栏应用。

```sh
./scripts/test-overlay.sh
./scripts/build-local.sh
open -g "build/Local/LC Prompter.app" --args --preview
```

测试会短暂显示浮窗并注册快捷键，在进程内分发测试事件，使用合成音频、模拟转写、模拟截图和本地响应。请在有图形桌面的 macOS 会话运行。

要用命令行工具构建优化版本并生成 v1.3 安装包和校验文件，请在仓库根目录运行以下命令。

```sh
./scripts/build-local.sh --release
mkdir -p dist
./scripts/package-dmg.sh "build/Local/LC Prompter.app" "dist/LC-Prompter-1.3-macOS-arm64.dmg"
(cd dist && shasum -a 256 LC-Prompter-1.3-macOS-arm64.dmg > SHA256SUMS.txt)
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
