package com.livetranslate.app.ui.settings

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.livetranslate.app.BuildConfig
import com.livetranslate.app.R
import com.livetranslate.app.data.ApiKeyStore
import com.livetranslate.app.live.VoicePreviewState
import com.livetranslate.app.ui.components.SectionCard
import com.livetranslate.app.ui.theme.StatusColors
import top.yukonga.miuix.kmp.basic.BasicComponent
import top.yukonga.miuix.kmp.basic.Button
import top.yukonga.miuix.kmp.basic.ButtonDefaults
import top.yukonga.miuix.kmp.basic.HorizontalDivider
import top.yukonga.miuix.kmp.basic.Icon
import top.yukonga.miuix.kmp.basic.IconButton
import top.yukonga.miuix.kmp.basic.MiuixScrollBehavior
import top.yukonga.miuix.kmp.basic.Scaffold
import top.yukonga.miuix.kmp.basic.SmallTitle
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.basic.TextButton
import top.yukonga.miuix.kmp.basic.TextField
import top.yukonga.miuix.kmp.basic.TopAppBar
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.AddSetCircleBottom
import top.yukonga.miuix.kmp.icon.symbol.Hide
import top.yukonga.miuix.kmp.icon.symbol.Show
import top.yukonga.miuix.kmp.icon.symbol.SubtractSetCircleBottom
import top.yukonga.miuix.kmp.preference.ArrowPreference
import top.yukonga.miuix.kmp.preference.SliderPreference
import top.yukonga.miuix.kmp.preference.SwitchPreference
import top.yukonga.miuix.kmp.symbol.rememberSymbolPainter
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.utils.overScrollVertical
import top.yukonga.miuix.kmp.utils.scrollEndHaptic
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(
    modifier: Modifier = Modifier,
    bottomBarPadding: PaddingValues,
    viewModel: SettingsViewModel,
    sessionRunning: Boolean,
    onOpenOverlayPermission: () -> Unit,
) {
    val settings by viewModel.settings.collectAsStateWithLifecycle()
    val apiKeyFields by viewModel.apiKeyFields.collectAsStateWithLifecycle()
    val testResult by viewModel.testResult.collectAsStateWithLifecycle()
    val testing by viewModel.testing.collectAsStateWithLifecycle()
    val voiceCatalog by viewModel.voiceCatalog.collectAsStateWithLifecycle()
    val voicePreviewState by viewModel.voicePreviewState.collectAsStateWithLifecycle()
    val previewCacheRevision by viewModel.previewCacheRevision.collectAsStateWithLifecycle()
    var showVoicePicker by remember { mutableStateOf(false) }

    var endpointField by remember {
        mutableStateOf(TextFieldValue(settings.endpoint, TextRange(settings.endpoint.length)))
    }
    var modelField by remember {
        mutableStateOf(TextFieldValue(settings.modelId, TextRange(settings.modelId.length)))
    }
    var revealKey by remember { mutableStateOf(false) }

    var endpointHydrated by remember { mutableStateOf(false) }
    var modelHydrated by remember { mutableStateOf(false) }
    LaunchedEffect(settings.endpoint) {
        if (!endpointHydrated && settings.endpoint.isNotBlank()) {
            endpointField = TextFieldValue(settings.endpoint, TextRange(settings.endpoint.length))
            endpointHydrated = true
        }
    }
    LaunchedEffect(settings.modelId) {
        if (!modelHydrated && settings.modelId.isNotBlank()) {
            modelField = TextFieldValue(settings.modelId, TextRange(settings.modelId.length))
            modelHydrated = true
        }
    }

    val scrollBehavior = MiuixScrollBehavior()
    val context = LocalContext.current

    Scaffold(
        modifier = modifier.fillMaxSize(),
        topBar = {
            TopAppBar(
                title = stringResource(R.string.settings_title),
                subtitle = stringResource(R.string.settings_subtitle),
                scrollBehavior = scrollBehavior,
            )
        },
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .scrollEndHaptic()
                .overScrollVertical()
                .nestedScroll(scrollBehavior.nestedScrollConnection),
            overscrollEffect = null,
            contentPadding = PaddingValues(
                top = innerPadding.calculateTopPadding() + 4.dp,
                bottom = bottomBarPadding.calculateBottomPadding() + 28.dp,
            ),
        ) {
            item(key = "api") {
                SmallTitle(text = stringResource(R.string.settings_api))
                SectionCard(
                    insideMargin = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(
                            text = stringResource(R.string.settings_api_desc),
                            style = MiuixTheme.textStyles.body2,
                            color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                        )
                        TextField(
                            value = endpointField,
                            onValueChange = { v ->
                                endpointField = v
                                viewModel.update { it.copy(endpoint = v.text.trim()) }
                            },
                            modifier = Modifier.fillMaxWidth(),
                            label = stringResource(R.string.settings_endpoint),
                            singleLine = true,
                        )

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Text(
                                text = stringResource(R.string.settings_api_keys_hint),
                                style = MiuixTheme.textStyles.footnote1,
                                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                                modifier = Modifier.weight(1f),
                            )
                            IconButton(
                                onClick = { revealKey = !revealKey },
                                minWidth = 36.dp,
                                minHeight = 36.dp,
                            ) {
                                Icon(
                                    painter = rememberSymbolPainter(
                                        if (revealKey) MiuixIcons.Symbol.Hide else MiuixIcons.Symbol.Show,
                                    ),
                                    contentDescription = stringResource(
                                        if (revealKey) R.string.settings_hide else R.string.settings_show,
                                    ),
                                    modifier = Modifier.size(20.dp),
                                    tint = MiuixTheme.colorScheme.primary,
                                )
                            }
                        }

                        apiKeyFields.forEachIndexed { index, field ->
                            val isLast = index == apiKeyFields.lastIndex
                            val canAdd = isLast && apiKeyFields.size < ApiKeyStore.MAX_KEYS
                            val canRemove = index > 0
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                if (canAdd) {
                                    IconButton(
                                        onClick = viewModel::addApiKeyField,
                                        backgroundColor = MiuixTheme.colorScheme.primary.copy(alpha = 0.14f),
                                        cornerRadius = 18.dp,
                                        minWidth = 32.dp,
                                        minHeight = 32.dp,
                                    ) {
                                        Icon(
                                            painter = rememberSymbolPainter(MiuixIcons.Symbol.AddSetCircleBottom),
                                            contentDescription = stringResource(R.string.settings_add_key),
                                            modifier = Modifier.size(18.dp),
                                            tint = MiuixTheme.colorScheme.primary,
                                        )
                                    }
                                } else {
                                    Spacer(modifier = Modifier.width(32.dp))
                                }

                                TextField(
                                    value = field,
                                    onValueChange = { v -> viewModel.updateApiKeyField(index, v) },
                                    modifier = Modifier.weight(1f),
                                    label = stringResource(R.string.settings_api_key_n, index + 1),
                                    singleLine = true,
                                    visualTransformation = if (revealKey) {
                                        VisualTransformation.None
                                    } else {
                                        PasswordVisualTransformation()
                                    },
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii),
                                )

                                if (canRemove) {
                                    IconButton(
                                        onClick = { viewModel.removeApiKeyField(index) },
                                        backgroundColor = StatusColors.dangerContainer(),
                                        cornerRadius = 18.dp,
                                        minWidth = 32.dp,
                                        minHeight = 32.dp,
                                    ) {
                                        Icon(
                                            painter = rememberSymbolPainter(MiuixIcons.Symbol.SubtractSetCircleBottom),
                                            contentDescription = stringResource(R.string.settings_remove_key),
                                            modifier = Modifier.size(18.dp),
                                            tint = StatusColors.danger(),
                                        )
                                    }
                                } else {
                                    Spacer(modifier = Modifier.width(32.dp))
                                }
                            }
                        }

                        TextField(
                            value = modelField,
                            onValueChange = { v ->
                                modelField = v
                                viewModel.update { it.copy(modelId = v.text.trim()) }
                            },
                            modifier = Modifier.fillMaxWidth(),
                            label = stringResource(R.string.settings_model_id),
                            singleLine = true,
                        )

                        Button(
                            onClick = {
                                viewModel.saveApiKeys()
                                viewModel.testConnection()
                            },
                            enabled = !testing,
                            modifier = Modifier.fillMaxWidth(),
                            colors = ButtonDefaults.buttonColorsPrimary(),
                        ) {
                            Text(
                                text = stringResource(
                                    if (testing) R.string.settings_testing else R.string.settings_save_and_test,
                                ),
                                style = MiuixTheme.textStyles.button,
                                fontWeight = FontWeight.SemiBold,
                                color = MiuixTheme.colorScheme.onPrimary,
                            )
                        }

                        TextButton(
                            text = stringResource(R.string.settings_save_key_only),
                            onClick = viewModel::saveApiKeys,
                            modifier = Modifier.fillMaxWidth(),
                        )

                        if (!testResult.isNullOrBlank()) {
                            val resultText = testResult.orEmpty()
                            val hasOk = resultText.contains("✅")
                            val hasFail = resultText.contains("❌")
                            Text(
                                text = resultText,
                                style = MiuixTheme.textStyles.body2,
                                color = when {
                                    hasOk && !hasFail -> StatusColors.success()
                                    hasFail && !hasOk -> StatusColors.danger()
                                    else -> MiuixTheme.colorScheme.onSurfaceSecondary
                                },
                            )
                        }
                    }
                }
            }

            item(key = "appearance") {
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.settings_appearance))
                SectionCard {
                    SliderPreference(
                        value = settings.fontSizeSp,
                        onValueChange = { size -> viewModel.update { it.copy(fontSizeSp = size) } },
                        title = stringResource(R.string.settings_font_size_title),
                        summary = stringResource(R.string.settings_font_size_summary),
                        valueText = "${settings.fontSizeSp.roundToInt()} sp",
                        valueRange = 12f..32f,
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    SliderPreference(
                        value = settings.backgroundAlpha,
                        onValueChange = { a -> viewModel.update { it.copy(backgroundAlpha = a) } },
                        title = stringResource(R.string.settings_bg_alpha_title),
                        valueText = "${(settings.backgroundAlpha * 100).roundToInt()}%",
                        valueRange = 0f..1f,
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    SwitchPreference(
                        checked = settings.bilingual,
                        onCheckedChange = { c -> viewModel.update { it.copy(bilingual = c) } },
                        title = stringResource(R.string.settings_bilingual),
                        summary = stringResource(
                            if (settings.bilingual) {
                                R.string.settings_bilingual_on
                            } else {
                                R.string.settings_bilingual_off
                            },
                        ),
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    TextButton(
                        text = stringResource(R.string.settings_reset_appearance),
                        onClick = viewModel::resetSubtitleAppearance,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                    )
                }
            }

            item(key = "voice") {
                val selectedVoice = remember(voiceCatalog.voices, settings.voiceName) {
                    if (settings.voiceName.isBlank()) {
                        null
                    } else {
                        voiceCatalog.voices.firstOrNull {
                            it.id.equals(settings.voiceName, ignoreCase = true)
                        }
                    }
                }
                val voiceMeta = selectedVoice?.let { formatVoiceMetadata(it) }.orEmpty()
                val volumePercent = (settings.translatedVolume * 100).roundToInt()

                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.settings_voice))
                SectionCard {
                    SwitchPreference(
                        checked = settings.playTranslatedAudio,
                        onCheckedChange = { c -> viewModel.update { it.copy(playTranslatedAudio = c) } },
                        title = stringResource(R.string.settings_play_voice),
                        summary = stringResource(R.string.settings_play_voice_summary),
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    SliderPreference(
                        value = settings.translatedVolume.coerceIn(0f, 2f),
                        onValueChange = { v ->
                            viewModel.update { it.copy(translatedVolume = v.coerceIn(0f, 2f)) }
                        },
                        title = stringResource(R.string.settings_voice_volume_title),
                        summary = buildString {
                            append(stringResource(R.string.settings_voice_volume_hint))
                            if (settings.translatedVolume > 1f) {
                                append(stringResource(R.string.settings_voice_volume_boost))
                            }
                        },
                        valueText = "$volumePercent%",
                        valueRange = 0f..2f,
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    ArrowPreference(
                        title = stringResource(R.string.settings_voice_preset),
                        summary = when {
                            !settings.playTranslatedAudio ->
                                stringResource(R.string.settings_voice_preset_when_off)
                            settings.voiceName.isBlank() ->
                                stringResource(R.string.voice_default_summary)
                            voiceMeta.isNotBlank() -> voiceMeta
                            else -> stringResource(R.string.settings_voice_preset_summary)
                        },
                        modifier = Modifier.alpha(if (settings.playTranslatedAudio) 1f else 0.72f),
                        endActions = {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = when {
                                        settings.voiceName.isBlank() ->
                                            stringResource(R.string.voice_default_short)
                                        selectedVoice != null -> selectedVoice.displayName
                                        else -> settings.voiceName
                                    },
                                    style = MiuixTheme.textStyles.body2,
                                    color = if (settings.voiceName.isBlank()) {
                                        MiuixTheme.colorScheme.onSurfaceVariantActions
                                    } else {
                                        MiuixTheme.colorScheme.primary
                                    },
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (settings.voiceName.isNotBlank()) {
                                    VoicePreviewButton(
                                        voiceId = settings.voiceName,
                                        previewState = voicePreviewState,
                                        onClick = { viewModel.toggleVoicePreview(settings.voiceName) },
                                    )
                                }
                            }
                        },
                        onClick = { showVoicePicker = true },
                    )
                    if (!showVoicePicker && voicePreviewState is VoicePreviewState.Error) {
                        val err = voicePreviewState as VoicePreviewState.Error
                        Text(
                            text = stringResource(R.string.voice_preview_failed, err.voiceId, err.message),
                            style = MiuixTheme.textStyles.footnote1,
                            color = StatusColors.danger(),
                            modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                        )
                    }
                }
            }

            item(key = "permissions") {
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.settings_permissions))
                SectionCard {
                    ArrowPreference(
                        title = stringResource(R.string.settings_open_overlay),
                        summary = stringResource(R.string.settings_permissions_hint),
                        onClick = onOpenOverlayPermission,
                    )
                }
            }

            item(key = "about") {
                val githubUrl = stringResource(R.string.github_url).trim()
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.settings_about))
                SectionCard {
                    BasicComponent(
                        title = stringResource(R.string.settings_version_title),
                        endActions = {
                            Text(
                                text = BuildConfig.VERSION_NAME,
                                style = MiuixTheme.textStyles.body2,
                                color = MiuixTheme.colorScheme.onSurfaceVariantActions,
                            )
                        },
                    )
                    HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    if (githubUrl.isBlank()) {
                        BasicComponent(
                            title = stringResource(R.string.settings_github),
                            summary = stringResource(R.string.settings_github_pending),
                        )
                    } else {
                        ArrowPreference(
                            title = stringResource(R.string.settings_github),
                            summary = githubUrl,
                            onClick = {
                                runCatching {
                                    context.startActivity(
                                        Intent(Intent.ACTION_VIEW, Uri.parse(githubUrl)),
                                    )
                                }
                            },
                        )
                    }
                }
            }
        }
    }

    VoicePickerSheet(
        show = showVoicePicker,
        selectedVoiceName = settings.voiceName,
        targetLanguageCode = settings.targetLanguageCode,
        sessionRunning = sessionRunning,
        catalogState = voiceCatalog,
        previewState = voicePreviewState,
        previewCacheRevision = previewCacheRevision,
        isCached = { id -> viewModel.isVoicePreviewCached(id, settings.targetLanguageCode) },
        onLoadCatalog = { force -> viewModel.loadVoiceCatalog(force) },
        onSelectVoice = { id -> viewModel.selectVoice(id) },
        onTogglePreview = { id -> viewModel.toggleVoicePreview(id) },
        onStopPreview = viewModel::stopVoicePreview,
        onClearPreviewError = viewModel::clearVoicePreviewError,
        onDismiss = { showVoicePicker = false },
    )
}
