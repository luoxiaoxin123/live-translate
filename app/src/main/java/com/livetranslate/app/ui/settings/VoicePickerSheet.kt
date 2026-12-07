package com.livetranslate.app.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.livetranslate.app.R
import com.livetranslate.app.data.SupportedLanguages
import com.livetranslate.app.data.UserSettings
import com.livetranslate.app.live.PrebuiltVoice
import com.livetranslate.app.live.VoiceCatalogClient
import com.livetranslate.app.live.VoiceGenderFilter
import com.livetranslate.app.live.VoicePreviewState
import com.livetranslate.app.live.VoiceScopeFilter
import com.livetranslate.app.ui.components.ChoicePill
import com.livetranslate.app.ui.components.TinyBadge
import com.livetranslate.app.ui.theme.StatusColors
import top.yukonga.miuix.kmp.basic.BasicComponent
import top.yukonga.miuix.kmp.basic.BasicComponentDefaults
import top.yukonga.miuix.kmp.basic.HorizontalDivider
import top.yukonga.miuix.kmp.basic.Icon
import top.yukonga.miuix.kmp.basic.IconButton
import top.yukonga.miuix.kmp.basic.InfiniteProgressIndicator
import top.yukonga.miuix.kmp.basic.TabRowWithContour
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.basic.TextButton
import top.yukonga.miuix.kmp.basic.TextField
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.Close1
import top.yukonga.miuix.kmp.icon.symbol.Ok
import top.yukonga.miuix.kmp.icon.symbol.Play
import top.yukonga.miuix.kmp.icon.symbol.Refresh
import top.yukonga.miuix.kmp.icon.symbol.Search
import top.yukonga.miuix.kmp.icon.symbol.SearchBoxClear
import top.yukonga.miuix.kmp.symbol.rememberSymbolPainter
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.utils.overScrollVertical
import top.yukonga.miuix.kmp.window.WindowBottomSheet

/**
 * Pure MIUIX voice catalog picker and live audition sheet backed by
 * [WindowBottomSheet]. Kept unconditionally in composition for smooth
 * HyperOS sheet enter/exit motion.
 */
