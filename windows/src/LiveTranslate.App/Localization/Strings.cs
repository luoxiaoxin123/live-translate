using System.Globalization;

namespace LiveTranslate.App.Localization;

/// <summary>
/// UI strings. Follows the system language: Chinese UI on a Chinese system, English otherwise.
/// Code-based instead of resw so the app builds with the plain dotnet CLI and no PRI tooling.
/// </summary>
public static class L
{
    public static bool IsChinese { get; } =
        CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase);

    private static string T(string zh, string en) => IsChinese ? zh : en;

    // App / navigation
    public static string AppTitle => T("实时翻译", "Live Translate");
    public static string NavSubtitles => T("字幕", "Subtitles");
    public static string NavSettings => T("设置", "Settings");

    // Subtitle page
    public static string SubtitlePageTitle => T("实时字幕", "Live subtitles");
    public static string StatusIdle => T("未开始", "Idle");
    public static string StatusStarting => T("正在连接…", "Connecting…");
    public static string StatusRunning => T("字幕运行中", "Subtitles running");
    public static string StatusReconnecting => T("正在重连…", "Reconnecting…");
    public static string SwitchingKey(string reason) => T($"API Key 不可用（{reason}），正在切换到下一个 Key…", $"API key failed ({reason}) — switching to the next key…");
    public static string StatusStopped => T("已停止", "Stopped");
    public static string StatusError => T("出错", "Error");
    public static string ReconnectGaveUp =>
        T("多次重连失败，已停止。请检查网络后重新启动字幕。",
          "Gave up after several reconnect attempts. Check the network and start again.");
    public static string CaptureStopped(string reason) =>
        T($"音频采集已停止：{reason}", $"Audio capture stopped: {reason}");
    public static string CaptureFailed(string reason) =>
        T($"音频采集启动失败：{reason}", $"Audio capture failed: {reason}");
    public static string StartSubtitles => T("启动字幕", "Start subtitles");
    public static string StopSubtitles => T("停止字幕", "Stop subtitles");
    public static string TargetLanguage => T("目标语言", "Target language");
    public static string TargetLanguageHint =>
        T("源语言由模型自动识别，只需选择译文语言。若原声已是目标语言，将只显示一行字幕。",
          "The model detects the source language; pick the language to translate into. If the audio is already in that language, captions collapse to a single line.");
    public static string AudioSource => T("声音来源", "Audio source");
    public static string AudioSourceMedia => T("媒体音（本机正在播放的声音）", "System audio (what this PC is playing)");
    public static string AudioSourceMic => T("麦克风", "Microphone");
    public static string AudioSourceBoth => T("媒体音 + 麦克风", "System audio + microphone");
    public static string PreviewTitle => T("实时预览", "Live preview");
    public static string PreviewSource => T("原文", "Original");
    public static string PreviewTranslation => T("译文", "Translation");
    public static string ExportMarkdown => T("导出本次翻译为 Markdown", "Export this session as Markdown");
    public static string ExportedTo(string path) => T($"已导出：{path}", $"Exported to {path}");
    public static string ExportFailed(string reason) => T($"导出失败：{reason}", $"Export failed: {reason}");
    public static string NoApiKey => T("请先在「设置」中填写 API Key", "Add an API key in Settings first");
    public static string SessionClosed(string reason) => T($"连接已断开：{reason}", $"Connection closed: {reason}");
    public static string CloseSubtitles => T("关闭字幕", "Close captions");
    public static string LockOverlay => T("锁定悬浮窗（开启点击穿透）", "Lock overlay (click-through)");
    public static string UnlockOverlay => T("解锁悬浮窗", "Unlock overlay");
    public static string OverlayControlsHint =>
        T("悬停字幕显示顶部控制条 · 拖横条移动 · 点锁图标开启点击穿透 · 拖右下角小弧线缩放框体。",
          "Hover captions to reveal top bar · Drag bar to move · Click lock icon for click-through · Drag bottom-right arc to resize.");
    public static string ClosedFromOverlay => T("已从悬浮窗关闭字幕", "Captions closed from the floating window");

    // Common actions & session hint
    public static string ActionSave => T("保存", "Save");
    public static string ActionClear => T("清空", "Clear");
    public static string ActionDelete => T("删除", "Delete");
    public static string ActionRetry => T("重试", "Retry");
    public static string ActionEdit => T("编辑", "Edit");
    public static string ActionClose => T("关闭", "Close");
    public static string SetupChangeNextSessionHint =>
        T("当前会话运行中，修改将在下次启动字幕时生效。",
          "Session is running. Changes apply next time you start captions.");

    // Prompt / glossary & presets
    public static string TranslationContext => T("翻译上下文", "Translation context");
    public static string PromptRowTitle => T("提示词 / 术语表", "Prompt & glossary");
    public static string PromptActive => T("已启用", "Active");
    public static string PromptEmpty => T("未设置（可选）· 可添加专有名词、语气或预设", "Not set (optional) · add terminology, tone, or presets");
    public static string PromptDialogTitle => T("翻译提示词 / 术语表", "Translation prompt & glossary");
    public static string PromptDialogDesc =>
        T("用于引导 Gemini 4 Live Translate：可指定专有名词/品牌译法、语气与敬称，以及会议或视频背景。",
          "Guide how Gemini 4 Live Translate translates: custom terminology or brand names, formality/register, and speaker or topic context.");
    public static string PromptPlaceholder =>
        T("例：技术发布会场景，语气正式；把 \"deployment pipeline\" 译为“部署流水线”；保留 Cloud Run、Gemini 原文不译。",
          "Example: Formal conference tone. Translate \"deployment pipeline\" as \"release pipeline\", and keep product names like Cloud Run and Gemini untranslated.");
    public static string PromptLengthHint => T("建议保持精简，避免占用上下文窗口。", "Keep concise to preserve context window headroom.");
    public static string PresetNone => T("不使用", "Off");
    public static string PresetsHeader(int count, int max) => T($"已保存预设（{count}/{max}）", $"Saved presets ({count}/{max})");
    public static string PresetsTapHint => T("点击切换", "Click to switch");
    public static string PresetSaveBtn => T("存为预设", "Save as preset");
    public static string PresetSaveTitle => T("保存提示词预设", "Save prompt preset");
    public static string PresetSaveSummary =>
        T("为当前提示词起一个简短的场景名，后续可在字幕页一键切换。",
          "Give this prompt a short scenario name so you can switch to it with one click.");
    public static string PresetNameHint => T("预设名称（如：技术发布会、英语周会）", "Preset name (e.g. Tech talk, Team call)");
    public static string PresetOverwriteHint(string name) =>
        T($"已存在同名预设“{name}”，保存将覆盖更新。", $"\"{name}\" already exists. Saving will update it.");
    public static string PresetLimitHint(int max) =>
        T($"最多保存 {max} 个预设，请先删除旧预设或覆盖已有名称。", $"Up to {max} presets allowed. Delete an old one or overwrite an existing name.");
    public static string PresetUpdateAction => T("覆盖更新", "Update");
    public static string PresetDeleteConfirm(string name) =>
        T($"确定删除预设“{name}”吗？当前已生效的提示词内容不会被清空。",
          $"Delete preset \"{name}\"? Your currently active prompt text will remain unchanged.");
    public static string UsingClassicLoopback =>
        T("提示：正在使用经典内录（系统不支持进程排除）。开启译音时将暂停采集以防回声。",
          "Note: classic loopback in use (process-exclude unsupported); capture pauses while translated audio plays to avoid feedback.");

    // Settings page
    public static string SettingsTitle => T("设置", "Settings");
    public static string SectionApi => T("API", "API");
    public static string EndpointLabel => T("端点（WebSocket 地址）", "Endpoint (WebSocket URL)");
    public static string ModelLabel => T("模型 ID", "Model ID");
    public static string ApiKeysLabel => T("API Key（最多 10 个）", "API keys (up to 10)");
    public static string AddKey => T("添加 Key", "Add key");
    public static string RemoveKey => T("删除", "Remove");
    public static string RevealKeys => T("显示 Key", "Show keys");
    public static string SaveAndTest => T("保存并测试连接", "Save and test connection");
    public static string SaveKeys => T("保存 API Key", "Save API keys");
    public static string Testing(int index, int total) => T($"正在测试第 {index}/{total} 个 Key…", $"Testing key {index}/{total}…");
    public static string TestSummary(int ok, int total) => T($"{ok}/{total} 个 Key 可用", $"{ok}/{total} keys OK");
    public static string KeyTooShort => T("Key 太短（少于 16 个字符）", "Key too short (under 16 characters)");
    public static string KeyOk => T("✅ 可用", "✅ OK");
    public static string Saved => T("已保存", "Saved");
    public static string SaveFailed(string reason) => T($"保存失败：{reason}", $"Save failed: {reason}");
    public static string Cancel => T("取消", "Cancel");
    public static string TestCancelled => T("已取消测试", "Test cancelled");

    public static string SectionAppearance => T("字幕外观", "Subtitle appearance");
    public static string FontSizeLabel => T("字号", "Font size");
    public static string OpacityLabel => T("背景不透明度", "Background opacity");
    public static string BilingualLabel => T("双语显示", "Bilingual display");
    public static string BilingualOn =>
        T("显示原文 + 译文（原语与目标语相同时自动收成一行）", "Show source + translation (collapses to one line when they match)");
    public static string BilingualOff => T("仅显示译文", "Translation only");
    public static string ResetAppearance => T("重置字幕外观", "Reset subtitle appearance");

    public static string SectionVoice => T("译音", "Translated voice");
    public static string PlayVoiceLabel => T("播放译音", "Play translated voice");
    public static string PlayVoiceHint =>
        T("与原声并行播放翻译语音；原声已是目标语言时自动不播放",
          "Speak the translation alongside the original audio; stays silent when the audio is already in the target language");
    public static string VolumeLabel => T("译音音量", "Voice volume");
    public static string VolumeBoostHint => T("超过 100% 为数字增益，可能轻微失真", "Above 100% uses digital gain and may distort slightly");
    public static string VoicePresetLabel => T("译音音色", "Voice preset");
    public static string VoicePresetWhenOff =>
        T("开启“播放译音”后生效（可先挑选并试听）。", "Takes effect when \"Play translated voice\" is on (you can pick & preview now).");
    public static string VoicePresetSummary =>
        T("固定预设音色，会话内所有说话人共用此声音。", "Fixed preset voice applied to all speakers in the session.");
    public static string VoiceDefaultLabel => T("跟随原声（默认）", "Match original speaker (default)");
    public static string VoiceDefaultSummary =>
        T("即时镜像原说话人音色、语调与语速，更适合区分多人对话。",
          "Mirrors each speaker's tone, pitch, and pacing automatically. Best for multiple speakers.");
    public static string VoiceChooseBtn => T("选择音色…", "Choose voice…");
    public static string VoicePickerTitle => T("选择译音音色", "Choose translated voice");
    public static string VoicePickerSearchHint =>
        T("搜索名称、语种、口音、风格，或手填音色名…", "Search name, language, accent, style, or enter ID…");
    public static string VoicePickerEmpty => T("没有匹配的预设音色", "No matching preset voices");
    public static string VoiceCatalogLoading => T("正在拉取官方预设音色库…", "Loading Google preset voice library…");
    public static string VoiceCatalogCountOnline(int count) => T($"已加载 {count} 个预设音色", $"{count} preset voices loaded");
    public static string VoiceCatalogCountOffline(int count) => T($"离线精选 {count} 个常用音色", $"{count} featured studio voices (offline)");
    public static string VoiceCatalogRefresh => T("刷新音色库", "Refresh voice library");
    public static string VoiceCatalogErrorGeneric => T("拉取在线音色库失败", "Failed to load online voice library");
    public static string VoiceCatalogErrorBanner(string err) =>
        T($"完整音色库拉取失败（{err}），当前展示 30 个精选音色。", $"Could not load full catalog ({err}). Showing 30 featured voices.");
    public static string VoiceNeedApiKey =>
        T("请先填写 API Key 再拉取完整音色库或试听。", "Enter an API key first to load the full catalog or preview voices.");
    public static string VoiceFilterAll => T("全部", "All");
    public static string VoiceFilterTargetLang(string lang) => T($"匹配{lang}", $"Target ({lang})");
    public static string VoiceFilterFeatured => T("精选 30", "Featured 30");
    public static string VoiceFilterReset => T("重置筛选", "Reset filters");
    public static string VoiceGenderAny => T("不限性别", "Any gender");
    public static string VoiceGenderFemale => T("女声", "Female");
    public static string VoiceGenderMale => T("男声", "Male");
    public static string VoiceGenderNeutral => T("中性", "Neutral");
    public static string VoicePitchLow => T("低音", "Low pitch");
    public static string VoicePitchMedium => T("中音", "Medium pitch");
    public static string VoicePitchHigh => T("高音", "High pitch");
    public static string VoiceBadgeFeatured => T("精选", "Studio");
    public static string VoiceBadgeCached => T("已缓存", "Cached");
    public static string VoicePreviewPlay => T("试听音色", "Preview voice");
    public static string VoicePreviewStop => T("停止试听", "Stop preview");
    public static string VoicePreviewHint(string lang) =>
        T($"点击 ▶ 将用当前 API Key 按{lang}现场试听并本地缓存。", $"Click ▶ to synthesize a short {lang} sample with your API key (cached locally).");
    public static string VoicePreviewFailed(string voiceId, string err) =>
        T($"{voiceId} 试听失败：{err}", $"Preview failed for {voiceId}: {err}");
    public static string VoiceUseManual(string voiceId) => T($"使用预设音色“{voiceId}”", $"Use preset voice \"{voiceId}\"");
    public static string VoiceUseManualHint =>
        T("可手填任意官方 prebuilt 音色名，也可先点击右侧试听。", "Enter any official prebuilt voice name (you can preview it first).");
    public static string VoiceCustomIdUnsupported =>
        T("Live Translate 不支持 Voices API 创建的自定义音色（voice_ / voicekey_）。",
          "Custom voices created via Voices API (voice_ / voicekey_) are not supported by Live Translate.");

    public static string SectionAbout => T("关于", "About");
    public static string VersionLabel => T("版本", "Version");
    public static string GitHubLabel => T("GitHub 仓库", "GitHub repository");
    public const string GitHubUrl = "https://github.com/luoxiaoxin123/live-translate";
    public static string AboutDescription =>
        T("基于 Google Gemini 4 Live Translate 的实时字幕应用。",
          "Real-time subtitles powered by Google Gemini 4 Live Translate.");

    // Update check
    public static string UpdateTitle => T("发现新版本", "New version available");
    public static string UpdateSummary(string latest, string current) =>
        T($"实时翻译 {latest} 已发布（当前 {current}），是否前往 GitHub Releases 下载？",
          $"Live Translate {latest} is out (you have {current}). Download it from GitHub Releases?");
    public static string UpdateDownload => T("前往下载", "Download");
}
