package com.livetranslate.app.service

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionBusTest {

    @After
    fun tearDown() {
        SessionBus.reset()
    }

    @Test
    fun markSessionFinishedKeepsSourceAndTranslationDistinct() {
        val src = "We spent several days in Shenzhen. Now let us see what happens next."
        val dst = "我们在深圳呆了好几天。现在让我们看看接下来会发生什么。"
        SessionBus.markSessionFinished(inputFull = src, outputFull = dst, message = "Stopped")

        val state = SessionBus.state.value
        assertTrue(state.inputPreview.contains("Shenzhen"))
        assertFalse("inputPreview must not be overwritten by translation", state.inputPreview.contains("深圳"))
        assertTrue(state.outputPreview.contains("深圳"))
        assertTrue(state.canExport)
    }

    @Test
    fun markSessionFinishedDoesNotDuplicateTranslationWhenSourceMissingOrSameLanguage() {
        val dst = "我们在深圳呆了好几天。现在的工人少了。机械肢体填满了办公室。"
        SessionBus.markSessionFinished(inputFull = "", outputFull = dst, message = "Stopped")
        assertEquals("", SessionBus.state.value.inputPreview)
        assertTrue(SessionBus.state.value.outputPreview.contains("机械肢体"))

        SessionBus.markSessionFinished(
            inputFull = dst,
            outputFull = dst,
            message = "Stopped",
            sameLanguage = true,
        )
        assertEquals("", SessionBus.state.value.inputPreview)
        assertTrue(SessionBus.state.value.outputPreview.contains("机械肢体"))
    }
}
