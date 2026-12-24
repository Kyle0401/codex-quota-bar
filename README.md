# Codex Quota Bar · Codex 余量

在 Mac 上随时看 Codex 的 **5 小时和每周剩余额度**。聊天时，两个百分比显示在窗口底部。单击浮条就能看到各自的重置时间。切到其他应用后，菜单栏的双环依然可见。

**[下载 v1.2.1 · Apple 芯片 Mac](https://github.com/Kyle0401/codex-quota-bar/releases/download/v1.2.1/Codex-Quota-Bar-v1.2.1-macOS-arm64.zip)** · [发布说明](https://github.com/Kyle0401/codex-quota-bar/releases/tag/v1.2.1) · [从源码构建](#从源码构建) · [常见问题](#常见问题)

![左边是浮条展开的两项重置时间，右边是菜单栏中的额度详情面板](docs/preview.png)

*界面预览使用模拟数据。图中的 68% 和 41% 分别表示两个周期还剩多少额度。*

## v1.2.1 更新

- **切回 ChatGPT 时恢复浮条。** 即使 macOS 漏发了前台切换通知，应用也会定期复查前台状态。切换全屏空间后，还会检查浮条是否真的出现在屏幕上。
- **避免拖动卡住。** 拖动途中切换桌面，即使系统漏掉了松开鼠标的事件，浮条也能退出拖动状态。
- **支持命令行管理登录项。** 新增 `--login-status` 和 `--enable-login`。首次安装仍默认关闭登录自启，可在右键菜单中开启。

## 安装与升级

需要 **macOS 14 或更高版本**，以及已用 ChatGPT 账号登录的 Codex。应用会查找独立安装的 Codex CLI 和桌面客户端内置的 CLI，无需在浮条中输入 API Key。

1. 下载 [v1.2.1 安装包](https://github.com/Kyle0401/codex-quota-bar/releases/download/v1.2.1/Codex-Quota-Bar-v1.2.1-macOS-arm64.zip)，适用于 Apple 芯片 Mac。
2. 解压，将 **Codex 余量.app** 拖入「应用程序」并打开。**从旧版升级**时，先右键点击菜单栏双环并退出，再用新版替换原位置的应用，只保留一份。
3. 菜单栏出现双环后，将 ChatGPT 桌面应用切到前台，即可看到浮条。只用 Codex CLI 时，可以通过菜单栏查看额度。

预编译包使用本地签名，未经 Apple 公证。若 macOS 提示无法验证开发者，请先确认下载来源，参考 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)，或选择从源码构建。

如需校验下载文件，将 [SHA256SUMS.txt](https://github.com/Kyle0401/codex-quota-bar/releases/download/v1.2.1/SHA256SUMS.txt) 和 ZIP 放在同一目录中，在该目录运行 `shasum -a 256 -c SHA256SUMS.txt`。

## 日常操作

| 操作 | 功能 |
| --- | --- |
| 单击浮条 | 展开两项重置日期、时分秒和倒计时。再点一次收起 |
| 按住浮条直接拖动 | 调整位置，重启后会记住 |
| 按住 ⌥ Option | 暂时让浮条变淡，点击下方控件 |
| 右键点浮条或菜单栏图标 | 恢复浮条位置、选择刷新间隔、调整显示方式或退出 |
| 单击菜单栏双环 | 查看进度条、上次更新时间和手动刷新按钮 |

**菜单栏**默认仅显示双环，外环对应 5 小时，内环对应每周。想一直看数字，可以从「菜单栏显示」选择两项并排、双行紧凑或仅看一个周期。

**额度提醒**会随剩余量变色。剩余 20% 及以下时为橙色，10% 及以下时为红色。重置时间按 Mac 当前时区显示，两个周期独立计算。

## 登录自启

右键点击浮条或菜单栏双环，勾选 **登录时打开**。下次登录 Mac 时，应用会启动并显示菜单栏图标。浮条只在 ChatGPT 桌面应用位于前台时出现。取消勾选即可关闭自启。

也可以在终端中查询或开启自启。以下命令优先查找个人的「应用程序」目录，再查找系统的「应用程序」目录。

```sh
app="$HOME/Applications/Codex 余量.app"
[ -d "$app" ] || app="/Applications/Codex 余量.app"
"$app/Contents/MacOS/QuotaBar" --login-status
```

如需开启，在同一终端中运行 `"$app/Contents/MacOS/QuotaBar" --enable-login`。返回 `enabled` 表示已开启。若返回 `requiresApproval`，请前往「系统设置 → 通用 → 登录项与扩展」核对授权。

## 账号、刷新与隐私

- **跟随本机登录。** 在本机 Codex 切换账号后，应用会在检测到登录变化时清空旧读数并重新查询。只在浏览器中切换账号，可能不会改变本机 Codex 的登录。点击「用量详情」打开的网页使用浏览器当前账号。
- **默认每 30 秒刷新。** 也可选择 1、3 或 5 分钟。收到额度更新通知、到达重置时间或 Mac 唤醒时，应用也会更新。网络异常时会标出警告，并逐步延长重试间隔。
- **只查询额度。** 应用通过标准输入输出调用本机 [Codex App Server](https://learn.chatgpt.com/docs/app-server) 的 `account/rateLimits/read`，使用 `codex` 分类下的 300 分钟和 10080 分钟窗口。它不发起模型对话，不购买额度，也不执行额度重置。
- **凭据由 Codex 管理。** 网络查询和[登录凭据](https://learn.chatgpt.com/docs/auth)由 Codex CLI 处理。浮条本身只监听登录文件的变化和元数据，不读取文件内容，不保存账号 ID、登录令牌或用量历史。
- **独立窗口。** 浮条按桌面窗口的位置和大小定位，不读取聊天内容，不录屏，也不修改 ChatGPT 客户端。它无法区分聊天页和设置页。

## 从源码构建

安装 Xcode 或 Xcode 命令行工具，确保可用 Swift 编译器和 macOS SDK。项目使用 AppKit、SwiftUI 和 ServiceManagement，无第三方依赖。

```sh
git clone https://github.com/Kyle0401/codex-quota-bar.git
cd codex-quota-bar
./test.sh
./build.sh
open "build/Codex 余量.app"
```

构建脚本按当前 Mac 的芯片架构编译，并为应用做本地签名。默认输出目录为 `build/`。如果已有同名应用，脚本会保留原文件。可改用 `./build.sh "$PWD/build-new"` 指定另一目录。

`./test.sh` 使用临时模拟数据，覆盖切号、旧请求延迟返回、额度缺失、重置边界、窗口定位与点击拖动。可选的 `./test.sh --live` 会额外使用当前登录跑两次真实查询，耗时约半分钟，终端中会显示剩余百分比。

## 常见问题

**为什么某一项显示「—」？**

对应周期尚未返回、当前账号没有这项额度，或刚到重置时间。应用会等下一次有效读数，不会把未知额度显示成 0% 或 100%。

**能看到菜单栏图标，为什么看不到浮条？**

确认右键菜单已开启「显示窗口底部浮条」，并将 ChatGPT 桌面应用切到前台。浮条当前匹配的应用标识是 `com.openai.codex`。移动过浮条时，可试试「恢复浮条位置」。

**切换账号后读数和网页不同怎么办？**

确认 Codex 和网页登录的是同一账号、同一工作区。点击菜单栏双环，再点刷新按钮，应用会重新连接本机 Codex。若已安装独立 CLI，可以用 `codex login status` 检查登录状态。

**如何卸载？**

如果开启过「登录时打开」，先在菜单中取消勾选。退出应用后，将 `Codex 余量.app` 移到废纸篓即可。

---

这是独立开发的 macOS 工具，与 OpenAI 无隶属关系。
