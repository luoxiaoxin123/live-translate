package com.livetranslate.app.data

object DoubaoLanguages {
    // 指定音色 S2S：源语种支持 lang_20；目标语种仅 zh/en。
    val sourceOptions: List<Pair<String, String>> = listOf(
        "zh" to "中文", "en" to "英语", "ja" to "日语", "ko" to "韩语",
        "de" to "德语", "fr" to "法语", "es" to "西班牙语", "pt" to "葡萄牙语",
        "id" to "印尼语", "ru" to "俄语", "it" to "意大利语", "ar" to "阿拉伯语",
        "tr" to "土耳其语", "ms" to "马来语", "vi" to "越南语", "th" to "泰语",
        "nl" to "荷兰语", "ro" to "罗马尼亚语", "pl" to "波兰语", "cs" to "捷克语",
    )
    val targetOptions: List<Pair<String, String>> = listOf(
        "zh" to "中文", "en" to "英语",
    )

    // 通义同传目标语种。
    val qwenTargetOptions: List<Pair<String, String>> = listOf(
        "zh" to "中文", "en" to "英语", "ja" to "日语", "ko" to "韩语",
        "de" to "德语", "fr" to "法语", "es" to "西班牙语", "pt" to "葡萄牙语",
        "ru" to "俄语", "ar" to "阿拉伯语",
    )

    fun label(options: List<Pair<String, String>>, code: String): String =
        options.firstOrNull { it.first == code }?.second ?: code
}
