# 实时翻译（Live Translate）

> [!WARNING]
> ⚠️ **注意：谷歌接口 10 分钟连接限制** ⚠️
> Gemini Live API 的**每条 WebSocket 连接约 10 分钟就会被服务端断开**，这是**谷歌服务端的限制**（[官方文档](https://ai.google.dev/gemini-api/docs/live-api/session-management)），不是本应用的 bug。应用会自动处理：收到服务端的提前通知后**切换到新连接并续接同一会话**，切换期间采集的音频先缓存、连上后补发，字幕不会漏话——每隔约 10 分钟最多出现一次短暂延迟。

[English](README.md)

基于 [Google Gemini 4 Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate)（`gemini-4-live-translate`）的 **Android、HarmonyOS 7（API 26）与 Windows 三端统一仓库**实时字幕应用。

应用可捕获**其它应用正在播放的声音 / 电脑系统音频**、**麦克风**或两者混合，推到 Live Translate 接口，并在屏幕上显示**可拖动、缩放、点击穿透锁定的悬浮字幕**。可选打开**译音**，与原片声音并行播放。停止后还可把本次原文/译文导出为 Markdown。

各端均严格采用各自平台的原生 UI 框架与系统设计规范：
- **Android**（`app/`）：Kotlin + Jetpack Compose + **MIUIX**
- **HarmonyOS 7**（`harmony/`）：ArkTS + 原生 **ArkUI**（`HdsTabs`、`ImmersiveMaterial` 沉浸光感玻璃，响应式适配手机、平板与二合一 / 电脑）
- **Windows**（`windows/`）：.NET 10 + **WinUI 3**（Fluent 2；原独立仓库 `luoxiaoxin123/live-translate-windows` 已保留完整提交历史合入本仓库）

---

## 功能

| 模块 | 说明 |
|------|------|
| **多端支持** | **Android 10+**（Jetpack Compose + MIUIX）、**HarmonyOS 7 / API 26**（原生 ArkUI + `HdsTabs` + 沉浸光感）与 **Windows 10 2004+ / 11**（.NET 10 + WinUI 3） |
| **字幕页** | 目标语言（官方 78 种语言；源语言自动检测；自动记忆）、纯文本**提示词 / 术语表**与**最多 20 个一键切换预设**（三端全支持）、声音来源、启动/停止、状态与预览 |
| **声音来源** | 媒体音 / 麦克风 / 媒体+麦克风（会记住；纯麦克风不弹内录授权） |
| **悬浮字幕** | 三端均支持跨应用置顶（Android `WindowManager`；鸿蒙 `WindowType.TYPE_FLOAT` + 可选**沉浸光感**玻璃底；Windows 无边框不抢焦点 WinUI 3 窗）；自动收起顶部控制条（拖动 + 锁定 + 关闭）；三端均支持**点击穿透锁定**与独立解锁小锁按钮；右下角小弧线缩放框体（不改字号）；背景不透明度支持 **0%–100%** |
| **显示模式** | 仅译文，或双语（原文 + 译文，中间横线分隔）。若原声已是目标语言，悬浮窗自动收成一行 |
| **自动滚动** | 原文区 / 译文区各自滚动；Android 与 Windows **只有换行时才滚一行**避免抖动，鸿蒙平滑跟随最新行。展示时会按句末标点后处理换行，避免碎句连跳 |
| **音频采集** | Android：`MediaProjection` + `AudioPlaybackCapture` / `AudioRecord` → 16 kHz PCM<br>HarmonyOS：`AudioCapturer`（`SOURCE_TYPE_PLAYBACK_CAPTURE` / `SOURCE_TYPE_MIC`）→ 16 kHz PCM<br>Windows：WASAPI **进程排除 loopback**（自动排除本应用译音，不支持时回退经典 loopback）/ 麦克风 → 16 kHz PCM |
| **Live API** | `gemini-4-live-translate` WebSocket + `translationConfig` + 可选 `systemInstruction` 与 `speechConfig`。启用滑动窗口上下文压缩 + 会话续接自动重连，跨过服务端约 10 分钟连接上限 |
| **译音** | 默认关闭；与原声并行、不暂停视频；音量最高 **200%**（数字增益）。三端均支持默认即时复刻原说话人音色，或从官方 **2,000+ 预设音色库**（`GET /v1beta/voices?type=prebuilt`，24h 本地缓存 + 30 个精选离线音色）筛选固定音色，并通过 `gemini-4-live` 现场试听与本地缓存 |
| **多 API Key** | 最多 10 个；固定使用一个 Key，报错（如失效、额度用完）后自动切换到下一个；连接测试会测完每一个 |
| **导出** | 停止后导出本次翻译为 Markdown（Android 与 Windows 保存到系统下载目录；鸿蒙通过系统 `DocumentViewPicker` 选择保存位置） |
| **设置** | 端点 / Key / 模型、连接测试、字号与背景不透明度（**0%–100%**）、鸿蒙沉浸光感开关、译音音色库与试听、权限、关于与版本更新检查 |
| **语言** | 跟随系统：设备为中文 → App 中文；非中文 → App 英文 |

---

## 运行要求

### 使用 App

- **Android：** Android **10 及以上**（API 29，系统内录需要）
- **HarmonyOS：** HarmonyOS **7**（API **26**，支持手机 / 平板 / 二合一与电脑设备）
- **Windows：** Windows **10 2004**（19041）及以上（x64，建议 Windows 11；发行包内置运行时，无需单独安装 .NET）
- [Google AI Studio](https://aistudio.google.com/) 的 API Key

### 从源码编译

**Android：**
- JDK **17+**（推荐 21）
- 工程要求的 Android SDK（`compileSdk` **37.2** 等）
- Android Studio 或命令行 Gradle

**HarmonyOS：**
- JDK **21**
- HarmonyOS SDK / Command Line Tools **26.0.0**（API **26**）
- DevEco Studio 或命令行 `hvigorw` + `ohpm`

**Windows：**
- [.NET 10 SDK](https://dotnet.microsoft.com/download)（无需 Visual Studio）
- 如需打包安装程序：[Inno Setup 6](https://jrsoftware.org/isinfo.php)（`winget install JRSoftware.InnoSetup`）

---

## 安装与使用

### 1. 安装

- 有正式包时从 [GitHub Releases](../../releases) 下载安装：
  - **Android：** `LiveTranslate-<版本号>.apk`
  - **HarmonyOS：** `LiveTranslate-<版本号>-harmony.hap`（若 CI 未配置鸿蒙签名密钥，则发布 `LiveTranslate-<版本号>-harmony-unsigned.hap`）
  - **Windows：** `LiveTranslate-<版本号>-Setup-x64.exe`（当前用户安装版，无需管理员权限）或 `LiveTranslate-<版本号>-win-x64.zip`（免安装便携版）
- **Android 覆盖安装提示：** **v0.4.2 及更早**的版本每次构建签名都不同，无法覆盖安装；先卸载旧版再安装一次新版，之后的每个新版本都能直接覆盖安装
- **Windows 迁移提示：** 从原独立仓库 `live-translate-windows`（`v0.2.3` 及更早版本）升级的用户可直接覆盖安装，`%LocalAppData%\LiveTranslate\` 下的设置与 DPAPI 加密 API Key 会完整保留，且 `gemini-3.5-live-translate-preview` 会自动一次性迁移至 `gemini-4-live-translate`
- **HarmonyOS 签名提示：** 未签名的 `.hap` 需先自签（通过 DevEco Studio 或 `hap-sign-tool`）才能安装到真机；若仓库已配置 `HARMONY_SIGNING_*` / `HARMONY_KEY_*` secrets，GitHub Actions 会自动签名并验签
- 也可在 GitHub Actions 的 Artifacts 中下载 debug 构建（`LiveTranslate-debug.apk` / `LiveTranslate-harmony-debug.hap` / `LiveTranslate-windows-debug`），或本地编译安装（见下方 [构建](#构建)）

### 2. 配置 API

1. 打开 App → **设置**
2. 填入一个或多个 **API Key**（最多 10 个；最后一行左侧 `+` 添加，非首行右侧 `−` 删除）
3. 默认一般不用改：
   - **端点：**  
     `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`
   - **模型：** 三端默认均为 `gemini-4-live-translate`（老版本 `gemini-3.5-live-translate-preview` 会自动一次性迁移，自定义模型 ID 不受影响）
4. 点 **保存并测试连接**（会逐个测试已填写的 Key）

### 3. 启动字幕

1. 打开 **字幕** 页  
2. 选择 **目标语言**（源语言由接口自动检测）  
3. 选择 **声音来源**（媒体音 / 麦克风 / 两者）  
4. 点 **启动字幕**  
5. 按提示授权：
   - **悬浮窗 / 显示在其他应用上层**
   - 选了媒体音时：**录屏 / 系统音频内录**授权  
   - 选了麦克风时：**麦克风** 权限  
6. 播放外文媒体或对着麦说话，悬浮窗中会出现译文  

停止后若有内容，可在字幕页 **导出本次翻译为 Markdown**（Android 保存到下载目录，文件名类似 `7月15日-14:30-翻译结果.md`；鸿蒙调用系统文件选择器保存）。

### 4. 悬浮窗小技巧

- 拖顶部 **细横条** 移动位置  
- 点 `×` 左侧的 **小锁图标** 锁定悬浮窗并开启点击穿透；再点闭合的小锁即可解锁  
- 拖右下角 **把手** 改宽高（字号不变）  
- 设置里可调：字号、背景不透明度（**0%–100%**）、双语开关、HarmonyOS 7 **沉浸光感**开关、重置外观  
- 可选打开 **播放译音**，音量可拉过 100% 以便压过原片外文声  
- 三端均可在 **设置 → 译音 → 译音音色** 中从默认“跟随原声”切换为任意官方 `prebuilt` 固定音色，并直接点击试听  

---

## 提示词（术语表）编写指南

> Android、HarmonyOS 7 与 Windows 三端均已在 **字幕** 页支持自定义翻译提示词（`setup.systemInstruction`）以及**多场景预设**保存与一键切换。

Google Gemini Live Translate 的 `translationConfig` **没有**独立的键值对术语表字段，官方要求将术语对照、语气和场景上下文直接以纯文本写在 `systemInstruction` 中（[官方文档](https://ai.google.dev/gemini-api/docs/live-api/live-translate#system-instructions)）。

### 怎么写效果更好

1. **先用一句话交代场景和听众** —— 例如技术发布会、团队周会、游戏直播、日常 Vlog，帮助模型准确区分代词与行业词义。
2. **明确语气与敬称** —— 正式书面 / 自然口语、是否使用敬语（如中文「您 / 你」、日语「です・ます / 口语」、西语「usted / tú」）。
3. **术语对照给原词加引号** —— 用短列表写清楚精确译法，并单独列出保留原文不译的品牌/人名：
   - `将 "deployment pipeline" 译为“部署流水线”`
   - `以下名称保留原文不译：Cloud Run、Gemini、Kubernetes`
4. **尽量精简** —— 控制在几句话或十来条高频词内效果最好（应用上限 2,000 字符）。`gemini-4-live-translate` 输入窗口为 16,384 tokens，提示词过长会挤占音频上下文。

### 避免这样写

- **不要与「目标语言」冲突** —— 提示词要求输出的语言必须与主页所选目标语言一致。
- **不要写排版/格式指令** —— 不要要求输出 Markdown、JSON、时间戳或 `[说话人1]` 之类的括号标签；Live Translate 以语音同传为主，格式指令会被忽略甚至降低翻译质量。
- **不要下达非翻译任务** —— 不要让它“顺便总结要点”“回答问题”或“解释背景”。
- **注意生效时机** —— 接口只允许在会话初始 `setup` 时传入提示词，**运行中修改或切换预设会在下次启动字幕时生效**。

### 可直接套用的模板

**技术发布会 / 教程**
```text
当前正在翻译一场面向开发者的技术发布会，请译为简洁、自然的简体中文。
术语规则：
- 将 "deployment pipeline" 译为“部署流水线”
- 将 "latency" 译为“延迟”
- 将 "grounding" 译为“联网检索增强”
- 以下产品与专有名词保留原文不译：Cloud Run、Gemini、Vertex AI、Kubernetes、WebSocket
```

**跨国会议 / 语音沟通**
```text
Translating an internal product & engineering meeting into English. Use a clear, professional, conversational tone and preserve direct address (you/we).
Glossary:
- Keep names untranslated: Project Aurora, Atlas, XiaoXin
- Translate "发版" as "release"
- Translate "埋点" as "telemetry event"
```

**游戏直播 / 休闲视频**
```text
当前是游戏直播实时翻译，请使用轻松、地道的日常口语和常见游戏术语，不要生硬直译。
术语规则：
- 主播 ID、战队名和地图名保留原文不译
- 将 "aggro" 译为“仇恨”
- 将 "nerf" 译为“削弱”
```

**影视剧 / 动漫**
```text
当前是日语动漫对话翻译，请保持自然流畅的口语风格，保留角色语气差异。
角色与专有名词：
- 角色名保持统一译法，不要中途变动
- 招式名与地名按常见译法处理
```

### 保存与一键切换预设

1. 在 **字幕** 页点击 **提示词 / 术语表**，输入或粘贴提示词。
2. 点击 **存为预设**，填写简短的场景名（最多保存 **20 个预设**；使用已有名称保存会自动覆盖更新）。
3. 保存后，**字幕** 页的「提示词 / 术语表」卡片下方会出现横向预设标签——遇到对应场景**点一下即可切换**（点 **不使用** 可临时关闭提示词）。

---

## 构建

### Android

```bash
# Windows Git Bash 示例：指定 JDK
export JAVA_HOME="/c/Program Files/Eclipse Adoptium/jdk-21.0.11.10-hotspot"

# 若没有 local.properties，需配置 SDK 路径，例如：
# sdk.dir=C:/Users/你的用户名/AppData/Local/Android/Sdk

./gradlew :app:assembleDebug
```

产物路径：

```text
app/build/outputs/apk/debug/app-debug.apk
```

也可在 Android Studio 中打开**仓库根目录** → Sync → Run。

> 若工程路径含中文等非 ASCII 字符，项目已设置 `android.overridePathCheck=true`。

### HarmonyOS

```bash
# 确保 DEVECO_SDK_HOME 指向 HarmonyOS SDK（API 26），且 hvigorw / ohpm 已加入 PATH
cd harmony
ohpm install --all
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

产物路径：

```text
harmony/entry/build/default/outputs/default/entry-default-unsigned.hap
```

也可在 DevEco Studio 中直接打开 **`harmony/`** 目录 → Sync → 配置真机自动签名后 Run。

### Windows

```powershell
cd windows
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64

# 运行
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# 打包安装程序与便携 zip（需要 Inno Setup 6）
pwsh -File tools\pack.ps1 -Version 0.5.0
```

---

## 项目结构

```text
app/src/main/java/com/livetranslate/app/       # Android（Kotlin + Jetpack Compose + MIUIX）
  ui/           # 字幕页、设置页、主题（MIUIX）
  service/      # 前台会话服务
  overlay/      # 悬浮字幕窗
  audio/        # 媒体内录 / 麦克风 / 混音 + 译音播放
  live/         # Live Translate WebSocket 客户端
  data/         # DataStore 设置 + 多 API Key 存储
  update/       # GitHub Release 更新检查
  util/         # 字幕缓冲、会话 Markdown 导出等

harmony/entry/src/main/ets/                    # HarmonyOS 7（ArkTS + 原生 ArkUI）
  pages/        # 主入口（HdsTabs）、悬浮字幕页与解锁图标页
  views/        # 字幕页与设置页（响应式布局 + 沉浸光感）
  service/      # 会话管理与后台长时任务保活
  overlay/      # 全局悬浮窗（TYPE_FLOAT）控制与共享状态
  audio/        # 系统音频内录、麦克风、重采样、混音与译音播放
  live/         # Live Translate WS 客户端、音色库与 gemini-4-live 试听播放器
  data/         # Preferences 设置、PromptPreset 与 AssetStoreKit 多 API Key 存储
  update/       # GitHub Release 更新检查
  util/         # 字幕缓冲、断行、Markdown 导出与多语言文案

windows/                                       # Windows（.NET 10 + WinUI 3）
  src/LiveTranslate.Core/    # 无 UI 业务逻辑：WASAPI 内录、Live/音色库/试听客户端、DPAPI 密钥、锁定定位
  src/LiveTranslate.App/     # WinUI 3 页面、提示词/音色弹窗、点击穿透悬浮窗与解锁小窗、ViewModel
  tests/LiveTranslate.Tests/ # xUnit 单元测试
  tools/                     # pack.ps1、Inno Setup 脚本（setup.iss）、便携启动器
```

本地若存在 `miuix/` 目录，仅作参考，**默认不参与构建**（已加入 `.gitignore`）。Android 端通过 **Maven Central** 依赖 MIUIX。

---

## 隐私

- API Key 仅保存在本机（Android 可用时走 `EncryptedSharedPreferences`；HarmonyOS 可用时走 `AssetStoreKit`，不可用时回退到私有 `Preferences`；Windows 使用 DPAPI `CurrentUser` 加密存储在 `%LocalAppData%\LiveTranslate\`）  
- 音频只发往**你配置的端点**（默认 Google AI Studio Live API）  
- 本项目**没有**自建后端收集密钥或音频  
- 请勿提交 `local.properties`、密钥或签名文件（`.keystore`、`.jks`、`.p12`、`.cer`、`.p7b`）  

---

## 已知限制

- 部分 App / DRM 内容**禁止**被内录 → 媒体音模式下无声可译（可改用麦克风）  
- Live Translate 只接受**目标语言**，源语言由接口自动检测。已打开 `echoTargetLanguage`：原声已是目标语时（例如中文视频、目标也是中文）仍会出字幕，并自动收成一行
- 连续流字幕不好做句对句对齐，导出 MD 是「全文原文 + 全文译文」两段，不是逐句对照  
- 预览模型与配额可能变化；端点与模型 ID 可在设置中修改  

---

## 第三方

见 [NOTICE](NOTICE)。Android UI：[MIUIX](https://github.com/compose-miuix-ui/miuix)（Apache-2.0）；HarmonyOS UI：原生 ArkUI 与 `UIDesignKit`；Windows UI：WinUI 3（`WindowsAppSDK`）、`WinUIEx`、`CommunityToolkit.Mvvm` 与 `NAudio`。

Live Translate 官方文档：  
https://ai.google.dev/gemini-api/docs/live-api/live-translate

---

## 许可

[Apache License 2.0](LICENSE)

---

## 致谢

- [Linux.do](https://linux.do)
