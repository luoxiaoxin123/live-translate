# Live Translate

> [!WARNING]
> ⚠️ **NOTE — Google's 10-minute connection limit** ⚠️
> The Gemini Live API terminates **every WebSocket connection after ~10 minutes**. This is a **Google server-side restriction** ([official docs](https://ai.google.dev/gemini-api/docs/live-api/session-management)), not a bug in this app. On advance notice from the server, the app automatically switches to a fresh connection, resumes the session, and replays audio buffered during the switch — at most a brief delay roughly every 10 minutes.

[中文文档](README.zh-CN.md)

A **real-time floating subtitle** app for **Android, HarmonyOS 7 (API 26), and Windows**, powered by [Google Gemini 4 Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate) (`gemini-4-live-translate`).

Captures **system/media playback**, **microphone**, or both, streams audio to the Live Translate API, and displays a **draggable, resizable, click-through lockable floating overlay**. Optional **translated speech** plays alongside the original audio. Completed sessions can be exported as Markdown.

---

## Features

| Area | Description |
|------|-------------|
| **Platforms** | **Android 10+** (Jetpack Compose + MIUIX), **HarmonyOS 7 / API 26** (ArkUI + `HdsTabs` + `ImmersiveMaterial`), **Windows 10 2004+ / 11** (.NET 10 + WinUI 3) |
| **Translation** | 78 target languages (source auto-detected); custom **prompt & glossary** with up to **20 saved one-tap presets** |
| **Audio source** | Media / microphone / media + mic (mic-only skips playback-capture permission) |
| **Floating overlay** | Always-on-top, auto-hiding top bar (move / lock / close), **click-through lock** with floating unlock button, corner resize handle (font size unchanged), **0%–100%** background opacity, optional **Immersive Glass** (HarmonyOS) |
| **Display modes** | Translation only or bilingual (collapses to one line when source matches target language) |
| **Auto-scroll** | Separate source / translation panes with sentence-based line breaks; scrolls per wrapped line (Android & Windows) or tracks the latest line (HarmonyOS) |
| **Audio capture** | Android: `MediaProjection` + `AudioPlaybackCapture` / `AudioRecord`<br>HarmonyOS: `AudioCapturer` (`SOURCE_TYPE_PLAYBACK_CAPTURE` / `SOURCE_TYPE_MIC`)<br>Windows: WASAPI process-exclude loopback (classic loopback fallback) / microphone |
| **Live API** | WebSocket (`translationConfig`, optional `systemInstruction` & `speechConfig`), sliding-window context compression, and session resumption across the ~10-minute connection cap |
| **Translated voice** | Off by default; plays in parallel without pausing media; volume up to **200%**. Defaults to instant speaker matching, or pick from Google's **2,000+ prebuilt voices** (24h cache + 30 offline studio voices) with cached audition via `gemini-4-live` |
| **Multiple API keys** | Up to 10 keys with automatic failover on error/quota exhaustion; connection test checks every key |
| **Export** | Markdown export after stopping (Downloads on Android & Windows; `DocumentViewPicker` on HarmonyOS) |
| **Language** | Follows system locale (Chinese / English) |

---

## Requirements

### Using the app

- **Android:** Android **10+** (API 29)
- **HarmonyOS:** HarmonyOS **7** (API 26, phone / tablet / 2-in-1 / PC)
- **Windows:** Windows **10 2004** (19041) or later, x64 (Windows 11 recommended; no .NET runtime install needed)
- A [Google AI Studio](https://aistudio.google.com/) API key

### Building from source

- **Android:** JDK 21 (17+), Android SDK (`compileSdk` **37.2**), Gradle
- **HarmonyOS:** JDK 21, HarmonyOS SDK / Command Line Tools **26.0.0** (API 26), `hvigorw` + `ohpm`
- **Windows:** [.NET 10 SDK](https://dotnet.microsoft.com/download); optional [Inno Setup 6](https://jrsoftware.org/isinfo.php) for installer packaging

---

## Install & use

### 1. Install

Download from [GitHub Releases](../../releases) (or debug artifacts from GitHub Actions):

- **Android:** `LiveTranslate-<version>.apk` *(builds `≤ v0.4.2` must be uninstalled once before upgrading)*
- **HarmonyOS:** `LiveTranslate-<version>-harmony.hap` *(unsigned `.hap` builds need self-signing before sideloading)*
- **Windows:** `LiveTranslate-<version>-Setup-x64.exe` (per-user installer) or `LiveTranslate-<version>-win-x64.zip` (portable)

### 2. Configure API

1. Open **Settings** and enter one or more **API keys** (up to 10).
2. Keep the default **Endpoint** (`wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`) and **Model** (`gemini-4-live-translate`), or point to a compatible endpoint.
3. Run **Save and test connection**.

### 3. Start subtitles

1. Open **Subtitles**, choose **Target language** and **Audio source**, then start.
2. Grant overlay, playback capture, or microphone permissions when prompted.
3. After stopping, use **Export this session as Markdown** to save the transcript.

### 4. Overlay & voice tips

- Drag the **top bar** to move, drag the **bottom-right arc** to resize, and click/tap the **lock icon** next to `×` to toggle click-through.
- Adjust font size, background opacity (**0%–100%**), bilingual display, and translated voice volume (**0%–200%**) live in **Settings**.
- Pick and audition fixed prebuilt voices under **Settings → Translated voice → Voice preset**.

---

## Prompt & glossary guide

Gemini Live Translate takes terminology, tone, and context as plain text in `systemInstruction` ([official guide](https://ai.google.dev/gemini-api/docs/live-api/live-translate#system-instructions)). Configure it from **Subtitles → Prompt & glossary** (max 2,000 chars, up to **20 saved presets** for one-tap switching).

- **Works best:** state the setting in one sentence, specify tone/register, quote exact terms (e.g. `Translate "deployment pipeline" as "部署流水线"` / `Keep untranslated: Cloud Run, Gemini`), and keep prompts concise.
- **Avoid:** conflicting target languages, formatting instructions (Markdown/JSON/timestamps), non-translation tasks (summarizing/Q&A).
- **Applies on start:** mid-session edits take effect next time you start captions.

**Tech keynote**
```text
Translating a technical keynote into Simplified Chinese. Use concise, natural phrasing suited for software engineers.
Glossary:
- Translate "deployment pipeline" as "部署流水线"
- Translate "latency" as "延迟"
- Keep untranslated: Cloud Run, Gemini, Kubernetes, WebSocket
```

**Team meeting**
```text
Translating an internal engineering meeting into English. Clear, professional, conversational tone; preserve direct address (you/we).
Glossary:
- Keep untranslated: Project Aurora, Atlas
- Translate "发版" as "release"
- Translate "埋点" as "telemetry event"
```

**Gaming / livestream**
```text
Translating a live gaming stream into Simplified Chinese. Casual, lively everyday wording matching gamer slang.
Glossary:
- Keep player handles and map names untranslated
- Translate "aggro" as "仇恨"
- Translate "nerf" as "削弱"
```

---

## Build

### Android

```bash
export JAVA_HOME="/path/to/jdk-21"
./gradlew :app:assembleDebug
# -> app/build/outputs/apk/debug/app-debug.apk
```

*(If `local.properties` is missing, add `sdk.dir=/path/to/Android/Sdk`.)*

### HarmonyOS

```bash
cd harmony
ohpm install --all
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
# -> harmony/entry/build/default/outputs/default/entry-default-unsigned.hap
```

*(Requires `DEVECO_SDK_HOME` pointing to your HarmonyOS API 26 SDK.)*

### Windows

```powershell
cd windows
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# Package installer + portable zip (requires Inno Setup 6)
pwsh -File tools\pack.ps1 -Version 0.5.0
```

---

## Project structure

```text
app/        # Android (Kotlin + Jetpack Compose + MIUIX)
harmony/    # HarmonyOS 7 (ArkTS + ArkUI + UIDesignKit)
windows/    # Windows (.NET 10 + WinUI 3)
  src/LiveTranslate.Core/    # Capture, Live/Voices/Preview clients, DPAPI keys, overlay lock policy
  src/LiveTranslate.App/     # WinUI 3 views, dialogs, overlay + unlock window, ViewModels
  tests/LiveTranslate.Tests/ # xUnit unit tests
  tools/                     # pack.ps1, setup.iss, portable launcher
```

---

## Privacy

- API keys stay on device (Android: `EncryptedSharedPreferences`; HarmonyOS: `AssetStoreKit` / private `Preferences`; Windows: DPAPI `CurrentUser` under `%LocalAppData%\LiveTranslate\`).
- Audio is sent only to your configured endpoint; there is no project backend.
- Never commit `local.properties`, secrets, or signing keys.

---

## Known limitations

- DRM-protected or restricted audio blocks playback capture (use microphone mode instead).
- Source language is auto-detected; `echoTargetLanguage` stays enabled so same-language audio still produces single-line captions.
- Continuous streams are not sentence-aligned; Markdown export outputs full source followed by full translation.
- Model availability and quotas depend on Google AI Studio; endpoint and model ID are editable in Settings.

---

## Third-party & License

See [NOTICE](NOTICE). Licensed under [Apache License 2.0](LICENSE).

- Android UI: [MIUIX](https://github.com/compose-miuix-ui/miuix) (Apache-2.0)
- HarmonyOS UI: ArkUI & `UIDesignKit`
- Windows UI: WinUI 3 (`WindowsAppSDK`), `WinUIEx`, `CommunityToolkit.Mvvm`, `NAudio`
- Acknowledgements: [Linux.do](https://linux.do)