@Composable
fun VoicePickerSheet(
    show: Boolean,
    selectedVoiceName: String,
    targetLanguageCode: String,
    sessionRunning: Boolean,
    catalogState: VoiceCatalogUiState,
    previewState: VoicePreviewState,
    previewCacheRevision: Int,
    isCached: (String) -> Boolean,
    onLoadCatalog: (forceRefresh: Boolean) -> Unit,
    onSelectVoice: (String) -> Unit,
    onTogglePreview: (String) -> Unit,
    onStopPreview: () -> Unit,
    onClearPreviewError: () -> Unit,
    onDismiss: () -> Unit,
) {
    var searchQuery by remember { mutableStateOf("") }
    var scopeFilter by remember { mutableStateOf(VoiceScopeFilter.ALL) }
    var genderFilter by remember { mutableStateOf(VoiceGenderFilter.ANY) }

    LaunchedEffect(show) {
        if (show) {
            onLoadCatalog(false)
        } else {
            onStopPreview()
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            onStopPreview()
        }
    }

    val filteredVoices = remember(
        catalogState.voices,
        searchQuery,
        scopeFilter,
        genderFilter,
        targetLanguageCode,
    ) {
        VoiceCatalogClient.filterVoices(
            voices = catalogState.voices,
            query = searchQuery,
            scope = scopeFilter,
            gender = genderFilter,
            targetLanguageCode = targetLanguageCode,
        )
    }

    val trimmedQuery = searchQuery.trim()
    val hasExactMatch = remember(catalogState.voices, trimmedQuery) {
        trimmedQuery.isNotEmpty() &&
            catalogState.voices.any { it.id.equals(trimmedQuery, ignoreCase = true) }
    }
    val customQueryUnsupported = UserSettings.isUnsupportedCustomVoiceId(trimmedQuery)
    val targetLangLabel = stringResource(SupportedLanguages.labelResOf(targetLanguageCode))
    val scopeTabs = listOf(
        stringResource(R.string.voice_filter_all),
        stringResource(R.string.voice_filter_target_lang, targetLangLabel),
        stringResource(R.string.voice_filter_featured),
    )

    WindowBottomSheet(
        show = show,
        title = stringResource(R.string.voice_picker_title),
        startAction = {
            IconButton(
                onClick = {
                    onStopPreview()
                    onDismiss()
                },
            ) {
                Icon(
                    painter = rememberSymbolPainter(MiuixIcons.Symbol.Close1),
                    contentDescription = stringResource(R.string.update_cancel),
                    tint = MiuixTheme.colorScheme.onSurface,
                )
            }
        },
        endAction = {
            if (catalogState.loading) {
                Box(
                    modifier = Modifier.size(40.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    InfiniteProgressIndicator(
                        color = MiuixTheme.colorScheme.primary,
                        size = 20.dp,
                    )
                }
            } else {
                IconButton(onClick = { onLoadCatalog(true) }) {
                    Icon(
                        painter = rememberSymbolPainter(MiuixIcons.Symbol.Refresh),
                        contentDescription = stringResource(R.string.voice_catalog_refresh),
                        tint = MiuixTheme.colorScheme.primary,
                    )
                }
            }
        },
        onDismissRequest = {
            onStopPreview()
            onDismiss()
        },
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            val statusText = when {
                catalogState.loading -> stringResource(R.string.voice_catalog_loading)
                catalogState.fromRemote -> stringResource(
                    R.string.voice_catalog_count_online,
                    catalogState.voices.size,
                )
                else -> stringResource(
                    R.string.voice_catalog_count_offline,
                    catalogState.voices.size,
                )
            }
            Text(
                text = statusText,
                style = MiuixTheme.textStyles.footnote1,
                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
            )

            if (sessionRunning) {
                Text(
                    text = stringResource(R.string.setup_change_next_session_hint),
                    style = MiuixTheme.textStyles.footnote1,
                    color = StatusColors.warning(),
                )
            }

            TextField(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                modifier = Modifier.fillMaxWidth(),
                label = stringResource(R.string.voice_picker_search_hint),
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

            TabRowWithContour(
                tabs = scopeTabs,
                selectedTabIndex = scopeFilter.ordinal,
                onTabSelected = { idx ->
                    scopeFilter = VoiceScopeFilter.entries[idx]
                },
                modifier = Modifier.fillMaxWidth(),
            )

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                ChoicePill(
                    label = stringResource(R.string.voice_gender_any),
                    selected = genderFilter == VoiceGenderFilter.ANY,
                    onClick = { genderFilter = VoiceGenderFilter.ANY },
                )
                ChoicePill(
                    label = stringResource(R.string.voice_gender_female),
                    selected = genderFilter == VoiceGenderFilter.FEMALE,
                    onClick = { genderFilter = VoiceGenderFilter.FEMALE },
                )
                ChoicePill(
                    label = stringResource(R.string.voice_gender_male),
                    selected = genderFilter == VoiceGenderFilter.MALE,
                    onClick = { genderFilter = VoiceGenderFilter.MALE },
                )
                ChoicePill(
                    label = stringResource(R.string.voice_gender_neutral),
                    selected = genderFilter == VoiceGenderFilter.NEUTRAL,
                    onClick = { genderFilter = VoiceGenderFilter.NEUTRAL },
                )
            }

            Text(
                text = stringResource(R.string.voice_preview_hint, targetLangLabel),
                style = MiuixTheme.textStyles.footnote2,
                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
            )

            if (!catalogState.loading && !catalogState.error.isNullOrBlank()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(StatusColors.warningContainer())
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = stringResource(R.string.voice_catalog_error_banner, catalogState.error),
                        style = MiuixTheme.textStyles.footnote1,
                        color = StatusColors.warning(),
                        modifier = Modifier.weight(1f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    TextButton(
                        text = stringResource(R.string.action_retry),
                        onClick = { onLoadCatalog(true) },
                    )
                }
            }

            if (previewState is VoicePreviewState.Error) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(StatusColors.dangerContainer())
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = stringResource(
                            R.string.voice_preview_failed,
                            previewState.voiceId,
                            previewState.message,
                        ),
                        style = MiuixTheme.textStyles.footnote1,
                        color = StatusColors.danger(),
                        modifier = Modifier.weight(1f),
                        maxLines = 3,
                        overflow = TextOverflow.Ellipsis,
                    )
                    IconButton(
                        onClick = onClearPreviewError,
                        minWidth = 28.dp,
                        minHeight = 28.dp,
                    ) {
                        Icon(
                            painter = rememberSymbolPainter(MiuixIcons.Symbol.Close1),
                            contentDescription = stringResource(R.string.action_clear),
                            tint = StatusColors.danger(),
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }

            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 180.dp, max = 420.dp)
                    .overScrollVertical(),
                overscrollEffect = null,
            ) {
                if (trimmedQuery.isEmpty()) {
                    item(key = "__default_instant_match__") {
                        val isDefaultSelected = selectedVoiceName.isBlank()
                        val primaryColor = MiuixTheme.colorScheme.primary
                        BasicComponent(
                            title = stringResource(R.string.voice_default_label),
                            titleColor = if (isDefaultSelected) {
                                BasicComponentDefaults.titleColor(color = primaryColor)
                            } else {
                                BasicComponentDefaults.titleColor()
                            },
                            summary = stringResource(R.string.voice_default_summary),
                            insideMargin = PaddingValues(horizontal = 4.dp, vertical = 12.dp),
                            endActions = {
                                if (isDefaultSelected) {
                                    Icon(
                                        painter = rememberSymbolPainter(MiuixIcons.Symbol.Ok),
                                        contentDescription = stringResource(R.string.subtitle_selected),
                                        modifier = Modifier.size(18.dp),
                                        tint = primaryColor,
                                    )
                                }
                            },
                            onClick = {
                                onStopPreview()
                                onSelectVoice("")
                                onDismiss()
                            },
                        )
                        HorizontalDivider()
                    }
                }

                if (trimmedQuery.isNotEmpty() && !hasExactMatch) {
                    item(key = "__manual_custom_query__") {
                        if (customQueryUnsupported) {
                            Text(
                                text = stringResource(R.string.voice_custom_id_unsupported),
                                style = MiuixTheme.textStyles.footnote1,
                                color = StatusColors.danger(),
                                modifier = Modifier.padding(vertical = 10.dp),
                            )
                        } else {
                            BasicComponent(
                                title = stringResource(R.string.voice_use_manual, trimmedQuery),
                                titleColor = BasicComponentDefaults.titleColor(
                                    color = MiuixTheme.colorScheme.primary,
                                ),
                                summary = stringResource(R.string.voice_use_manual_hint),
                                insideMargin = PaddingValues(horizontal = 4.dp, vertical = 10.dp),
                                endActions = {
                                    VoicePreviewButton(
                                        voiceId = trimmedQuery,
                                        previewState = previewState,
                                        onClick = { onTogglePreview(trimmedQuery) },
                                    )
                                },
                                onClick = {
                                    onStopPreview()
                                    onSelectVoice(trimmedQuery)
                                    onDismiss()
                                },
                            )
                            HorizontalDivider()
                        }
                    }
                }

                if (filteredVoices.isEmpty()) {
                    item(key = "__empty__") {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 28.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Text(
                                text = stringResource(R.string.voice_picker_empty),
                                style = MiuixTheme.textStyles.body2,
                                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                            )
                            if (scopeFilter != VoiceScopeFilter.ALL ||
                                genderFilter != VoiceGenderFilter.ANY ||
                                searchQuery.isNotEmpty()
                            ) {
                                TextButton(
                                    text = stringResource(R.string.voice_filter_reset),
                                    onClick = {
                                        searchQuery = ""
                                        scopeFilter = VoiceScopeFilter.ALL
                                        genderFilter = VoiceGenderFilter.ANY
                                    },
                                )
                            }
                        }
                    }
                } else {
                    items(
                        items = filteredVoices,
                        key = { it.id.lowercase() },
                    ) { voice ->
                        val selected = selectedVoiceName.equals(voice.id, ignoreCase = true)
                        val cached = remember(voice.id, targetLanguageCode, previewCacheRevision) {
                            isCached(voice.id)
                        }
                        VoiceRow(
                            voice = voice,
                            selected = selected,
                            cached = cached,
                            previewState = previewState,
                            onSelect = {
                                onStopPreview()
                                onSelectVoice(voice.id)
                                onDismiss()
                            },
                            onTogglePreview = { onTogglePreview(voice.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun VoiceRow(
    voice: PrebuiltVoice,
    selected: Boolean,
    cached: Boolean,
    previewState: VoicePreviewState,
    onSelect: () -> Unit,
    onTogglePreview: () -> Unit,
) {
    val localizedMeta = formatVoiceMetadata(voice)
    val scheme = MiuixTheme.colorScheme
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(onClick = onSelect)
            .padding(horizontal = 4.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val title = if (voice.displayName.equals(voice.id, ignoreCase = true)) {
                    voice.displayName
                } else {
                    "${voice.displayName} (${voice.id})"
                }
                Text(
                    text = title,
                    style = MiuixTheme.textStyles.headline1,
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                    color = if (selected) scheme.primary else scheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (voice.featured) {
                    TinyBadge(
                        text = stringResource(R.string.voice_badge_featured),
                        fg = scheme.primary,
                        bg = scheme.primary.copy(alpha = 0.14f),
                    )
                }
                if (cached) {
                    TinyBadge(
                        text = stringResource(R.string.voice_badge_cached),
                        fg = StatusColors.success(),
                        bg = StatusColors.successContainer(),
                    )
                }
            }
            if (localizedMeta.isNotBlank()) {
                Text(
                    text = localizedMeta,
                    style = MiuixTheme.textStyles.body2,
                    color = scheme.onSurfaceVariantSummary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (voice.description.isNotBlank()) {
                Text(
                    text = voice.description,
                    style = MiuixTheme.textStyles.footnote1,
                    color = scheme.onSurfaceVariantSummary.copy(alpha = 0.85f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        if (selected) {
            Icon(
                painter = rememberSymbolPainter(MiuixIcons.Symbol.Ok),
                contentDescription = stringResource(R.string.subtitle_selected),
                modifier = Modifier.size(18.dp),
                tint = scheme.primary,
            )
            Spacer(modifier = Modifier.width(2.dp))
        }

        VoicePreviewButton(
            voiceId = voice.id,
            previewState = previewState,
            onClick = onTogglePreview,
        )
    }
}

@Composable
fun VoicePreviewButton(
    voiceId: String,
    previewState: VoicePreviewState,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scheme = MiuixTheme.colorScheme
    val isLoading = previewState is VoicePreviewState.Loading &&
        previewState.voiceId.equals(voiceId, ignoreCase = true)
    val isPlaying = previewState is VoicePreviewState.Playing &&
        previewState.voiceId.equals(voiceId, ignoreCase = true)

    IconButton(
        onClick = onClick,
        backgroundColor = if (isPlaying || isLoading) {
            scheme.primary.copy(alpha = 0.16f)
        } else {
            scheme.secondaryContainer
        },
        cornerRadius = 18.dp,
        minWidth = 36.dp,
        minHeight = 36.dp,
        modifier = modifier.clip(CircleShape),
    ) {
        when {
            isLoading -> InfiniteProgressIndicator(
                color = scheme.primary,
                size = 16.dp,
                strokeWidth = 2.dp,
            )
            isPlaying -> {
                val stopDesc = stringResource(R.string.voice_preview_stop)
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .clip(RoundedCornerShape(2.5.dp))
                        .background(scheme.primary)
                        .semantics { contentDescription = stopDesc },
                )
            }
            else -> Icon(
                painter = rememberSymbolPainter(MiuixIcons.Symbol.Play),
                contentDescription = stringResource(R.string.voice_preview_play),
                tint = scheme.onSecondaryContainer,
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

@Composable
fun formatVoiceMetadata(voice: PrebuiltVoice): String {
    val genderLabel = when (voice.gender.lowercase()) {
        "female" -> stringResource(R.string.voice_gender_female)
        "male" -> stringResource(R.string.voice_gender_male)
        "neutral" -> stringResource(R.string.voice_gender_neutral)
        else -> voice.gender
    }
    val pitchLabel = when (voice.pitch.lowercase()) {
        "low" -> stringResource(R.string.voice_pitch_low)
        "medium" -> stringResource(R.string.voice_pitch_medium)
        "high" -> stringResource(R.string.voice_pitch_high)
        else -> voice.pitch
    }
    return buildList {
        if (voice.languageCode.isNotBlank()) add(voice.languageCode)
        if (voice.accent.isNotBlank()) add(voice.accent)
        if (genderLabel.isNotBlank()) add(genderLabel)
        if (pitchLabel.isNotBlank()) add(pitchLabel)
        if (voice.persona.isNotBlank()) add(voice.persona)
        if (voice.context.isNotBlank()) add(voice.context)
    }.joinToString(" · ")
}
