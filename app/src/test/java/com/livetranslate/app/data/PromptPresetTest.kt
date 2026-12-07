package com.livetranslate.app.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PromptPresetTest {
    @Test
    fun encodeAndDecodeRoundTripFiltersInvalidAndCaps() {
        val raw = PromptPreset.encodeList(
            listOf(
                PromptPreset("p1", "  Tech   Talk ", "  Keep Cloud Run untranslated. "),
                PromptPreset("p2", "Gaming", "Casual tone"),
            ),
        )
        val decoded = PromptPreset.decodeList(raw)
        assertEquals(2, decoded.size)
        assertEquals("Tech Talk", decoded[0].name)
        assertEquals("Keep Cloud Run untranslated.", decoded[0].text)
        assertEquals("p2", decoded[1].id)

        // Corrupt / blank JSON degrades gracefully.
        assertTrue(PromptPreset.decodeList(null).isEmpty())
        assertTrue(PromptPreset.decodeList("not json").isEmpty())

        // Duplicate IDs and empty items are dropped.
        val messy = """
            [
              {"id":"a","name":"One","text":"Rule 1"},
              {"id":"a","name":"Dup","text":"Rule dup"},
              {"id":"b","name":"   ","text":"No name"},
              {"id":"c","name":"No text","text":"   "}
            ]
        """.trimIndent()
        val cleaned = PromptPreset.decodeList(messy)
        assertEquals(listOf("a"), cleaned.map { it.id })
    }

    @Test
    fun upsertAddsAndUpdatesByNameCaseInsensitively() {
        val initial = emptyList<PromptPreset>()
        val added = PromptPreset.upsert(initial, "Tech Talk", "Keep Gemini", newId = { "id-1" })
        assertNotNull(added)
        assertEquals(1, added!!.size)
        assertEquals("id-1", added[0].id)

        val updated = PromptPreset.upsert(added, "  tech   talk ", "Keep Gemini & Cloud Run", newId = { "id-2" })
        assertNotNull(updated)
        assertEquals(1, updated!!.size)
        assertEquals("id-1", updated[0].id)
        assertEquals("tech talk", updated[0].name)
        assertEquals("Keep Gemini & Cloud Run", updated[0].text)

        assertNull(PromptPreset.upsert(added, "   ", "text"))
        assertNull(PromptPreset.upsert(added, "Name", "   "))
    }

    @Test
    fun upsertRespectsMaxPresetLimitWhileAllowingOverwrite() {
        val full = (1..PromptPreset.MAX_PRESETS).map { i ->
            PromptPreset(id = "id-$i", name = "Preset $i", text = "Rule $i")
        }
        assertNull(PromptPreset.upsert(full, "Preset New", "Extra rule"))

        val overwritten = PromptPreset.upsert(full, "preset 3", "Updated rule 3")
        assertNotNull(overwritten)
        assertEquals(PromptPreset.MAX_PRESETS, overwritten!!.size)
        assertEquals("Updated rule 3", overwritten[2].text)
    }

    @Test
    fun findMatchingAndRemoveWorkAsExpected() {
        val list = listOf(
            PromptPreset("1", "Meeting", "Formal tone"),
            PromptPreset("2", "Anime", "Casual Japanese dialogue"),
        )
        assertNull(PromptPreset.findMatching(list, ""))
        assertNull(PromptPreset.findMatching(list, "Other"))
        assertEquals("1", PromptPreset.findMatching(list, "  Formal tone \n")?.id)
        assertTrue(PromptPreset.hasName(list, "anime"))
        assertFalse(PromptPreset.hasName(list, "news"))

        val remaining = PromptPreset.remove(list, "1")
        assertEquals(listOf("2"), remaining.map { it.id })
    }
}
