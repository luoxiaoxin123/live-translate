package com.livetranslate.app.service

import com.livetranslate.app.util.TranscriptBuffer
import com.livetranslate.app.util.TranscriptLineBreaker
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Lightweight process-wide bus between UI and SubtitleSessionService.
 */
object SessionBus {
    enum class Status {
        Idle,
        Starting,
        Running,
        Error,
        Stopped,
    }

    data class UiState(
        val status: Status = Status.Idle,
        val message: String = "",
        val inputPreview: String = "",
        val outputPreview: String = "",
        /** Full session transcripts retained after stop for MD export. */
        val lastInputFull: String = "",
        val lastOutputFull: String = "",
        val canExport: Boolean = false,
    )

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()

    private val _commands = MutableSharedFlow<Command>(extraBufferCapacity = 8)
    val commands: SharedFlow<Command> = _commands.asSharedFlow()

    sealed class Command {
        data object Stop : Command()
    }

    fun update(transform: (UiState) -> UiState) {
        _state.value = transform(_state.value)
    }

    fun setStatus(status: Status, message: String = "") {
        _state.value = _state.value.copy(status = status, message = message)
    }

    fun setPreview(input: String? = null, output: String? = null) {
        _state.value = _state.value.copy(
            inputPreview = input ?: _state.value.inputPreview,
            outputPreview = output ?: _state.value.outputPreview,
        )
    }

    fun markSessionFinished(
        inputFull: String,
        outputFull: String,
        message: String,
        sameLanguage: Boolean = false,
    ) {
        val inClean = inputFull.trim()
        val outClean = outputFull.trim()
        val showSeparateSource =
            !sameLanguage && inClean.isNotEmpty() && outClean.isNotEmpty() && inClean != outClean
        val inputSnippet = if (showSeparateSource) formatPreview(inputFull, INPUT_PREVIEW_MAX_CHARS) else ""
        val outputSnippet = formatPreview(outputFull.ifBlank { inputFull }, OUTPUT_PREVIEW_MAX_CHARS)
        _state.value = _state.value.copy(
            status = Status.Stopped,
            message = message,
            inputPreview = inputSnippet,
            outputPreview = outputSnippet,
            lastInputFull = inputFull,
            lastOutputFull = outputFull,
            canExport = inClean.isNotEmpty() || outClean.isNotEmpty(),
        )
    }

    fun formatPreview(raw: String, maxChars: Int): String {
        val tail = TranscriptBuffer.tailPreview(raw, maxChars)
        return if (tail.isNotEmpty()) TranscriptLineBreaker.format(tail) else ""
    }

    const val INPUT_PREVIEW_MAX_CHARS = 200
    const val OUTPUT_PREVIEW_MAX_CHARS = 240

    fun clearExport() {
        _state.value = _state.value.copy(canExport = false)
    }

    suspend fun stop() {
        _commands.emit(Command.Stop)
    }

    fun reset() {
        _state.value = UiState()
    }
}
