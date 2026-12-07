package com.livetranslate.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.livetranslate.app.ui.theme.StatusColors
import top.yukonga.miuix.kmp.basic.Card
import top.yukonga.miuix.kmp.basic.CardDefaults
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.theme.MiuixTheme

/**
 * Standard grouped MIUIX card with the canonical 12.dp horizontal page inset.
 * Uses [CardDefaults.defaultColors] (`surfaceContainer`) and squircle corners.
 */
@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    insideMargin: PaddingValues = CardDefaults.InsideMargin,
    content: @Composable ColumnScope.() -> Unit,
) {
    Card(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp),
        insideMargin = insideMargin,
        colors = CardDefaults.defaultColors(),
        cornerRadius = CardDefaults.CornerRadius,
        content = content,
    )
}

@Composable
fun StatusPill(
    label: String,
    tone: StatusTone,
    modifier: Modifier = Modifier,
) {
    val scheme = MiuixTheme.colorScheme
    val (bg, fg, dot) = when (tone) {
        StatusTone.Idle -> Triple(
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
            scheme.onSurfaceVariantActions,
        )
        StatusTone.Working -> Triple(
            scheme.primary.copy(alpha = 0.14f),
            scheme.primary,
            scheme.primary,
        )
        StatusTone.Ok -> Triple(
            StatusColors.successContainer(),
            StatusColors.success(),
            StatusColors.success(),
        )
        StatusTone.Error -> Triple(
            StatusColors.dangerContainer(),
            StatusColors.danger(),
            StatusColors.danger(),
        )
        StatusTone.Warn -> Triple(
            StatusColors.warningContainer(),
            StatusColors.warning(),
            StatusColors.warning(),
        )
    }
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(bg)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .clip(CircleShape)
                .background(dot),
        )
        Text(
            text = label,
            color = fg,
            style = MiuixTheme.textStyles.footnote1,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
    }
}

enum class StatusTone { Idle, Working, Ok, Error, Warn }

/**
 * Compact MIUIX-styled capsule pill for filters and one-tap preset selection.
 */
@Composable
fun ChoicePill(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null,
) {
    val scheme = MiuixTheme.colorScheme
    val bg = if (selected) scheme.primary else scheme.secondaryContainer
    val fg = if (selected) scheme.onPrimary else scheme.onSecondaryContainer
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(bg)
            .clickable(onClick = onClick)
            .padding(
                start = 12.dp,
                end = if (trailing != null) 6.dp else 12.dp,
                top = 6.dp,
                bottom = 6.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = label,
            modifier = Modifier.widthIn(max = 180.dp),
            style = MiuixTheme.textStyles.footnote1,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        trailing?.invoke()
    }
}

@Composable
fun TinyBadge(
    text: String,
    fg: Color,
    bg: Color,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(6.dp))
            .background(bg)
            .padding(horizontal = 5.dp, vertical = 1.dp),
    ) {
        Text(
            text = text,
            style = MiuixTheme.textStyles.footnote2,
            fontWeight = FontWeight.Medium,
            color = fg,
            maxLines = 1,
        )
    }
}
