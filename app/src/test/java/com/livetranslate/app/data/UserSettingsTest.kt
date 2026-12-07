package com.livetranslate.app.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UserSettingsTest {
    @Test
    fun defaultModelIsGemini4LiveTranslate() {
        assertEquals("gemini-4-live-translate", UserSettings.Defaults.MODEL_ID)
        assertEquals("gemini-4-live-translate", UserSettings().modelId)
    }

    @Test
    fun resolveModelIdMigratesLegacyPreviewOnce() {
        assertEquals(
            "gemini-4-live-translate",
            UserSettings.resolveModelId(null, migratedToG4 = false),
        )
        assertEquals(
            "gemini-4-live-translate",
            UserSettings.resolveModelId("   ", migratedToG4 = false),
        )
        assertEquals(
            "gemini-4-live-translate",
            UserSettings.resolveModelId("gemini-3.5-live-translate-preview", migratedToG4 = false),
        )
        assertEquals(
            "gemini-4-live-translate",
            UserSettings.resolveModelId("models/gemini-3.5-live-translate-preview", migratedToG4 = false),
        )
    }

    @Test
    fun resolveModelIdPreservesCustomAndPostMigrationEdits() {
        assertEquals(
            "my-custom-live-model",
            UserSettings.resolveModelId("  my-custom-live-model ", migratedToG4 = false),
        )
        assertEquals(
            "gemini-3.5-live-translate-preview",
            UserSettings.resolveModelId("gemini-3.5-live-translate-preview", migratedToG4 = true),
        )
    }

    @Test
    fun unsupportedCustomVoiceIdsAreDetected() {
        assertTrue(UserSettings.isUnsupportedCustomVoiceId("voice_abc123"))
        assertTrue(UserSettings.isUnsupportedCustomVoiceId("  VOICE_ABC123 "))
        assertTrue(UserSettings.isUnsupportedCustomVoiceId("voicekey_xyz789"))
        assertFalse(UserSettings.isUnsupportedCustomVoiceId("Kore"))
        assertFalse(UserSettings.isUnsupportedCustomVoiceId("Puck"))
        assertFalse(UserSettings.isUnsupportedCustomVoiceId("voiceActor1"))
        assertFalse(UserSettings.isUnsupportedCustomVoiceId(""))
    }

    @Test
    fun normalizeSystemInstructionTrimsAndCapsLength() {
        assertEquals("keep Cloud Run", UserSettings.normalizeSystemInstruction("  keep Cloud Run \n"))
        val oversized = "a".repeat(UserSettings.Defaults.MAX_SYSTEM_INSTRUCTION_CHARS + 500)
        assertEquals(
            UserSettings.Defaults.MAX_SYSTEM_INSTRUCTION_CHARS,
            UserSettings.normalizeSystemInstruction(oversized).length,
        )
    }
}
