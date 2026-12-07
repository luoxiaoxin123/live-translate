# 实时翻译（Live Translate）

> [!WARNING]
> ⚠️ **注意：谷歌接口 10 分钟连接限制** ⚠️
> Gemini Live API 的**每条 WebSocket 连接约 10 分钟就会被服务端断开**，这是**谷歌服务端的限制**（[官方文档](https://ai.google.dev/gemini-api/docs/live-api/session-management)），不是本应用的 bug。收到服务端提前通知后，应用会自动切换到新连接续接同一会话，并补发切换期间缓存的音频——每隔约 10 分钟最多出现一次短暂延迟。

[English](README.md)

基于 [Google Gemini 4 Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate)（`gemini-4-live-translate`）的实时悬浮字幕应用，支持 **Android、HarmonyOS 7（API 26）与 Windows**。

可捕获**系统/媒体内放音频**、**麦克风**或两者混合，显示**可拖动、缩放、点击穿透锁定的悬浮字幕**，可选**译音**与原声并行播放，停止后可导出 Markdown。

---

## 功能

| 模块 | 说明 |
|------|------|
| **支持平台** | **Android 10+**（Jetpack Compose + MIUIX）、**HarmonyOS 7 / API 26**（ArkUI + `HdsTabs` + `ImmersiveMaterial`）、**Windows 10 2004+ / 11**（.NET 10 + WinUI 3） |
| **翻译与提示词** | 78 种目标语言（源语言自动检测）；纯文本**提示词 / 术语表**，支持保存最多 **20 个一键切换预设** |
| **声音来源** | 媒体音 / 麦克风 / 媒体 + 麦克风（纯麦克风不弹内录授权） |
| **悬浮字幕** | 跨应用置顶、自动收起顶部控制条（拖动 / 锁定 / 关闭）、**点击穿透锁定**与独立解锁按钮、右下角小弧线缩放（不改字号）、**0%–100%** 背景不透明度；HarmonyOS 支持**沉浸光感**玻璃底 |
| **显示模式** | 仅译文，或双语（原声与目标语相同时自动收成一行） |
| **自动滚动** | 原文 / 译文独立滚动并按句末标点换行；Android 与 Windows 仅在换行时滚动，HarmonyOS 平滑跟随最新行 |
| **音频采集** | Android：`MediaProjection` + `AudioPlaybackCapture` / `AudioRecord`<br>HarmonyOS：`AudioCapturer`（`SOURCE_TYPE_PLAYBACK_CAPTURE` / `SOURCE_TYPE_MIC`）<br>Windows：WASAPI 进程排除 loopback（不支持时回退经典 loopback）/ 麦克风 |
| **Live API** | WebSocket（`translationConfig`，可选 `systemInstruction` 与 `speechConfig`），启用滑动窗口压缩与会话续接，自动跨过约 10 分钟连接上限 |
| **译音** | 默认关闭；与原声并行、不暂停视频；音量最高 **200%**。默认即时复刻原声，也可从官方 **2,000+ 预设音色库**（24h 缓存 + 30 个离线精选）挑选固定音色，通过 `gemini-4-live` 试听并本地缓存 |
| **多 API Key** | 最多 10 个 Key，报错或额度耗尽时自动切换；连接测试逐个校验 |
| **导出** | 停止后导出 Markdown（Android / Windows 保存到下载目录；HarmonyOS 调用 `DocumentViewPicker`） |
| **界面语言** | 跟随系统（中文 / 英文） |

---

## 运行要求

### 使用

- **Android：** Android **10+**（API 29）
- **HarmonyOS：** HarmonyOS **7**（API 26，手机 / 平板 / 二合一 / 电脑）
- **Windows：** Windows **10 2004**（19041）及以上 x64（建议 Windows 11，无需单独安装 .NET）
- [Google AI Studio](https://aistudio.google.com/) API Key

### 编译

- **Android：** JDK 21（17+）、Android SDK（`compileSdk` **37.2**）、Gradle
- **HarmonyOS：** JDK 21、HarmonyOS SDK / Command Line Tools **26.0.0**（API 26）、`hvigorw` + `ohpm`
- **Windows：** [.NET 10 SDK](https://dotnet.microsoft.com/download)；如需打包安装程序需 [Inno Setup 6](https://jrsoftware.org/isinfo.php)

---

## 安装与使用

### 1. 安装

从 [GitHub Releases](../../releases) 下载（或从 GitHub Actions 下载 debug 构建）：

- **Android：** `LiveTranslate-<版本号>.apk` *（`v0.4.2` 及更早版本需先卸载再安装）*
- **HarmonyOS：** `LiveTranslate-<版本号>-harmony.hap` *（未签名包需自签后安装到真机）*
- **Windows：** `LiveTranslate-<版本号>-Setup-x64.exe`（免管理员安装版）或 `LiveTranslate-<版本号>-win-x64.zip`（便携版）

### 2. 配置 API

1. 打开 **设置**，填入一个或多个 **API Key**（最多 10 个）。
2. **端点**（`wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`）与 **模型**（`gemini-4-live-translate`）默认无需修改，也支持兼容端点。
3. 点击 **保存并测试连接**。

### 3. 启动字幕

1. 在 **字幕** 页选择 **目标语言** 与 **声音来源**，点击 **启动字幕**。
2. 按提示授予悬浮窗、音频内录或麦克风权限。
3. 停止后可点击 **导出本次翻译为 Markdown** 保存记录。

### 4. 悬浮窗与译音

- 拖 **顶部细横条** 移动，拖 **右下角弧线** 缩放，点 `×` 旁的 **小锁** 开启/解除点击穿透。
- 字号、背景不透明度（**0%–100%**）、双语开关与译音音量（**0%–200%**）在 **设置** 中实时生效。
- 在 **设置 → 译音 → 译音音色** 可筛选并试听固定预设音色。

---

## 提示词（术语表）编写指南

Gemini Live Translate 通过纯文本 `systemInstruction` 接收术语、语气与场景说明（[官方文档](https://ai.google.dev/gemini-api/docs/live-api/live-translate#system-instructions)）。在 **字幕 → 提示词 / 术语表** 中编辑（上限 2,000 字符，最多保存 **20 个预设** 一键切换）。

- **推荐写法：** 一句话交代场景、说明语气/敬称、给原词加引号写明译法（如 `将 "deployment pipeline" 译为“部署流水线”` / `保留原文不译：Cloud Run、Gemini`），保持精简。
- **避免：** 与目标语言冲突、要求 Markdown/JSON/时间戳等格式、下达总结或问答等非翻译任务。
- **生效时机：** 运行中修改或切换预设，将在下次启动字幕时生效。

**技术发布会 / 教程**
```text
当前正在翻译面向开发者的技术发布会，请译为简洁、自然的简体中文。
术语规则：
- 将 "deployment pipeline" 译为“部署流水线”
- 将 "latency" 译为“延迟”
- 保留原文不译：Cloud Run、Gemini、Kubernetes、WebSocket
```

**跨国会议**
```text
Translating an internal engineering meeting into English. Clear, professional, conversational tone; preserve direct address (you/we).
Glossary:
- Keep untranslated: Project Aurora, Atlas
- Translate "发版" as "release"
- Translate "埋点" as "telemetry event"
```

**游戏直播**
```text
当前是游戏直播实时翻译，使用轻松、地道的日常口语和常见游戏术语。
术语规则：
- 主播 ID、战队名和地图名保留原文不译
- 将 "aggro" 译为“仇恨”
- 将 "nerf" 译为“削弱”
```

---

## 构建

### Android

```bash
export JAVA_HOME="/path/to/jdk-21"
./gradlew :app:assembleDebug
# -> app/build/outputs/apk/debug/app-debug.apk
```

*（如缺少 `local.properties`，请补充 `sdk.dir=/path/to/Android/Sdk`。）*

### HarmonyOS

```bash
cd harmony
ohpm install --all
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
# -> harmony/entry/build/default/outputs/default/entry-default-unsigned.hap
```

*（需设置 `DEVECO_SDK_HOME` 指向 HarmonyOS API 26 SDK。）*

### Windows

```powershell
cd windows
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# 打包安装程序与便携 zip（需 Inno Setup 6）
pwsh -File tools\pack.ps1 -Version 0.5.0
```

---

## 项目结构

```text
app/        # Android（Kotlin + Jetpack Compose + MIUIX）
harmony/    # HarmonyOS 7（ArkTS + ArkUI + UIDesignKit）
windows/    # Windows（.NET 10 + WinUI 3）
  src/LiveTranslate.Core/    # 音频采集、Live/音色库/试听客户端、DPAPI 密钥、锁定定位
  src/LiveTranslate.App/     # WinUI 3 页面、弹窗、悬浮窗与解锁小窗、ViewModel
  tests/LiveTranslate.Tests/ # xUnit 单元测试
  tools/                     # pack.ps1、setup.iss、便携启动器
```

---

## 隐私

- API Key 仅保存在本机（Android：`EncryptedSharedPreferences`；HarmonyOS：`AssetStoreKit` / 私有 `Preferences`；Windows：DPAPI `CurrentUser`，位于 `%LocalAppData%\LiveTranslate\`）。
- 音频仅发送至你配置的端点，无自建后端。
- 请勿提交 `local.properties`、密钥或签名文件。

---

## 已知限制

- 受 DRM 保护或限制内录的音频无法捕获（可改用麦克风模式）。
- 源语言由模型自动检测；已开启 `echoTargetLanguage`，原声已是目标语时仍会显示单行字幕。
- 连续流不作句对句对齐，导出的 Markdown 为全文原文与全文译文两段。
- 模型与配额以 Google AI Studio 为准，端点与模型 ID 可在设置中调整。

---

## 第三方与许可

见 [NOTICE](NOTICE)，基于 [Apache License 2.0](LICENSE) 开源。

- Android UI：[MIUIX](https://github.com/compose-miuix-ui/miuix)（Apache-2.0）
- HarmonyOS UI：ArkUI 与 `UIDesignKit`
- Windows UI：WinUI 3（`WindowsAppSDK`）、`WinUIEx`、`CommunityToolkit.Mvvm`、`NAudio`
- 致谢：[Linux.do](https://linux.do)
