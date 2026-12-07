package com.livetranslate.app.ui.subtitle

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.livetranslate.app.R
import com.livetranslate.app.data.PromptPreset
import com.livetranslate.app.data.UserSettings
import com.livetranslate.app.ui.components.ChoicePill
import com.livetranslate.app.ui.theme.StatusColors
import top.yukonga.miuix.kmp.basic.Button
import top.yukonga.miuix.kmp.basic.ButtonDefaults
import top.yukonga.miuix.kmp.basic.Icon
import top.yukonga.miuix.kmp.basic.IconButton
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.basic.TextButton
import top.yukonga.miuix.kmp.basic.TextField
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.Close1
import top.yukonga.miuix.kmp.icon.symbol.Ok
import top.yukonga.miuix.kmp.symbol.rememberSymbolPainter
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.window.WindowBottomSheet
import top.yukonga.miuix.kmp.window.WindowDialog

/**
 * MIUIX bottom sheet for editing the plain-text `systemInstruction` prompt
 * and managing reusable scenario presets.
 *
 * Kept unconditionally in composition so [WindowBottomSheet] and [WindowDialog]
 * can play their native HyperOS enter/exit transitions cleanly.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PromptGlossarySheet(
    show: Boolean,
    currentInstruction: String,
    presets: List<PromptPreset>,
    sessionRunning: Boolean,
    onSaveInstruction: (String) -> Unit,
    onSavePreset: (name: String, text: String) -> Unit,
    onApplyPreset: (PromptPreset) -> Unit,
    onDeletePreset: (id: String) -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember { mutableStateOf(currentInstruction) }
    var showSavePresetDialog by remember { mutableStateOf(false) }
    var presetNameDraft by remember { mutableStateOf("") }
    var pendingDeletePreset by remember { mutableStateOf<PromptPreset?>(null) }

    LaunchedEffect(show) {
        if (show) {
            draft = currentInstruction
        } else {
            showSavePresetDialog = false
            pendingDeletePreset = null
        }
    }

    val maxChars = UserSettings.Defaults.MAX_SYSTEM_INSTRUCTION_CHARS
    val matchedDraftPreset = remember(presets, draft) {
        PromptPreset.findMatching(presets, draft)
    }

    WindowBottomSheet(
        show = show,
        title = stringResource(R.string.subtitle_glossary_sheet_title),
        startAction = {
            IconButton(onClick = onDismiss) {
                Icon(
                    painter = rememberSymbolPainter(MiuixIcons.Symbol.Close1),
                    contentDescription = stringResource(R.string.update_cancel),
                    tint = MiuixTheme.colorScheme.onSurface,
                )
            }
        },
        endAction = {
            IconButton(
                onClick = {
                    onSaveInstruction(draft)
                    onDismiss()
                },
            ) {
                Icon(
                    painter = rememberSymbolPainter(MiuixIcons.Symbol.Ok),
                    contentDescription = stringResource(R.string.action_save),
                    tint = MiuixTheme.colorScheme.primary,
                )
            }
        },
        onDismissRequest = onDismiss,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                text = stringResource(R.string.subtitle_glossary_desc),
                style = MiuixTheme.textStyles.body2,
                color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
            )

            if (sessionRunning) {
                Text(
                    text = stringResource(R.string.setup_change_next_session_hint),
                    style = MiuixTheme.textStyles.footnote1,
                    color = StatusColors.warning(),
                )
            }

            if (presets.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = stringResource(
                                R.string.prompt_presets_header,
                                presets.size,
                                PromptPreset.MAX_PRESETS,
                            ),
                            style = MiuixTheme.textStyles.footnote1,
                            fontWeight = FontWeight.Medium,
                            color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                        )
                        Text(
                            text = stringResource(R.string.prompt_presets_tap_hint),
                            style = MiuixTheme.textStyles.footnote2,
                            color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                        )
                    }

                    FlowRow(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        presets.forEach { preset ->
                            val selected = matchedDraftPreset?.id == preset.id
                            val iconTint = if (selected) {
                                MiuixTheme.colorScheme.onPrimary.copy(alpha = 0.85f)
                            } else {
                                MiuixTheme.colorScheme.onSurfaceVariantActions
                            }
                            ChoicePill(
                                label = preset.name,
                                selected = selected,
                                onClick = {
                                    draft = preset.text
                                    onApplyPreset(preset)
                                },
                                trailing = {
                                    Box(
                                        modifier = Modifier
                                            .size(20.dp)
                                            .clip(CircleShape)
                                            .clickable { pendingDeletePreset = preset },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(
                                            painter = rememberSymbolPainter(MiuixIcons.Symbol.Close1),
                                            contentDescription = stringResource(
                                                R.string.prompt_preset_delete_cd,
                                                preset.name,
                                            ),
                                            modifier = Modifier.size(12.dp),
                                            tint = iconTint,
                                        )
                                    }
                                },
                            )
                        }
                    }
                }
            }

            TextField(
                value = draft,
                onValueChange = { next ->
                    draft = if (next.length <= maxChars) next else next.take(maxChars)
                },
                modifier = Modifier.fillMaxWidth(),
                label = stringResource(R.string.subtitle_glossary_placeholder),
                useLabelAsPlaceholder = true,
                minLines = 4,
                maxLines = 8,
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(R.string.subtitle_glossary_length_hint),
                    style = MiuixTheme.textStyles.footnote2,
                    color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                    modifier = Modifier.weight(1f),
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "${draft.length} / $maxChars",
                    style = MiuixTheme.textStyles.footnote2,
                    color = MiuixTheme.colorScheme.onSurfaceVariantSummary,
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                TextButton(
                    text = stringResource(R.string.action_clear),
                    onClick = {
                        draft = ""
                        onSaveInstruction("")
                    },
                    enabled = draft.isNotBlank() || currentInstruction.isNotBlank(),
                    modifier = Modifier.weight(1f),
                )
                TextButton(
                    text = stringResource(R.string.prompt_preset_save_btn),
                    onClick = {
                        presetNameDraft = matchedDraftPreset?.name.orEmpty()
                        showSavePresetDialog = true
                    },
                    enabled = draft.isNotBlank(),
                    modifier = Modifier.weight(1.25f),
                )
            }

            Button(
                onClick = {
                    onSaveInstruction(draft)
                    onDismiss()
                },
                modifier = Modifier.fillMaxWidth(),
                colors = ButtonDefaults.buttonColorsPrimary(),
            ) {
                Text(
                    text = stringResource(R.string.action_save),
                    style = MiuixTheme.textStyles.button,
                    fontWeight = FontWeight.SemiBold,
                    color = MiuixTheme.colorScheme.onPrimary,
                )
            }
        }
    }

    val normalizedName = PromptPreset.normalizeName(presetNameDraft)
    val willOverwrite = remember(presets, normalizedName) {
        PromptPreset.hasName(presets, normalizedName)
    }
    val atCapacityForNew = presets.size >= PromptPreset.MAX_PRESETS && !willOverwrite
    val canConfirmSavePreset = normalizedName.isNotEmpty() && draft.isNotBlank() && !atCapacityForNew

    WindowDialog(
        show = showSavePresetDialog,
        title = stringResource(R.string.prompt_preset_save_title),
        summary = stringResource(R.string.prompt_preset_save_summary),
        onDismissRequest = { showSavePresetDialog = false },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            TextField(
                value = presetNameDraft,
                onValueChange = { next ->
                    presetNameDraft = next.take(PromptPreset.MAX_NAME_CHARS)
                },
                modifier = Modifier.fillMaxWidth(),
                label = stringResource(R.string.prompt_preset_name_hint),
                useLabelAsPlaceholder = true,
                singleLine = true,
            )
            if (willOverwrite) {
                Text(
                    text = stringResource(R.string.prompt_preset_overwrite_hint, normalizedName),
                    style = MiuixTheme.textStyles.footnote1,
                    color = MiuixTheme.colorScheme.primary,
                )
            } else if (atCapacityForNew) {
                Text(
                    text = stringResource(R.string.prompt_preset_limit_hint, PromptPreset.MAX_PRESETS),
                    style = MiuixTheme.textStyles.footnote1,
                    color = StatusColors.danger(),
                )
            }
            Spacer(modifier = Modifier.height(2.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                TextButton(
                    text = stringResource(R.string.update_cancel),
                    onClick = { showSavePresetDialog = false },
                    modifier = Modifier.weight(1f),
                )
                TextButton(
                    text = stringResource(
                        if (willOverwrite) R.string.prompt_preset_update_action else R.string.action_save,
                    ),
                    onClick = {
                        onSavePreset(normalizedName, draft)
                        showSavePresetDialog = false
                    },
                    enabled = canConfirmSavePreset,
                    modifier = Modifier.weight(1f),
                    colors = ButtonDefaults.textButtonColorsPrimary(),
                )
            }
        }
    }

    val deleteTarget = pendingDeletePreset
    WindowDialog(
        show = deleteTarget != null,
        title = stringResource(R.string.prompt_preset_delete_title),
        summary = deleteTarget?.let {
            stringResource(R.string.prompt_preset_delete_summary, it.name)
        },
        onDismissRequest = { pendingDeletePreset = null },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            TextButton(
                text = stringResource(R.string.update_cancel),
                onClick = { pendingDeletePreset = null },
                modifier = Modifier.weight(1f),
            )
            TextButton(
                text = stringResource(R.string.action_delete),
                onClick = {
                    deleteTarget?.let { onDeletePreset(it.id) }
                    pendingDeletePreset = null
                },
                modifier = Modifier.weight(1f),
                colors = ButtonDefaults.textButtonColors(
                    textColor = StatusColors.danger(),
                ),
            )
        }
    }
}
