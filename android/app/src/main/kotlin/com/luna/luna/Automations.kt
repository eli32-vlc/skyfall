package com.luna.luna

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.luna.luna.overlay.LunaOverlayService
import io.flutter.plugin.common.MethodCall
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalTime
import java.time.ZonedDateTime
import java.util.UUID

class AutomationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val schedules = Automations(context)
        val id = intent.data?.lastPathSegment
        if (id == null) schedules.restore()
        else schedules.fire(id, intent.getLongExtra("due", -1))
    }
}

internal fun nextRun(now: ZonedDateTime, minute: Int, days: Int): Long {
    require(minute in 0..1439 && days in 1..127)
    val time = LocalTime.of(minute / 60, minute % 60)
    for (offset in 0L..7L) {
        val date = now.toLocalDate().plusDays(offset)
        if (days and (1 shl (date.dayOfWeek.value - 1)) == 0) continue
        val due = date.atTime(time).atZone(now.zone)
        if (due.isAfter(now)) return due.toInstant().toEpochMilli()
    }
    error("No matching weekday")
}

class Automations(private val context: Context) {
    private val prefs = context.getSharedPreferences("automations", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(AlarmManager::class.java)

    private fun read(id: String) = prefs.getString(id, null)?.let { JSONObject(it) }
    private fun store(item: JSONObject) {
        prefs.edit().putString(item.getString("id"), item.toString()).apply()
    }

    private fun alarm(id: String, due: Long): PendingIntent {
        val intent = Intent(context, AutomationReceiver::class.java)
            .setData(Uri.parse("luna://automation/$id")).putExtra("due", due)
        return PendingIntent.getBroadcast(context, 0, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun schedule(item: JSONObject) {
        val id = item.getString("id")
        val due = if (item.getBoolean("enabled")) {
            nextRun(ZonedDateTime.now(), item.getInt("minute"), item.getInt("days"))
        } else 0L
        if (due == 0L) alarms.cancel(alarm(id, due))
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, alarm(id, due))
        store(item.put("due", due))
    }

    fun restore() {
        for (id in prefs.all.keys) {
            val item = read(id) ?: continue
            if (item.optString("state") == "Running" && LunaOverlayService.eventListener == null) {
                item.put("state", "Interrupted")
            }
            schedule(item)
        }
    }

    fun fire(id: String, due: Long? = null) {
        val item = read(id) ?: return
        if (due != null) {
            if (due <= 0 || item.optLong("due") != due || System.currentTimeMillis() < due) return
            schedule(item)
        }
        val listener = LunaOverlayService.eventListener
        if (item.optString("state") == "Running" && listener != null) return
        val ready = listener != null && LunaOverlayService.isRunning
        val started = System.currentTimeMillis()
        store(item.put("last", started).put("result", "")
            .put("state", if (ready) "Running" else "Skipped · Open Skyfall and connect"))
        if (ready) listener(mapOf("type" to "automation", "id" to id, "last" to started))
        else listener?.invoke(mapOf("type" to "schedules_changed"))
    }

    fun handle(call: MethodCall): JSONArray {
        val id = call.argument<String>("id") ?: UUID.randomUUID().toString()
        val item = read(id)
        when (call.argument<String>("action")) {
            "save" -> {
                val text = requireNotNull(call.argument<String>("goal")).trim()
                require(text.isNotBlank())
                val minute = requireNotNull(call.argument<Int>("minute"))
                val days = requireNotNull(call.argument<Int>("days"))
                require(minute in 0..1439 && days in 1..127)
                val record = if (text == item?.optString("goal")) item else JSONObject()
                schedule(record.put("id", id).put("goal", text).put("minute", minute)
                    .put("days", days).put("enabled", call.argument<Boolean>("enabled") == true))
            }
            "remove" -> {
                alarms.cancel(alarm(id, 0))
                prefs.edit().remove(id).apply()
            }
            "run" -> fire(id)
            "finish" -> if (item != null && item.optLong("last") == call.argument<Number>("last")?.toLong()) {
                store(item.put("state", call.argument<String>("state"))
                    .put("result", call.argument<String>("result").orEmpty().take(4000)))
            }
        }
        return JSONArray(prefs.all.keys.mapNotNull { read(it) }.sortedBy { it.getInt("minute") })
    }
}
