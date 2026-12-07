package com.livetranslate.app.live

import com.livetranslate.app.data.UserSettings
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveTranslateSetupTest {
    @Test
    fun defaultSetupOmitsOptionalInstructionAndSpeechConfig() {
        val raw = LiveTranslateClient.buildSetupMessage(
            LiveTranslateClient.SessionConfig(
                endpoint = UserSettings.Defaults.ENDPOINT,
                apiKey = "test-key",
                modelId = UserSettings.Defaults.MODEL_ID,
                targetLanguageCode = "zh-Hans",
            ),
        )
        val setup = Json.parseToJsonElement(raw).jsonObject["setup"]!!.jsonObject
        assertEquals("models/gemini-4-live-translate", setup["model"]!!.jsonPrimitive.content)
        assertFalse("systemInstruction" in setup)

        val gen = setup["generationConfig"]!!.jsonObject
        assertFalse("speechConfig" in gen)
        assertEquals("AUDIO", gen["responseModalities"]!!.jsonArray[0].jsonPrimitive.content)

        val tr = gen["translationConfig"]!!.jsonObject
        assertEquals("zh-Hans", tr["targetLanguageCode"]!!.jsonPrimitive.content)
        assertEquals("true", tr["echoTargetLanguage"]!!.jsonPrimitive.content)
        assertTrue("inputAudioTranscription" in setup)
        assertTrue("outputAudioTranscription" in setup)
        assertTrue("slidingWindow" in setup["contextWindowCompression"]!!.jsonObject)
        assertTrue(setup["sessionResumption"]!!.jsonObject.isEmpty())
    }

    @Test
    fun setupIncludesSystemInstructionSpeechConfigAndResumptionWhenProvided() {
        val raw = LiveTranslateClient.buildSetupMessage(
            LiveTranslateClient.SessionConfig(
                endpoint = UserSettings.Defaults.ENDPOINT,
                apiKey = "test-key",
                modelId = "models/gemini-4-live-translate",
                targetLanguageCode = "es",
                echoTargetLanguage = false,
                systemInstruction = "  Keep Cloud Run untranslated.  ",
                voiceName = "  Kore ",
                resumptionHandle = "handle_123",
            ),
        )
        val setup = Json.parseToJsonElement(raw).jsonObject["setup"]!!.jsonObject
        assertEquals("models/gemini-4-live-translate", setup["model"]!!.jsonPrimitive.content)

        val instructionText = setup["systemInstruction"]!!.jsonObject["parts"]!!
            .jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content
        assertEquals("Keep Cloud Run untranslated.", instructionText)

        val voiceName = setup["generationConfig"]!!.jsonObject["speechConfig"]!!
            .jsonObject["voiceConfig"]!!.jsonObject["prebuiltVoiceConfig"]!!
            .jsonObject["voiceName"]!!.jsonPrimitive.content
        assertEquals("Kore", voiceName)

        assertEquals(
            "handle_123",
            setup["sessionResumption"]!!.jsonObject["handle"]!!.jsonPrimitive.content,
        )
    }

    @Test
    fun blankInstructionAndVoiceAreOmitted() {
        val raw = LiveTranslateClient.buildSetupMessage(
            LiveTranslateClient.SessionConfig(
                endpoint = UserSettings.Defaults.ENDPOINT,
                apiKey = "test-key",
                modelId = "gemini-4-live-translate",
                targetLanguageCode = "en",
                systemInstruction = "   \n\t  ",
                voiceName = "   ",
            ),
        )
        val setup = Json.parseToJsonElement(raw).jsonObject["setup"]!!.jsonObject
        assertFalse("systemInstruction" in setup)
        assertFalse("speechConfig" in setup["generationConfig"]!!.jsonObject)
    }

    @Test
    fun voicesUrlDerivedFromDefaultAndProxyEndpoints() {
        assertEquals(
            "https://generativelanguage.googleapis.com/v1beta/voices",
            GeminiEndpoint.buildVoicesListUrl(UserSettings.Defaults.ENDPOINT),
        )
        assertEquals(
            "https://proxy.example.com:8443/gemini/v1beta/voices",
            GeminiEndpoint.buildVoicesListUrl(
                "\"wss://proxy.example.com:8443/gemini/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=secret\"",
            ),
        )
        assertEquals(
            "http://127.0.0.1:8080/v1beta/voices",
            GeminiEndpoint.buildVoicesListUrl("ws://127.0.0.1:8080/ws/live"),
        )
    }
}
