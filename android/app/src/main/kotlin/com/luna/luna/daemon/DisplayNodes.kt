package com.luna.luna.daemon

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.UiAutomation
import android.graphics.Rect
import android.os.Build
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import org.json.JSONArray
import org.json.JSONObject

internal object DisplayNodes {
    private fun applicationWindow(automation: UiAutomation, displayId: Int): AccessibilityWindowInfo? {
        // Window tracking starts asynchronously after FLAG_RETRIEVE_INTERACTIVE_WINDOWS.
        val deadline = SystemClock.uptimeMillis() + 600
        while (true) {
            val windows = if (Build.VERSION.SDK_INT >= 30) {
                automation.windowsOnAllDisplays[displayId].orEmpty()
            } else {
                automation.windows
            }
            val top = windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
                .maxByOrNull { it.layer }
            if (top != null || SystemClock.uptimeMillis() >= deadline) return top
            SystemClock.sleep(35)
        }
    }

    // Use a short-lived shell automation connection, without suspending accessibility services.
    @Synchronized
    fun read(displayId: Int): JSONArray {
        if (Build.VERSION.SDK_INT < 30 && displayId != 0) return JSONArray()
        val connection = Class.forName("android.app.UiAutomationConnection")
            .getConstructor().newInstance()
        val automation = UiAutomation::class.java.getConstructor(
            Looper::class.java, Class.forName("android.app.IUiAutomationConnection"),
        ).newInstance(Looper.getMainLooper(), connection)
        UiAutomation::class.java.getMethod("connect", Integer.TYPE)
            .invoke(automation, UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        try {
            val info = automation.serviceInfo ?: return JSONArray()
            info.flags = info.flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
            automation.serviceInfo = info
            val window = applicationWindow(automation, displayId) ?: return JSONArray()
            val root = window.root ?: return JSONArray()
            val visible = Rect().also { window.getBoundsInScreen(it) }
            // Android reassigns window IDs on reconnect, even for the same activity.
            val windowKey = listOf(root.packageName, window.title, visible.flattenToString()).joinToString("|")
            val nodes = JSONArray()
            var remaining = 450
            fun collect(node: AccessibilityNodeInfo, parentClickable: Boolean, depth: Int) {
                if (--remaining < 0 || depth > 40 || nodes.length() >= 100 || node.isPassword) return
                val clickable = node.isEnabled && (node.isClickable || parentClickable)
                val editable = node.isEnabled && node.isEditable
                val label = sequenceOf(node.text, node.contentDescription, node.hintText)
                    .firstOrNull { !it.isNullOrBlank() }?.toString()?.take(160)
                    ?: if (node.isClickable || editable) node.viewIdResourceName?.substringAfterLast('/') else null
                if (node.isVisibleToUser && (!label.isNullOrBlank() || editable)) {
                    val bounds = Rect().also { node.getBoundsInScreen(it) }
                    if (bounds.intersect(visible)) {
                        nodes.put(JSONObject()
                            .put("text", label ?: "Text field")
                            .put("clickable", clickable)
                            .put("editable", editable)
                            .put("cx", bounds.centerX())
                            .put("cy", bounds.centerY())
                            .put("left", bounds.left)
                            .put("right", bounds.right)
                            .put("top", bounds.top)
                            .put("bottom", bounds.bottom)
                            .put("window", windowKey)
                            .put("viewId", node.viewIdResourceName))
                    }
                }
                for (i in 0 until node.childCount) {
                    if (remaining <= 0 || nodes.length() >= 100) break
                    node.getChild(i)?.let { collect(it, clickable && !node.isScrollable, depth + 1) }
                }
            }
            collect(root, false, 0)
            return nodes
        } finally {
            UiAutomation::class.java.getMethod("disconnect").invoke(automation)
        }
    }
}
