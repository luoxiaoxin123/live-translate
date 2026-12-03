# 实时翻译（Live Translate）

> [!WARNING]
> ⚠️ **注意：谷歌接口 10 分钟连接限制** ⚠️
> Gemini Live API 的**每条 WebSocket 连接约 10 分钟就会被服务端断开**，这是**谷歌服务端的限制**（[官方文档](https://ai.google.dev/gemini-api/docs/live-api/session-management)），不是本应用的 bug。应用会自动处理：收到服务端的提前通知后**切换到新连接并续接同一会话**，切换期间采集的音频先缓存、连上后补发，字幕不会漏话——每隔约 10 分钟最多出现一次短暂延迟。

[English](README.md)

想在 Windows 电脑上使用？欢迎体验[实时翻译 Windows 版](https://github.com/luoxiaoxin123/live-translate-windows)。

基于 [Google Gemini Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate)（模型 `gemini-3.5-live-translate-preview`）的 **Android & HarmonyOS 7（API 26）实时字幕**应用；**本 fork 在 Android 端额外支持豆包同传、通义同传与通义对话**（见[本 fork 说明](#本-fork多服务商android)）。

App 可捕获**其它应用正在播放的声音**、**麦克风**或两者混合，推到 Live Translate 接口，并在屏幕上显示**可拖动的半透明悬浮字幕**。可选打开**译音**，与原片声音并行播放。停止后还可把本次原文/译文导出为 Markdown。

**HarmonyOS 7** 版本（位于 `harmony/` 目录）基于 **ArkUI** 原生开发，适配**手机、平板与二合一 / 电脑设备**，并接入 HarmonyOS 7 **沉浸光感**（`ImmersiveMaterial`）材质特性。

---

## 本 fork：多服务商（Android）

本项目 fork 自 [luoxiaoxin123/live-translate](https://github.com/luoxiaoxin123/live-translate)。**Android** 端保留原有 Google Gemini Live Translate，并新增三个服务商，可在 **设置 → 服务商** 切换：

| 服务商 | 模型 / 资源 | 输出 | 说明 |
|---|---|---|---|
| Google Gemini | `gemini-3.5-live-translate-preview` | 字幕 + 可选译音 | 原路径，未改动 |
| 火山豆包同传（Doubao AST 2.0） | 资源 ID `volc.service_type.10053`（无模型 ID） | 字幕 + 译音（16 kHz PCM） | 可选源语言；音色：复刻/女声/男声 |
| 通义同传（Qwen LiveTranslate） | `qwen3.8-livetranslate-flash-realtime` | 字幕 + 译音（24 kHz PCM） | 源语种自动识别；目标语种可选 |
| 通义对话（实验） | `qwen-audio-3.1-realtime-flash` / `plus` | 字幕 + 译音 | 通用语音对话模型，靠提示词翻译；质量可能较低 |

> `harmony/` 下的 **HarmonyOS** 版未改动，仍只支持 Google Gemini。

### 各服务商配置

- **Google Gemini**：端点/模型默认即可；填 Google AI Studio API Key。
- **豆包同传**：设置 → 服务商 → 豆包同传；API Key 填火山引擎（新版控制台）；端点固定 `wss://openspeech.bytedance.com/api/v4/ast/v2/translate`，资源 ID `volc.service_type.10053`；选源/目标语言与音色（复刻/女声/男声）；无模型 ID。
- **通义同传**：设置 → 服务商 → 通义同传；API Key 填百炼 DashScope Key；填 **WorkspaceId**（百炼业务空间 ID）；选目标语种；端点由 WorkspaceId 生成。
- **通义对话（实验）**：设置 → 服务商 → 通义对话(实验)；同一 DashScope Key + WorkspaceId；选模型 `flash`/`plus` 与目标语种；靠提示词“只翻译不回答”，属通用对话模型，质量/连续性可能不如通义同传。

---

## 功能

| 模块 | 说明 |
|------|------|
| **多端支持** | **Android 10+**（Jetpack Compose + MIUIX）与 **HarmonyOS 7 / API 26**（原生 ArkUI + `HdsTabs` + 沉浸光感，响应式适配 `phone` / `tablet` / `2in1`） |
| **字幕页** | 目标语言（会记住；源语言由接口自动检测）、声音来源、启动/停止、状态与预览 |
| **声音来源** | 媒体音 / 麦克风 / 媒体+麦克风（会记住；纯麦克风不弹内录授权） |
| **悬浮字幕** | 盖在其它 App 上（Android 使用 `WindowManager`；鸿蒙使用 `WindowType.TYPE_FLOAT` 并支持 HarmonyOS 7 **沉浸光感**玻璃底）；顶部控制条（拖动 + 锁定 + 关闭）显示 5 秒后自动收起，点按字幕可再次唤出；锁定后支持点击穿透，再点闭合的锁图标即可解锁；右下角小弧线缩放框体（不改字号） |
| **显示模式** | 仅译文，或双语（原文 + 译文，中间横线分隔）。若原声已是目标语言，悬浮窗自动收成一行 |
| **自动滚动** | 原文区 / 译文区各自滚动；Android **只有换行时才滚一行**避免抖动，鸿蒙平滑跟随最新行。展示时会按句末标点后处理换行，并设最小字数门槛，避免碎句连跳 |
| **音频采集** | Android：`MediaProjection` + `AudioPlaybackCapture` / `AudioRecord` → 16 kHz PCM<br>HarmonyOS：`AudioCapturer`（`SOURCE_TYPE_PLAYBACK_CAPTURE` + `requestPlaybackCaptureStart` / `SOURCE_TYPE_MIC`）→ 16 kHz PCM |
| **Live API** | WebSocket + `translationConfig`，对齐官方 Live Translate 文档。启用滑动窗口上下文压缩 + 会话续接自动重连，长会话可跨过服务端约 10 分钟的连接上限 |
| **译音** | 默认关闭；与原声并行、不暂停视频；音量最高可到 **200%**（数字增益） |
| **多 API Key** | 最多 10 个；固定使用一个 Key，报错（如失效、额度用完）后自动切换到下一个；连接测试会测完每一个 |
| **导出** | 停止后导出本次翻译为 Markdown（Android 保存到系统下载目录；鸿蒙通过系统 `DocumentViewPicker` 选择保存位置） |
| **设置** | 端点 / Key / 模型、连接测试、字号与背景透明度、鸿蒙沉浸光感开关、权限、关于与版本更新检查 |
| **语言** | 跟随系统：设备为中文 → App 中文；非中文 → App 英文 |

---

## 运行要求

### 使用 App

- **Android：** Android **10 及以上**（API 29，系统内录需要）
- **HarmonyOS：** HarmonyOS **7**（API **26**，支持手机 / 平板 / 二合一与电脑设备）
- 服务商 API Key：[Google AI Studio](https://aistudio.google.com/)（Gemini）、火山引擎（豆包）、阿里云百炼 / DashScope（通义）

### 从源码编译

**Android：**
- JDK **17+**（推荐 21）
- 工程要求的 Android SDK（`compileSdk` **37** 等）
- Android Studio 或命令行 Gradle

**HarmonyOS：**
- JDK **21**
- HarmonyOS SDK / Command Line Tools **26.0.0**（API **26**）
- DevEco Studio 或命令行 `hvigorw` + `ohpm`

---

## 安装与使用

### 1. 安装

- 有正式包时从 [GitHub Releases](../../releases) 下载安装：
  - **Android：** `LiveTranslate-<版本号>.apk`
  - **HarmonyOS：** `LiveTranslate-<版本号>-harmony.hap`（若 CI 未配置鸿蒙签名密钥，则发布 `LiveTranslate-<版本号>-harmony-unsigned.hap`）
- **Android 覆盖安装提示：** **v0.4.2 及更早**的版本每次构建签名都不同，无法覆盖安装；先卸载旧版再安装一次新版，之后的每个新版本都能直接覆盖安装
- **HarmonyOS 签名提示：** 未签名的 `.hap` 需先自签（通过 DevEco Studio 或 `hap-sign-tool`）才能安装到真机；若仓库已配置 `HARMONY_SIGNING_*` / `HARMONY_KEY_*` secrets，GitHub Actions 会自动签名并验签
- 也可在 GitHub Actions 的 Artifacts 中下载 debug 构建（`LiveTranslate-debug.apk` / `LiveTranslate-harmony-debug.hap`），或本地编译安装（见下方 [构建](#构建)）

### 2. 配置 API

> 豆包 / 通义请先看上方[本 fork 说明](#本-fork多服务商android)，在「设置 → 服务商」里切换。

1. 打开 App → **设置**
2. 填入一个或多个 **API Key**（最多 10 个；最后一行左侧 `+` 添加，非首行右侧 `−` 删除）
3. Gemini 默认一般不用改：
   - **端点：**  
     `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`
   - **模型：** `gemini-3.5-live-translate-preview`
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
- 设置里可调：字号、黑底透明度、双语开关、HarmonyOS 7 **沉浸光感**开关、重置外观  
- 可选打开 **播放译音**，音量可拉过 100% 以便压过原片外文声  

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
  live/         # Live Translate WebSocket 客户端与重连音频缓冲
  data/         # Preferences 设置 + AssetStoreKit 多 API Key 存储
  update/       # GitHub Release 更新检查
  util/         # 字幕缓冲、断行、Markdown 导出与多语言文案
```

本地若存在 `miuix/` 目录，仅作参考，**默认不参与构建**（已加入 `.gitignore`）。Android 端通过 **Maven Central** 依赖 MIUIX。

---

## 隐私

- API Key 仅保存在本机（Android 可用时走 `EncryptedSharedPreferences`；HarmonyOS 可用时走 `AssetStoreKit`，不可用时回退到私有 `Preferences`）  
- 音频只发往**你配置的端点**（默认 Google AI Studio Live API）  
- 本项目**没有**自建后端收集密钥或音频  
- 请勿提交 `local.properties`、密钥或签名文件（`.keystore`、`.jks`、`.p12`、`.cer`、`.p7b`）  

---

## 已知限制

- 部分 App / DRM 内容**禁止**被内录 → 媒体音模式下无声可译（可改用麦克风）  
- Live Translate 只接受**目标语言**，源语言由接口自动检测。已打开 `echoTargetLanguage`：原声已是目标语时（例如中文视频、目标也是中文）仍会出字幕，并自动收成一行
- 连续流字幕不好做句对句对齐，导出 MD 是「全文原文 + 全文译文」两段，不是逐句对照  
- 预览模型与配额可能变化；端点与模型 ID 可在设置中修改
- 本 fork 的豆包 / 通义服务商**仅 Android 端**支持；HarmonyOS 版仍只用 Gemini
- 豆包同传**没有模型 ID**（固定资源 ID）；通义同传需要百炼 **WorkspaceId**
- **通义对话（实验）**是通用语音对话模型，靠提示词翻译，并非专用同传；连续性与质量可能不如通义同传  

---

## 第三方

见 [NOTICE](NOTICE)。Android 端主要 UI 依赖：[MIUIX](https://github.com/compose-miuix-ui/miuix)（Apache-2.0）；HarmonyOS 端使用原生 ArkUI 与 `UIDesignKit`。

Live Translate 官方文档：  
https://ai.google.dev/gemini-api/docs/live-api/live-translate

---

## 许可

[Apache License 2.0](LICENSE)

---

## 致谢

- [Linux.do](https://linux.do)
