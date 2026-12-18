package com.luna.luna

import java.io.ByteArrayOutputStream
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AgentLogTest {
    @get:Rule val temp = TemporaryFolder()

    @Test fun rotatesAcrossRestartsAndExportsInOrder() {
        var log = AgentLog(temp.root)
        repeat(8) { batch ->
            log = AgentLog(temp.root)
            repeat(20_000) { index ->
                val step = batch * 20_000 + index
                log.record("swipe", mapOf("step" to step, "x1" to 200, "y2" to 300, "durationMs" to 400))
                assertTrue(log.size <= 8_000_000L)
            }
        }
        val data = ByteArrayOutputStream().also(log::export)
        assertEquals(log.size, data.size().toLong())
        assertTrue(log.size > 6_000_000L)
        val steps = data.toString("UTF-8").lineSequence().filter { it.isNotBlank() }
            .map { it.substringAfter("step=").substringBefore(" ").toInt() }.toList()
        assertTrue(steps.first() > 0)
        assertEquals(159999, steps.last())
        assertTrue(steps.zipWithNext().all { (a, b) -> b == a + 1 })
        log.clear()
        assertEquals(0L, AgentLog(temp.root).size)
    }

    @Test fun refusesFreeTextAndUnknownFields() {
        val log = AgentLog(temp.root)
        log.record("type", mapOf("text" to "private", "fieldKey" to "private", "step" to "private", "pin" to 8790))
        log.record("private")
        val result = ByteArrayOutputStream().also(log::export).toString("UTF-8")
        assertTrue(result.endsWith(" type\n"))
        assertFalse(result.contains("private"))
        assertFalse(result.contains("pin="))
    }
}
