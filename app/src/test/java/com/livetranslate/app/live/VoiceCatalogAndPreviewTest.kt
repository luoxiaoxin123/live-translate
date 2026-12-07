package com.livetranslate.app.live

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceCatalogAndPreviewTest {
    @Test
    fun parseVoicesPageFiltersCustomVoicesAndSupportsBothCases() {
        val payload = """
            {
              "voices": [
                {
                  "type": "prompted",
                  "id": "voice_custom1",
                  "display_name": "My Prompted Voice"
                },
                {
                  "type": "replicated",
                  "id": "voice_custom2",
                  "display_name": "My Cloned Voice"
                },
                {
                  "id": "voicekey_stateless",
                  "display_name": "Stateless Key"
                },
                {
                  "type": "prebuilt",
                  "id": "Kore",
                  "display_name": "Kore",
                  "language_code": "en-US",
                  "accent": "American",
                  "gender": "female",
                  "pitch": "medium",
                  "description": "Clear and firm studio voice."
                },
                {
                  "type": "prebuilt",
                  "id": "atlas_zh",
                  "displayName": "Atlas",
                  "languageCode": "cmn-CN",
                  "gender": "MALE",
                  "pitch": "LOW",
                  "persona": "Narrator"
                }
              ],
              "next_page_token": "tok_2"
            }
        """.trimIndent()

        val page = VoiceCatalogClient.parseVoicesPage(payload)
        assertEquals("tok_2", page.nextPageToken)
        assertEquals(2, page.voices.size)
        assertEquals("Kore", page.voices[0].id)
        assertTrue(page.voices[0].featured)
        assertEquals("Firm", page.voices[0].persona) // filled from featured defaults
        assertEquals("atlas_zh", page.voices[1].id)
        assertEquals("Atlas", page.voices[1].displayName)
        assertEquals("cmn-CN", page.voices[1].languageCode)
        assertEquals("male", page.voices[1].gender)
        assertFalse(page.voices[1].featured)
    }

    @Test
    fun mergeWithFeaturedIncludesAllStudioVoicesFirst() {
        val remote = listOf(
            PrebuiltVoice(id = "zeta_custom_prebuilt", displayName = "Zeta", languageCode = "ja-JP"),
            PrebuiltVoice(id = "Kore", displayName = "Kore", languageCode = "en-US", gender = "female"),
        )
        val merged = VoiceCatalogClient.mergeWithFeatured(remote)
        assertEquals(31, merged.size)
        assertTrue(merged.take(30).all { it.featured })
        val kore = merged.first { it.id == "Kore" }
        assertEquals("en-US", kore.languageCode)
        assertEquals("Firm", kore.persona)
        assertEquals("zeta_custom_prebuilt", merged.last().id)
    }

    @Test
    fun targetLanguageMatchingHandlesRegionalBcp47Variants() {
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("zh-CN", "zh-Hans"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("cmn-CN", "zh-Hans"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("zh-SG", "zh-Hans"))
        assertFalse(VoiceCatalogClient.matchesTargetLanguage("zh-TW", "zh-Hans"))

        assertTrue(VoiceCatalogClient.matchesTargetLanguage("zh-TW", "zh-Hant"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("zh-HK", "zh-Hant"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("yue-HK", "zh-Hant"))
        assertFalse(VoiceCatalogClient.matchesTargetLanguage("zh-CN", "zh-Hant"))

        assertTrue(VoiceCatalogClient.matchesTargetLanguage("en-US", "en"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("en-GB", "en"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("nb-NO", "no"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("pt-BR", "pt-BR"))
        assertFalse(VoiceCatalogClient.matchesTargetLanguage("pt-PT", "pt-BR"))
        assertTrue(VoiceCatalogClient.matchesTargetLanguage("pt", "pt-BR"))
    }

    @Test
    fun filterVoicesAppliesScopeGenderAndMultiTokenQuery() {
        val list = listOf(
            PrebuiltVoice(id = "Kore", displayName = "Kore", languageCode = "en-US", gender = "female", persona = "Firm", featured = true),
            PrebuiltVoice(id = "Puck", displayName = "Puck", languageCode = "en-GB", gender = "male", persona = "Upbeat", featured = true),
            PrebuiltVoice(id = "mei_cn", displayName = "Mei", languageCode = "cmn-CN", gender = "female", description = "Warm news anchor"),
        )
        val zhFemale = VoiceCatalogClient.filterVoices(
            voices = list,
            query = "warm anchor",
            scope = VoiceScopeFilter.TARGET_LANGUAGE,
            gender = VoiceGenderFilter.FEMALE,
            targetLanguageCode = "zh-Hans",
        )
        assertEquals(listOf("mei_cn"), zhFemale.map { it.id })

        val featuredMale = VoiceCatalogClient.filterVoices(
            voices = list,
            query = "",
            scope = VoiceScopeFilter.FEATURED,
            gender = VoiceGenderFilter.MALE,
            targetLanguageCode = "zh-Hans",
        )
        assertEquals(listOf("Puck"), featuredMale.map { it.id })
    }

    @Test
    fun pcmWavCodecRoundTripAndValidation() {
        val pcm = byteArrayOf(0x01, 0x02, 0x7F, -0x80, 0x00, 0x00, 0x10, 0x20)
        val wav = PcmWavCodec.encode(pcm, sampleRate = 24_000)
        assertEquals(44 + pcm.size, wav.size)
        val decoded = PcmWavCodec.decode(wav)
        assertNotNull(decoded)
        assertEquals(24_000, decoded!!.sampleRate)
        assertArrayEquals(pcm, decoded.pcm)

        assertNull(PcmWavCodec.decode(ByteArray(10)))
        assertNull(PcmWavCodec.decode("NOT_A_WAV_FILE_WITH_ENOUGH_BYTES_TO_PASS_LENGTH_CHECK".toByteArray()))
    }

    @Test
    fun previewWireMessagesMatchGemini4LiveSchema() {
        val setup = Json.parseToJsonElement(VoicePreviewPlayer.buildSetupMessage("Kore"))
            .jsonObject["setup"]!!.jsonObject
        assertEquals("models/gemini-4-live", setup["model"]!!.jsonPrimitive.content)
        val voice = setup["generationConfig"]!!.jsonObject["speechConfig"]!!
            .jsonObject["voiceConfig"]!!.jsonObject["prebuiltVoiceConfig"]!!
            .jsonObject["voiceName"]!!.jsonPrimitive.content
        assertEquals("Kore", voice)

        val zhSample = VoicePreviewSamples.forTargetLanguage("zh-Hans")
        assertEquals("zh-hans", zhSample.languageKey)
        assertTrue(zhSample.userPrompt.contains("你好"))

        val rareSample = VoicePreviewSamples.forTargetLanguage("sw")
        assertEquals("sw", rareSample.languageKey)
        assertTrue(rareSample.userPrompt.contains("sw"))

        val prompt = Json.parseToJsonElement(VoicePreviewPlayer.buildPromptMessage(zhSample))
            .jsonObject["clientContent"]!!.jsonObject
        assertEquals("true", prompt["turnComplete"]!!.jsonPrimitive.content)
        assertEquals("user", prompt["turns"]!!.jsonArray[0].jsonObject["role"]!!.jsonPrimitive.content)
    }
}
