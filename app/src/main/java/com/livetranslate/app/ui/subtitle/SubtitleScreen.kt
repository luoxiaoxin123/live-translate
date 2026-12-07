package com.livetranslate.app.ui.subtitle

import androidx.compose.foundation.Image
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.livetranslate.app.R
import com.livetranslate.app.data.AudioSourceMode
import com.livetranslate.app.data.LanguageOption
import com.livetranslate.app.data.PromptPreset
import com.livetranslate.app.data.SupportedLanguages
import com.livetranslate.app.data.UserSettings
import com.livetranslate.app.service.SessionBus
import com.livetranslate.app.ui.components.ChoicePill
import com.livetranslate.app.ui.components.SectionCard
import com.livetranslate.app.ui.components.StatusPill
import com.livetranslate.app.ui.components.StatusTone
import top.yukonga.miuix.kmp.basic.BasicComponent
import top.yukonga.miuix.kmp.basic.BasicComponentDefaults
import top.yukonga.miuix.kmp.basic.Button
import top.yukonga.miuix.kmp.basic.ButtonDefaults
import top.yukonga.miuix.kmp.basic.HorizontalDivider
import top.yukonga.miuix.kmp.basic.Icon
import top.yukonga.miuix.kmp.basic.IconButton
import top.yukonga.miuix.kmp.basic.MiuixScrollBehavior
import top.yukonga.miuix.kmp.basic.Scaffold
import top.yukonga.miuix.kmp.basic.SmallTitle
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.basic.TextField
import top.yukonga.miuix.kmp.basic.TopAppBar
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.Close1
import top.yukonga.miuix.kmp.icon.symbol.Next
import top.yukonga.miuix.kmp.icon.symbol.Ok
import top.yukonga.miuix.kmp.icon.symbol.Search
import top.yukonga.miuix.kmp.icon.symbol.SearchBoxClear
import top.yukonga.miuix.kmp.preference.ArrowPreference
import top.yukonga.miuix.kmp.preference.RadioButtonLocation
import top.yukonga.miuix.kmp.preference.RadioButtonPreference
import top.yukonga.miuix.kmp.symbol.SymbolWeights
import top.yukonga.miuix.kmp.symbol.rememberSymbolPainter
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.utils.overScrollVertical
import top.yukonga.miuix.kmp.utils.scrollEndHaptic
import top.yukonga.miuix.kmp.window.WindowBottomSheet

