# Live Translate

> [!WARNING]
> ⚠️ **NOTE — Google's 10-minute connection limit** ⚠️
> The Gemini Live API terminates **every WebSocket connection after ~10 minutes**. This is a **Google server-side restriction** ([official docs](https://ai.google.dev/gemini-api/docs/live-api/session-management)), not a bug in this app. The app handles it automatically: on the server's advance notice it **switches to a fresh connection and resumes the same session**, buffering the audio captured during the switch and replaying it afterwards, so captions continue without lost speech — at most a short delay roughly every 10 minutes.

[中文文档](README.zh-CN.md)

**Android, HarmonyOS 7 (API 26) & Windows** unified monorepo for **real-time subtitles** powered by [Google Gemini 4 Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate) (`gemini-4-live-translate`).

The app can capture **other apps' playback / PC system audio**, the **microphone**, or both, send audio to the Live Translate API, and show a **draggable, resizable, click-through lockable floating overlay**. Optional **translated speech** can play in parallel with the original audio. After you stop a session, you can export the source and translation as Markdown.

Each platform is built strictly with its own native UI toolkit and system design language:
- **Android** (`app/`): Kotlin + Jetpack Compose + **MIUIX**
- **HarmonyOS 7** (`harmony/`): ArkTS + native **ArkUI** (`HdsTabs`, `ImmersiveMaterial` frosted glass, adaptive layout for phones, tablets, and 2-in-1 / PC devices)
- **Windows** (`windows/`): .NET 10 + **WinUI 3** (Fluent 2; formerly maintained at `luoxiaoxin123/live-translate-windows`, now merged here with full git history)

---

## Features

| Area | Description |
|------|-------------|
| **Platforms** | **Android 10+** (Jetpack Compose + MIUIX), **HarmonyOS 7 / API 26** (native ArkUI + `HdsTabs` + `ImmersiveMaterial`), and **Windows 10 2004+ / 11** (.NET 10 + WinUI 3) |
| **Subtitles tab** | Target language (78 official languages; source is auto-detected; remembered), plain-text **prompt & glossary** with **up to 20 one-tap saved presets** on all 3 platforms, audio source, start / stop, status and preview |
| **Audio source** | Media / microphone / media+mic (remembered; mic-only skips playback-capture permission) |
| **Floating overlay** | Over other apps on all 3 platforms (`WindowManager` on Android; `WindowType.TYPE_FLOAT` + optional HarmonyOS 7 **Immersive Glass**; borderless always-on-top no-activate WinUI 3 window on Windows); auto-hiding top control strip (move + lock + close); **click-through lock** with companion unlock padlock button on all 3 platforms; corner arc handle resizes the box (font size unchanged); **0%–100%** background opacity |
| **Display modes** | Translation only, or bilingual (source + translation with a divider). If the audio is already in the target language, the overlay collapses to a single line |
| **Auto-scroll** | Separate panes for source / translation; **scrolls one line only when a line wraps** (Android & Windows) / smoothly tracks the latest lines (HarmonyOS). Display text is split after sentence-ending punctuation once a line is long enough |
| **Audio capture** | Android: `MediaProjection` + `AudioPlaybackCapture` / `AudioRecord` → 16 kHz PCM<br>HarmonyOS: `AudioCapturer` (`SOURCE_TYPE_PLAYBACK_CAPTURE` / `SOURCE_TYPE_MIC`) → 16 kHz PCM<br>Windows: WASAPI **process-exclude loopback** (auto-excludes app's own voice; falls back to classic loopback) / microphone → 16 kHz PCM |
| **Live API** | `gemini-4-live-translate` WebSocket + `translationConfig` + optional `systemInstruction` & `speechConfig`. Sliding-window context compression + session resumption with auto-reconnect across Google's ~10-minute connection cap |
| **Translated voice** | Off by default; plays in parallel without pausing video; volume up to **200%** (digital gain). All 3 platforms support default instant speaker matching or picking from Google's **2,000+ prebuilt voice library** (`GET /v1beta/voices?type=prebuilt`, 24h cache + 30 featured studio voices offline) with on-demand cached audition via `gemini-4-live` |
| **Multiple API keys** | Up to 10 keys; one key is used until it fails (e.g. invalid or out of quota), then the next takes over; connection test checks every key |
| **Export** | After stop, export this session as Markdown (Android & Windows: saved to Downloads; HarmonyOS: saved via system `DocumentViewPicker`) |
| **Settings** | Endpoint / keys / model, connection test, font size, background opacity (**0%–100%**), HarmonyOS immersive glass toggle, voice preset picker & preview, permissions, about & update check |
| **Language** | Follows the system: Chinese device language → Chinese UI; otherwise → English |

---

## Requirements

### Using the app

- **Android:** Android **10+** (API 29, required for system audio capture)
- **HarmonyOS:** HarmonyOS **7** (API **26**, phone / tablet / 2-in-1 / PC)
- **Windows:** Windows **10 2004** (build 19041) or later (x64; Windows 11 recommended; no .NET runtime install required for release packages)
- A [Google AI Studio](https://aistudio.google.com/) API key

### Building from source

**Android:**
- JDK **17+** (21 recommended)
- Android SDK as required by the project (`compileSdk` **37.2**, etc.)
- Android Studio or command-line Gradle

**HarmonyOS:**
- JDK **21**
- HarmonyOS SDK / Command Line Tools **26.0.0** (API **26**)
- DevEco Studio or command-line `hvigorw` + `ohpm`

**Windows:**
- [.NET 10 SDK](https://dotnet.microsoft.com/download) (no Visual Studio needed)
- Optional for installer packaging: [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`)

---

## Install & use

### 1. Install

- Download a release build from [GitHub Releases](../../releases) when available:
  - **Android:** `LiveTranslate-<version>.apk`
  - **HarmonyOS:** `LiveTranslate-<version>-harmony.hap` (or `LiveTranslate-<version>-harmony-unsigned.hap` when signing secrets are not configured in CI)
  - **Windows:** `LiveTranslate-<version>-Setup-x64.exe` (per-user installer, no admin needed) or `LiveTranslate-<version>-win-x64.zip` (portable)
- **Android upgrade note:** Releases up to and including **v0.4.2** were signed with a per-build debug keystore, so they can't be upgraded in place: uninstall the old version once before installing a newer release — after that, every new release installs straight over the previous one
- **Windows migration note:** Users upgrading from the former standalone `live-translate-windows` repository (`v0.2.3` and earlier) can install directly over the existing version — settings and DPAPI-encrypted API keys under `%LocalAppData%\LiveTranslate\` are preserved, and `gemini-3.5-live-translate-preview` migrates automatically once to `gemini-4-live-translate`
- **HarmonyOS signing note:** Unsigned `.hap` builds need to be self-signed (via DevEco Studio or `hap-sign-tool`) before sideloading onto a real HarmonyOS device; GitHub Actions automatically signs HAP builds when `HARMONY_SIGNING_*` / `HARMONY_KEY_*` secrets are configured
- Or download debug artifacts from GitHub Actions (`LiveTranslate-debug.apk` / `LiveTranslate-harmony-debug.hap` / `LiveTranslate-windows-debug`), or build locally (see [Build](#build))

### 2. Configure API

1. Open the app → **Settings**
2. Enter one or more **API keys** (up to 10; `+` on the last row adds a field, `−` on non-first rows removes one)
3. Defaults usually need no change:
   - **Endpoint:**  
     `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`
   - **Model:** `gemini-4-live-translate` on all 3 platforms (existing `gemini-3.5-live-translate-preview` installs migrate automatically once; custom IDs are preserved)
4. Tap **Save and test connection** (tests every filled-in key)

### 3. Start subtitles

1. Open the **Subtitles** tab  
2. Choose the **target** language (source is auto-detected)  
3. Choose **audio source** (media / microphone / both)  
4. Tap **Start subtitles**  
5. Grant when prompted:
   - **Display over other apps / Floating window**
   - **Screen capture / playback audio capture** if media is selected  
   - **Microphone** if mic is selected  
6. Play foreign-language media or speak into the mic; the translation appears in the floating window  

After you stop, if there is content, use **Export this session as Markdown** on the subtitles tab (Android saves under Downloads, e.g. `Translation-0715-14-30.md` or `7月15日-14:30-翻译结果.md`; HarmonyOS opens the system document save picker).

### 4. Overlay tips

- Drag the **thin top bar** to move  
- Tap the **lock icon** next to `×` to lock the overlay for click-through; tap the closed lock icon again to unlock  
- Drag the **corner handle** to resize (font size unchanged)  
- In Settings: font size, background opacity (**0%–100%**), bilingual toggle, HarmonyOS 7 **Immersive glass** toggle, reset appearance  
- Optionally enable **Play translated voice**; volume can go past 100% to sit above the original track  
- Under **Settings → Translated voice → Voice preset**, switch from default instant voice matching to any fixed `prebuilt` voice and audition it on all 3 platforms before starting  

---

## Writing effective translation prompts

> All 3 platforms (Android, HarmonyOS 7, and Windows) support custom translation prompts (`setup.systemInstruction`) and reusable **prompt presets** right on the **Subtitles** tab.

Gemini Live Translate does **not** expose a dedicated key-value glossary field in `translationConfig`; Google expects terminology, tone, and context guidance to be written in plain text inside `systemInstruction` ([official guide](https://ai.google.dev/gemini-api/docs/live-api/live-translate#system-instructions)).

### What works best

1. **State the setting and audience in one sentence** — e.g. conference keynote, engineering standup, livestream, or casual vlog. This helps disambiguate pronouns and domain jargon.
2. **Specify tone & register** — formal vs. conversational phrasing, polite pronouns (e.g. `usted/ustedes`, `です/ます`, `您` vs. `你`).
3. **List key terminology with quotes** — quote the exact source spelling so speech recognition maps it cleanly:
   - `Translate "deployment pipeline" as "部署流水线".`
   - `Keep product and brand names untranslated: Cloud Run, Gemini, Kubernetes.`
4. **Stay concise** — aim for a few short sentences or bullet lines (hard cap: 2,000 characters). `gemini-4-live-translate` has a 16,384-token input window, so lean prompts leave more headroom for audio context.

### What to avoid

- **Conflicting target language instructions** — always match the **Target language** selected in the app.
- **Output formatting instructions** — avoid asking for Markdown, JSON, timestamps, or speaker brackets (`[Speaker 1]`); Live Translate outputs speech first and formatting rules can hurt translation quality.
- **Non-translation tasks** — do not ask the model to summarize, answer questions, explain jokes, or censor speech.
- **Expecting mid-session updates** — the API only accepts `systemInstruction` during initial session `setup`. If you edit or switch presets while captions are running, **stop and restart** to apply the change.

### Example templates

**Tech conference / tutorial**
```text
Translating a technical keynote into Simplified Chinese. Use concise, natural phrasing suited for software engineers.
Glossary:
- Translate "deployment pipeline" as "部署流水线"
- Translate "latency" as "延迟"
- Translate "grounding" as "联网检索增强"
- Keep untranslated: Cloud Run, Gemini, Vertex AI, Kubernetes, WebSocket
```

**Team meeting / call**
```text
Translating an internal product & engineering meeting into English. Keep a clear, professional, conversational tone and preserve direct address (you/we).
Glossary:
- Keep internal names untranslated: Project Aurora, Atlas, XiaoXin
- Translate "发版" as "release"
- Translate "埋点" as "telemetry event"
```

**Gaming / livestream**
```text
Translating a live gaming stream into Simplified Chinese. Use casual, lively everyday Chinese matching gamer slang instead of stiff literal wording.
Glossary:
- Keep player handles and map names untranslated
- Translate "aggro" as "仇恨"
- Translate "nerf" as "削弱"
```

### Saving & switching presets

1. Tap **Prompt & glossary** on the **Subtitles** tab and write or paste your prompt.
2. Tap **Save as preset** and give it a short scenario name (up to **20 presets**; saving under an existing name updates it).
3. Once saved, preset pills appear right below **Prompt & glossary** on the **Subtitles** tab — tap any preset for **one-tap switching** (or tap **Off** to clear).

---

## Build

### Android

```bash
# Windows Git Bash example: set JDK
export JAVA_HOME="/c/Program Files/Eclipse Adoptium/jdk-21.0.11.10-hotspot"

# If local.properties is missing, set the SDK path, e.g.:
# sdk.dir=C:/Users/YOUR_NAME/AppData/Local/Android/Sdk

./gradlew :app:assembleDebug
```

Output:

```text
app/build/outputs/apk/debug/app-debug.apk
```

Or open the **repository root** in Android Studio → Sync → Run.

> If the project path contains non-ASCII characters, the project sets `android.overridePathCheck=true`.

### HarmonyOS

```bash
# Ensure DEVECO_SDK_HOME points to your HarmonyOS SDK (API 26) and hvigorw / ohpm are on PATH
cd harmony
ohpm install --all
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

Output:

```text
harmony/entry/build/default/outputs/default/entry-default-unsigned.hap
```

Or open the **`harmony/`** directory in DevEco Studio → Sync → Run (with automatic signing configured for your device).

### Windows

```powershell
cd windows
dotnet test tests/LiveTranslate.Tests/LiveTranslate.Tests.csproj
dotnet build src/LiveTranslate.App/LiveTranslate.App.csproj -c Debug -p:Platform=x64

# Run
.\src\LiveTranslate.App\bin\x64\Debug\net10.0-windows10.0.26100.0\win-x64\LiveTranslate.exe

# Package installer + portable zip (requires Inno Setup 6)
pwsh -File tools\pack.ps1 -Version 0.5.0
```

---

## Project structure

```text
app/src/main/java/com/livetranslate/app/       # Android (Kotlin + Jetpack Compose + MIUIX)
  ui/           # Subtitles tab, Settings, theme (MIUIX)
  service/      # Foreground session service
  overlay/      # Floating caption window
  audio/        # Media capture / mic / mix + translated audio playback
  live/         # Live Translate WebSocket client
  data/         # DataStore settings + multi API key storage
  update/       # GitHub Release update checker
  util/         # Transcript buffer, session Markdown export, etc.

harmony/entry/src/main/ets/                    # HarmonyOS 7 (ArkTS + native ArkUI)
  pages/        # Main entry (HdsTabs), floating subtitle & unlock overlay pages
  views/        # Subtitles & Settings views (responsive layout + ImmersiveMaterial)
  service/      # Session manager & continuous background task keep-alive
  overlay/      # Global floating window (TYPE_FLOAT) controller & shared state
  audio/        # Playback capture, mic, resampler, PCM mixer & translated audio player
  live/         # Live Translate WS client, Voices catalog & gemini-4-live preview player
  data/         # Preferences settings, PromptPreset & AssetStoreKit multi API key storage
  update/       # GitHub Release update checker
  util/         # Transcript buffer, line breaker, Markdown export, strings

windows/                                       # Windows (.NET 10 + WinUI 3)
  src/LiveTranslate.Core/    # UI-free logic: WASAPI capture, Live/Voices/Preview clients, DPAPI keys, overlay lock policy
  src/LiveTranslate.App/     # WinUI 3 views, prompt/voice dialogs, click-through overlay + unlock window, ViewModels
  tests/LiveTranslate.Tests/ # xUnit unit tests
  tools/                     # pack.ps1, Inno Setup script (setup.iss), portable launcher
```

A local `miuix/` directory, if present, is for reference only and is **not** part of the default build (listed in `.gitignore`). The Android app depends on MIUIX from **Maven Central**.

---

## Privacy

- API keys stay on device (Android: `EncryptedSharedPreferences` when available; HarmonyOS: `AssetStoreKit` with private `Preferences` fallback; Windows: DPAPI `CurrentUser` encryption under `%LocalAppData%\LiveTranslate\`)  
- Audio is sent only to the **endpoint you configure** (default: Google AI Studio Live API)  
- This project has **no** backend that collects keys or audio  
- Do not commit `local.properties`, secrets, or signing keys (`.keystore`, `.jks`, `.p12`, `.cer`, `.p7b`)  

---

## Known limitations

- Some apps / DRM content **block** playback capture → nothing to translate in media mode (try microphone)  
- Live Translate only accepts a **target language**; source is auto-detected. `echoTargetLanguage` is on so same-language audio (e.g. a Chinese video with Chinese as the target) still produces captions as a single line  
- Continuous streams do not align sentence-by-sentence; Markdown export is full source + full translation, not line pairs  
- Preview models and quotas may change; endpoint and model ID are configurable in Settings  

---

## Third-party

See [NOTICE](NOTICE). Android UI: [MIUIX](https://github.com/compose-miuix-ui/miuix) (Apache-2.0). HarmonyOS UI: native ArkUI & `UIDesignKit`. Windows UI: WinUI 3 (`WindowsAppSDK`), `WinUIEx`, `CommunityToolkit.Mvvm`, and `NAudio`.

Live Translate documentation:  
https://ai.google.dev/gemini-api/docs/live-api/live-translate

---

## License

[Apache License 2.0](LICENSE)

---

## Acknowledgements

- [Linux.do](https://linux.do)
