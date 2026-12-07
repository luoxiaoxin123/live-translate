package com.livetranslate.app.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.theme.darkColorScheme
import top.yukonga.miuix.kmp.theme.lightColorScheme

/**
 * Semantic status colors that MIUIX's default color scheme does not define as
 * dedicated roles. Brand/primary/surface/divider colors always come directly
 * from [MiuixTheme.colorScheme].
 */
object StatusColors {
    @Composable
    fun success(): Color = if (isSystemInDarkTheme()) Color(0xFF34D399) else Color(0xFF0F9F6E)

    @Composable
    fun successContainer(): Color = success().copy(alpha = if (isSystemInDarkTheme()) 0.20f else 0.14f)

    @Composable
    fun warning(): Color = if (isSystemInDarkTheme()) Color(0xFFFBBF24) else Color(0xFFD97706)

    @Composable
    fun warningContainer(): Color = warning().copy(alpha = if (isSystemInDarkTheme()) 0.20f else 0.14f)

    @Composable
    fun danger(): Color = if (isSystemInDarkTheme()) Color(0xFFF87171) else Color(0xFFE94634)

    @Composable
    fun dangerContainer(): Color = danger().copy(alpha = if (isSystemInDarkTheme()) 0.20f else 0.12f)
}

@Composable
fun AppTheme(content: @Composable () -> Unit) {
    val colors = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()
    MiuixTheme(colors = colors, content = content)
}