@Composable
fun SubtitleScreen(
    modifier: Modifier = Modifier,
    bottomBarPadding: PaddingValues,
    settings: UserSettings,
    session: SessionBus.UiState,
    exportMessage: String?,
    onTargetLanguage: (String) -> Unit,
    onSystemInstruction: (String) -> Unit,
    onSavePromptPreset: (name: String, text: String) -> Unit,
    onApplyPromptPreset: (PromptPreset) -> Unit,
    onDeletePromptPreset: (id: String) -> Unit,
    onAudioSource: (AudioSourceMode) -> Unit,
    onStart: () -> Unit,
    onStop: () -> Unit,
    onExport: () -> Unit,
    canDrawOverlays: Boolean,
) {
    val running = session.status == SessionBus.Status.Running ||
        session.status == SessionBus.Status.Starting

    var showTargetPicker by remember { mutableStateOf(false) }
    var showGlossarySheet by remember { mutableStateOf(false) }

    val scrollBehavior = MiuixScrollBehavior()

    val (statusLabel, tone) = when (session.status) {
        SessionBus.Status.Idle -> stringResource(R.string.status_idle) to StatusTone.Idle
        SessionBus.Status.Starting -> stringResource(R.string.status_starting) to StatusTone.Working
        SessionBus.Status.Running -> stringResource(R.string.status_running) to StatusTone.Ok
        SessionBus.Status.Error -> stringResource(R.string.status_error) to StatusTone.Error
        SessionBus.Status.Stopped -> stringResource(R.string.status_stopped) to StatusTone.Warn
    }

    val matchedPreset = remember(settings.promptPresets, settings.systemInstruction) {
        PromptPreset.findMatching(settings.promptPresets, settings.systemInstruction)
    }

    Scaffold(
        modifier = modifier.fillMaxSize(),
        topBar = {
            TopAppBar(
                title = stringResource(R.string.subtitle_title),
                subtitle = stringResource(R.string.subtitle_subtitle),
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
                top = innerPadding.calculateTopPadding() + 12.dp,
                bottom = bottomBarPadding.calculateBottomPadding() + 24.dp,
            ),
        ) {
            item(key = "hero") {
                SectionCard(
                    insideMargin = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(2.dp),
                            ) {
                                Text(
                                    text = stringResource(R.string.subtitle_hero_title),
                                    style = MiuixTheme.textStyles.title4,
                                    fontWeight = FontWeight.SemiBold,
                                )
                                Text(
                                    text = stringResource(
                                        if (running) {
                                            R.string.subtitle_hero_running
                                        } else {
                                            R.string.subtitle_hero_idle
                                        },
                                    ),
                                    style = MiuixTheme.textStyles.body2,
                                    color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                                )
                            }
                            StatusPill(label = statusLabel, tone = tone)
                        }

                        if (session.message.isNotBlank()) {
                            Text(
                                text = session.message,
                                style = MiuixTheme.textStyles.body2,
                                color = MiuixTheme.colorScheme.onSurfaceSecondary,
                                maxLines = 3,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }

                        Button(
                            onClick = { if (running) onStop() else onStart() },
                            modifier = Modifier.fillMaxWidth(),
                            colors = if (running) {
                                ButtonDefaults.buttonColors()
                            } else {
                                ButtonDefaults.buttonColorsPrimary()
                            },
                        ) {
                            Text(
                                text = stringResource(
                                    if (running) R.string.subtitle_stop else R.string.subtitle_start,
                                ),
                                style = MiuixTheme.textStyles.button,
                                fontWeight = FontWeight.SemiBold,
                                color = if (running) {
                                    MiuixTheme.colorScheme.onSecondaryContainer
                                } else {
                                    MiuixTheme.colorScheme.onPrimary
                                },
                            )
                        }

                        if (!canDrawOverlays) {
                            Text(
                                text = stringResource(R.string.subtitle_need_overlay),
                                style = MiuixTheme.textStyles.footnote1,
                                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                            )
                        }
                    }
                }
            }

            item(key = "language") {
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.subtitle_language))
                SectionCard {
                    ArrowPreference(
                        title = stringResource(R.string.subtitle_target),
                        summary = stringResource(R.string.subtitle_target_hint),
                        endActions = {
                            Text(
                                text = stringResource(
                                    SupportedLanguages.labelResOf(settings.targetLanguageCode),
                                ),
                                style = MiuixTheme.textStyles.body2,
                                color = MiuixTheme.colorScheme.onSurfaceVariantActions,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        },
                        onClick = { showTargetPicker = true },
                    )
                }
            }

            item(key = "glossary") {
                val savedInstruction = settings.systemInstruction.trim()
                val singleLineSummary = remember(savedInstruction) {
                    savedInstruction.replace(Regex("\\s+"), " ")
                }
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.subtitle_glossary))
                SectionCard {
                    val arrowTint = MiuixTheme.colorScheme.onSurfaceVariantActions
                    val arrowFilter = remember(arrowTint) { ColorFilter.tint(arrowTint) }
                    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
                    BasicComponent(
                        endActions = {
                            if (savedInstruction.isNotEmpty()) {
                                Row(
                                    modifier = Modifier
                                        .padding(end = 8.dp)
                                        .align(Alignment.CenterVertically)
                                        .weight(1f, fill = false),
                                ) {
                                    Text(
                                        text = matchedPreset?.name
                                            ?: stringResource(R.string.subtitle_glossary_active),
                                        style = MiuixTheme.textStyles.body2,
                                        color = MiuixTheme.colorScheme.primary,
                                        fontWeight = FontWeight.Medium,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                            Image(
                                modifier = Modifier
                                    .size(width = 10.dp, height = 16.dp)
                                    .align(Alignment.CenterVertically)
                                    .wrapContentSize(unbounded = true)
                                    .size(width = 12.dp, height = 32.dp)
                                    .then(if (isRtl) Modifier.graphicsLayer { scaleX = -1f } else Modifier),
                                painter = rememberSymbolPainter(MiuixIcons.Symbol.Next, weight = SymbolWeights.Light),
                                contentDescription = null,
                                colorFilter = arrowFilter,
                            )
                        },
                        onClick = { showGlossarySheet = true },
                    ) {
                        Text(
                            text = stringResource(R.string.subtitle_glossary_row_title),
                            fontSize = MiuixTheme.textStyles.headline1.fontSize,
                            fontWeight = FontWeight.Medium,
                            color = MiuixTheme.colorScheme.onSurface,
                        )
                        Text(
                            text = if (singleLineSummary.isEmpty()) {
                                stringResource(R.string.subtitle_glossary_empty)
                            } else {
                                singleLineSummary
                            },
                            fontSize = MiuixTheme.textStyles.body2.fontSize,
                            color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }

                    if (settings.promptPresets.isNotEmpty()) {
                        HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .padding(horizontal = 16.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            ChoicePill(
                                label = stringResource(R.string.prompt_preset_none),
                                selected = savedInstruction.isEmpty(),
                                onClick = { onSystemInstruction("") },
                            )
                            settings.promptPresets.forEach { preset ->
                                ChoicePill(
                                    label = preset.name,
                                    selected = matchedPreset?.id == preset.id,
                                    onClick = { onApplyPromptPreset(preset) },
                                )
                            }
                        }
                    }
                }
            }

            item(key = "audio_source") {
                Spacer(modifier = Modifier.height(12.dp))
                SmallTitle(text = stringResource(R.string.subtitle_audio_source))
                SectionCard {
                    RadioButtonPreference(
                        title = stringResource(R.string.audio_source_media),
                        selected = settings.audioSourceMode == AudioSourceMode.MEDIA,
                        enabled = !running,
                        radioButtonLocation = RadioButtonLocation.End,
                        onClick = { onAudioSource(AudioSourceMode.MEDIA) },
                    )
                    RadioButtonPreference(
                        title = stringResource(R.string.audio_source_mic),
                        selected = settings.audioSourceMode == AudioSourceMode.MIC,
                        enabled = !running,
                        radioButtonLocation = RadioButtonLocation.End,
                        onClick = { onAudioSource(AudioSourceMode.MIC) },
                    )
                    RadioButtonPreference(
                        title = stringResource(R.string.audio_source_both),
                        selected = settings.audioSourceMode == AudioSourceMode.MEDIA_AND_MIC,
                        enabled = !running,
                        radioButtonLocation = RadioButtonLocation.End,
                        onClick = { onAudioSource(AudioSourceMode.MEDIA_AND_MIC) },
                    )
                }
            }

            if (session.outputPreview.isNotBlank() || session.inputPreview.isNotBlank()) {
                item(key = "preview") {
                    val hasBoth = session.inputPreview.isNotBlank() && session.outputPreview.isNotBlank()
                    Spacer(modifier = Modifier.height(12.dp))
                    SmallTitle(text = stringResource(R.string.subtitle_preview))
                    SectionCard(
                        insideMargin = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            if (session.inputPreview.isNotBlank()) {
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    if (hasBoth) {
                                        Text(
                                            text = stringResource(R.string.preview_source_label),
                                            style = MiuixTheme.textStyles.footnote2,
                                            fontWeight = FontWeight.Medium,
                                            color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                                        )
                                    }
                                    Text(
                                        text = session.inputPreview,
                                        style = MiuixTheme.textStyles.body2,
                                        color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                                    )
                                }
                            }
                            if (hasBoth) {
                                HorizontalDivider()
                            }
                            if (session.outputPreview.isNotBlank()) {
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    if (hasBoth) {
                                        Text(
                                            text = stringResource(R.string.preview_translation_label),
                                            style = MiuixTheme.textStyles.footnote2,
                                            fontWeight = FontWeight.Medium,
                                            color = MiuixTheme.colorScheme.primary,
                                        )
                                    }
                                    Text(
                                        text = session.outputPreview,
                                        style = MiuixTheme.textStyles.body1,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            if (session.canExport && !running) {
                item(key = "export") {
                    Spacer(modifier = Modifier.height(12.dp))
                    SectionCard(
                        insideMargin = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Button(
                                onClick = onExport,
                                modifier = Modifier.fillMaxWidth(),
                                colors = ButtonDefaults.buttonColorsPrimary(),
                            ) {
                                Text(
                                    text = stringResource(R.string.subtitle_export_md),
                                    style = MiuixTheme.textStyles.button,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MiuixTheme.colorScheme.onPrimary,
                                )
                            }
                            if (!exportMessage.isNullOrBlank()) {
                                Text(
                                    text = exportMessage,
                                    style = MiuixTheme.textStyles.body2,
                                    color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    TargetLanguageSheet(
        show = showTargetPicker,
        selectedCode = settings.targetLanguageCode,
        onSelect = { code ->
            onTargetLanguage(code)
            showTargetPicker = false
        },
        onDismiss = { showTargetPicker = false },
    )

    PromptGlossarySheet(
        show = showGlossarySheet,
        currentInstruction = settings.systemInstruction,
        presets = settings.promptPresets,
        sessionRunning = running,
        onSaveInstruction = onSystemInstruction,
        onSavePreset = onSavePromptPreset,
        onApplyPreset = onApplyPromptPreset,
        onDeletePreset = onDeletePromptPreset,
        onDismiss = { showGlossarySheet = false },
    )
}

@Composable
private fun TargetLanguageSheet(
    show: Boolean,
    selectedCode: String,
    onSelect: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    var searchQuery by remember { mutableStateOf("") }
    LaunchedEffect(show) {
        if (!show) searchQuery = ""
    }

    val allOptions: List<LanguageOption> = SupportedLanguages.targetOptions
    val filteredOptions = remember(searchQuery, allOptions) {
        val q = searchQuery.trim().lowercase()
        if (q.isEmpty()) {
            allOptions
        } else {
            allOptions.filter { opt ->
                opt.code.lowercase().contains(q) ||
                    context.getString(opt.labelRes).lowercase().contains(q)
            }
        }
    }

    WindowBottomSheet(
        show = show,
        title = stringResource(R.string.subtitle_pick_target),
        startAction = {
            IconButton(onClick = onDismiss) {
                Icon(
                    painter = rememberSymbolPainter(MiuixIcons.Symbol.Close1),
                    contentDescription = stringResource(R.string.update_cancel),
                    tint = MiuixTheme.colorScheme.onSurface,
                )
            }
        },
        onDismissRequest = onDismiss,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            TextField(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                modifier = Modifier.fillMaxWidth(),
                label = stringResource(R.string.subtitle_search_lang),
                useLabelAsPlaceholder = true,
                singleLine = true,
                leadingIcon = {
                    Icon(
                        painter = rememberSymbolPainter(MiuixIcons.Symbol.Search),
                        contentDescription = null,
                        modifier = Modifier
                            .padding(start = 12.dp)
                            .size(18.dp),
                        tint = MiuixTheme.colorScheme.onSurfaceVariantActions,
                    )
                },
                trailingIcon = if (searchQuery.isNotEmpty()) {
                    {
                        IconButton(onClick = { searchQuery = "" }) {
                            Icon(
                                painter = rememberSymbolPainter(MiuixIcons.Symbol.SearchBoxClear),
                                contentDescription = stringResource(R.string.action_clear),
                                modifier = Modifier.size(18.dp),
                                tint = MiuixTheme.colorScheme.onSurfaceVariantActions,
                            )
                        }
                    }
                } else {
                    null
                },
            )

            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 200.dp, max = 460.dp)
                    .overScrollVertical(),
                overscrollEffect = null,
            ) {
                items(
                    items = filteredOptions,
                    key = { it.code },
                ) { option ->
                    val selectedRow = option.code == selectedCode
                    val primaryColor = MiuixTheme.colorScheme.primary
                    BasicComponent(
                        title = stringResource(option.labelRes),
                        titleColor = if (selectedRow) {
                            BasicComponentDefaults.titleColor(color = primaryColor)
                        } else {
                            BasicComponentDefaults.titleColor()
                        },
                        summary = option.code,
                        insideMargin = PaddingValues(horizontal = 4.dp, vertical = 12.dp),
                        endActions = {
                            if (selectedRow) {
                                Icon(
                                    painter = rememberSymbolPainter(MiuixIcons.Symbol.Ok),
                                    contentDescription = stringResource(R.string.subtitle_selected),
                                    modifier = Modifier.size(18.dp),
                                    tint = primaryColor,
                                )
                            }
                        },
                        onClick = { onSelect(option.code) },
                    )
                }
            }
        }
    }
}
