# Live Translate

> [!WARNING]
> ⚠️ **NOTE — Google's 10-minute connection limit** ⚠️
> The Gemini Live API terminates **every WebSocket connection after ~10 minutes**. This is a **Google server-side restriction** ([official docs](https://ai.google.dev/gemini-api/docs/live-api/session-management)), not a bug in this app. The app handles it automatically: on the server's advance notice it **switches to a fresh connection and resumes the same session**, buffering the audio captured during the switch and replaying it afterwards, so captions continue without lost speech — at most a short delay roughly every 10 minutes.

[中文文档](README.zh-CN.md)

Looking for a Windows desktop version? Check out the [Windows version of Live Translate](https://github.com/luoxiaoxin123/live-translate-windows).

**Android & HarmonyOS 7 (API 26)** app for **real-time subtitles** powered by [Google Gemini Live Translate](https://ai.google.dev/gemini-api/docs/live-api/live-translate) (model `gemini-3.5-live-translate-preview`).

The app can capture **other apps' playback**, the **microphone**, or both, send audio to the Live Translate API, and show a **draggable semi-transparent floating overlay**. Optional **translated speech** can play in parallel with the original audio. After you stop a session, you can export the source and translation as Markdown.

The **HarmonyOS 7** edition (under `harmony/`) is built natively with **ArkUI**, supports **phones, tablets, and 2-in-1 / PC devices**, and integrates HarmonyOS 7 **Immersive Material** (`ImmersiveMaterial`) frosted glass styling.

---

## Features

| Area | Description |
|------|-------------|
| **Platforms** | **Android 10+** (Jetpack Compose + MIUIX) and **HarmonyOS 7 / API 26** (native ArkUI + `HdsTabs` + `ImmersiveMaterial`, adaptive layout for `phone` / `tablet` / `2in1`) |
| **Subtitles tab** | Target language (remembered; source is auto-detected), audio source, start / stop, status and preview |
| **Audio source** | Media / microphone / media+mic (remembered; mic-only skips playback-capture permission) |
| **Floating overlay** | Over other apps (`WindowManager` on Android; `WindowType.TYPE_FLOAT` + optional HarmonyOS 7 **Immersive Glass** on HarmonyOS); top control strip (move + lock + close) shows for 5s then tucks away — tap the captions to bring it back; lock enables click-through while keeping the closed-lock icon tappable to unlock; corner arc handle resizes the box (font size unchanged) |
| **Display modes** | Translation only, or bilingual (source + translation with a divider). If the audio is already in the target language, the overlay collapses to a single line |
| **Auto-scroll** | Separate panes for source / translation; **scrolls one line only when a line wraps** (Android) / smoothly tracks the latest lines (HarmonyOS). Display text is split after sentence-ending punctuation once a line is long enough, so the stream stays readable |
| **Audio capture** | Android: `MediaProjection` + `AudioPlaybackCapture` / `AudioRecord` → 16 kHz PCM<br>HarmonyOS: `AudioCapturer` (`SOURCE_TYPE_PLAYBACK_CAPTURE` + `requestPlaybackCaptureStart` / `SOURCE_TYPE_MIC`) → 16 kHz PCM |
| **Live API** | WebSocket + `translationConfig`, aligned with the official Live Translate docs. Sliding-window context compression + session resumption with auto-reconnect, so long sessions survive the server's ~10-minute connection cap |
| **Translated voice** | Off by default; plays in parallel without pausing the video; volume up to **200%** (digital gain) |
| **Multiple API keys** | Up to 10 keys; one key is used until it fails (e.g. invalid or out of quota), then the next takes over; connection test checks every key |
| **Export** | After stop, export this session as Markdown (Android: saved to Downloads; HarmonyOS: saved via system `DocumentViewPicker`) |
| **Settings** | Endpoint / keys / model, connection test, font size, background opacity, HarmonyOS immersive glass toggle, permissions, about & update check |
| **Language** | Follows the system: Chinese device language → Chinese UI; otherwise → English |

---

## Requirements

### Using the app

- **Android:** Android **10+** (API 29, required for system audio capture)
- **HarmonyOS:** HarmonyOS **7** (API **26**, phone / tablet / 2-in-1 / PC)
- A [Google AI Studio](https://aistudio.google.com/) API key

### Building from source

**Android:**
- JDK **17+** (21 recommended)
- Android SDK as required by the project (`compileSdk` **37**, etc.)
- Android Studio or command-line Gradle

**HarmonyOS:**
- JDK **21**
- HarmonyOS SDK / Command Line Tools **26.0.0** (API **26**)
- DevEco Studio or command-line `hvigorw` + `ohpm`

---

## Install & use

### 1. Install

- Download a release build from [GitHub Releases](../../releases) when available:
  - **Android:** `LiveTranslate-<version>.apk`
  - **HarmonyOS:** `LiveTranslate-<version>-harmony.hap` (or `LiveTranslate-<version>-harmony-unsigned.hap` when signing secrets are not configured in CI)
- **Android upgrade note:** Releases up to and including **v0.4.2** were signed with a per-build debug keystore, so they can't be upgraded in place: uninstall the old version once before installing a newer release — after that, every new release installs straight over the previous one
- **HarmonyOS signing note:** Unsigned `.hap` builds need to be self-signed (via DevEco Studio or `hap-sign-tool`) before sideloading onto a real HarmonyOS device; GitHub Actions automatically signs HAP builds when `HARMONY_SIGNING_*` / `HARMONY_KEY_*` secrets are configured
- Or download debug artifacts from GitHub Actions (`LiveTranslate-debug.apk` / `LiveTranslate-harmony-debug.hap`), or build locally (see [Build](#build))

### 2. Configure API

1. Open the app → **Settings**
2. Enter one or more **API keys** (up to 10; `+` on the last row adds a field, `−` on non-first rows removes one)
3. Defaults usually need no change:
   - **Endpoint:**  
     `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`
   - **Model:** `gemini-3.5-live-translate-preview`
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
- In Settings: font size, background opacity, bilingual toggle, HarmonyOS 7 **Immersive glass** toggle, reset appearance  
- Optionally enable **Play translated voice**; volume can go past 100% to sit above the original track  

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
  live/         # Live Translate WebSocket client & reconnect audio buffer
  data/         # Preferences settings & AssetStoreKit multi API key storage
  update/       # GitHub Release update checker
  util/         # Transcript buffer, line breaker, Markdown export, strings
```

A local `miuix/` directory, if present, is for reference only and is **not** part of the default build (listed in `.gitignore`). The Android app depends on MIUIX from **Maven Central**.

---

## Privacy

- API keys stay on device (Android: `EncryptedSharedPreferences` when available; HarmonyOS: `AssetStoreKit` when available, with private `Preferences` fallback)  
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

See [NOTICE](NOTICE). Primary Android UI dependency: [MIUIX](https://github.com/compose-miuix-ui/miuix) (Apache-2.0). HarmonyOS UI uses native ArkUI and HarmonyOS `UIDesignKit`.

Live Translate documentation:  
https://ai.google.dev/gemini-api/docs/live-api/live-translate

---

## License

[Apache License 2.0](LICENSE)

---

## Acknowledgements

- [Linux.do](https://linux.do)
