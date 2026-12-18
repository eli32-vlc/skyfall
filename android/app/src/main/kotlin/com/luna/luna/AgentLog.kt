package com.luna.luna

import java.io.File
import java.io.OutputStream
import java.time.Instant

/** Accessed only on the diagnostics executor. Newest segment is always 0. */
internal class AgentLog(directory: File) {
    private val files = List(4) { directory.resolve("agent-$it.log") }
    val size get() = files.sumOf { it.length() }
    private val events = setOf(
        "enabled", "disabled", "start", "scheduled", "running", "paused", "manual",
        "takeover", "confirm", "clarify", "done", "report", "error", "stopped",
        "new_chat", "steer", "resume", "pause", "stop", "confirm_continue",
        "takeover_toggle", "open_foreground", "automation", "summarize",
        "request", "response", "retry", "jev_request", "jev_selected", "jev_fallback",
        "navigate", "update_todo", "open_app", "click_node", "click", "tap",
        "long_press", "swipe", "type", "text", "key", "back", "home", "enter",
        "wait", "take_notes", "request_takeover", "target_rejected", "no_focus",
        "capture_frame", "dump_ui", "launch_app", "create_virtual_display",
        "destroy_virtual_display", "locked",
        "timeout", "invalid_response", "connection_failed", "request_failed",
        "app_blocked", "edit_rejected",
    )
    private val counters = setOf(
        "step", "displayId", "attempt", "ms", "nodes", "width", "height",
        "x", "y", "x1", "y1", "x2", "y2", "durationMs", "ok", "locked", "http",
        "frameAgeMs", "sourceWidth", "sourceHeight", "dpi",
    )

    fun record(event: String, fields: Map<String, *> = emptyMap<String, Int>()) {
        if (event !in events) return
        val bytes = buildString {
            append(Instant.now()).append(' ').append(event)
            for (key in counters) {
                val number = fields[key] as? Number ?: continue
                append(' ').append(key).append('=').append(number.toLong())
            }
            append('\n')
        }.toByteArray()
        if (files.first().length() + bytes.size > 2_000_000L) {
            remove(files.last())
            for (i in files.lastIndex downTo 1) {
                val previous = files[i - 1]
                if (previous.exists()) check(previous.renameTo(files[i]))
            }
        }
        files.first().appendBytes(bytes)
    }

    fun export(output: OutputStream) {
        for (file in files.asReversed()) {
            if (file.exists()) file.inputStream().use { it.copyTo(output) }
        }
    }

    private fun remove(file: File) {
        if (file.exists()) check(file.delete())
    }

    fun clear() = files.forEach(::remove)
}
