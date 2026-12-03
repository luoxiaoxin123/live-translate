package com.livetranslate.app.data

enum class TranslationProvider {
    GEMINI,
    DOUBAO,
    QWEN,
    QWEN_AUDIO;

    companion object {
        fun fromStorage(v: String?): TranslationProvider =
            entries.firstOrNull { it.name == v } ?: GEMINI
    }
}
