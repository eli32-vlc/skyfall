package com.luna.luna.daemon

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.UiAutomation
import android.graphics.Rect
import android.graphics.Region
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

internal object DisplayNodes {
    private data class AppWindow(
        val window: AccessibilityWindowInfo,
        val root: AccessibilityNodeInfo,
        val covered: Region,
    )

    private fun applicationWindow(automation: UiAutomation, displayId: Int): AppWindow? {
        // Window tracking starts asynchronously after FLAG_RETRIEVE_INTERACTIVE_WINDOWS.
        val started = SystemClock.uptimeMillis()
        while (true) {
            val windows = if (Build.VERSION.SDK_INT >= 30) {
                automation.windowsOnAllDisplays[displayId].orEmpty()
            } else {
                automation.windows
            }
            // A non-focusable suggestions popup can sit above the active search field.
            val app = windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
                .maxWithOrNull(compareBy({ it.isFocused }, { it.layer }))
            val elapsed = SystemClock.uptimeMillis() - started
            // Window focus and title may arrive separately after connecting.
            app?.takeIf { (it.isFocused && it.title != null) || elapsed >= 180 }?.root?.let { root ->
                val covered = Region()
                for (other in windows) {
                    if (other.layer <= app.layer) continue
                    if (Build.VERSION.SDK_INT >= 30) {
                        covered.op(Region().also { other.getRegionInScreen(it) }, Region.Op.UNION)
                    } else {
                        covered.union(Rect().also { other.getBoundsInScreen(it) })
                    }
                }
                return AppWindow(app, root, covered)
            }
            if (elapsed >= 600) return null
            SystemClock.sleep(35)
        }
    }

    private fun fieldKey(display: Int, window: String, path: String, node: AccessibilityNodeInfo): String? {
        if (!node.isFocused || !node.isEditable || !node.isEnabled || !node.isVisibleToUser || node.isPassword) return null
        val bounds = Rect().also { node.getBoundsInScreen(it) }
        val identity = JSONArray(listOf(
            display, window, path, node.viewIdResourceName, node.className?.toString(),
            bounds.flattenToString(), node.hintText?.toString(), node.text?.toString(),
            node.textSelectionStart, node.textSelectionEnd,
        ))
        val digest = MessageDigest.getInstance("SHA-256").digest(identity.toString().toByteArray())
        return Base64.encodeToString(digest, Base64.NO_WRAP)
    }

    fun read(displayId: Int): JSONArray = inspect(displayId) { nodes, _ -> nodes } ?: JSONArray()

    fun type(displayId: Int, expected: String, text: String): Boolean {
        if (expected.isBlank() || text.isEmpty()) return false
        return inspect(displayId) { _, focused ->
            val (node, verify) = focused.singleOrNull() ?: return@inspect false
            if (!node.refresh() || verify() != expected) return@inspect false
            val value = if (node.isShowingHintText) "" else node.text?.toString().orEmpty()
            val start = node.textSelectionStart
            val end = node.textSelectionEnd
            val updated = when {
                value.isEmpty() -> text
                start in 0..value.length && end in 0..value.length ->
                    value.replaceRange(minOf(start, end), maxOf(start, end), text)
                else -> return@inspect false
            }
            // A length filter on a whole-field replacement would trim the existing suffix.
            val limit = node.maxTextLength
            if (limit >= 0 && updated.length > limit) return@inspect false
            // Address the checked field, never whichever app receives a global key event.
            val accepted = node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
            })
            accepted && node.refresh() && node.text?.toString() == updated
        } == true
    }

    private data class FocusedField(val node: AccessibilityNodeInfo, val key: () -> String?)

    // Keep the connection open through any action on the freshly read node.
    @Synchronized
    private fun <T> inspect(displayId: Int, use: (JSONArray, List<FocusedField>) -> T): T? {
        if (Build.VERSION.SDK_INT < 30 && displayId != 0) return null
        val connection = Class.forName("android.app.UiAutomationConnection")
            .getConstructor().newInstance()
        val automation = UiAutomation::class.java.getConstructor(
            Looper::class.java, Class.forName("android.app.IUiAutomationConnection"),
        ).newInstance(Looper.getMainLooper(), connection)
        UiAutomation::class.java.getMethod("connect", Integer.TYPE)
            .invoke(automation, UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        try {
            val info = automation.serviceInfo ?: return null
            info.flags = info.flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
            automation.serviceInfo = info
            val (window, root, covered) = applicationWindow(automation, displayId) ?: return null
            val visible = Rect().also { window.getBoundsInScreen(it) }
            // A replacement dialog can have identical controls and bounds.
            val windowKey = JSONArray(listOf(
                root.packageName?.toString(), root.className?.toString(), root.viewIdResourceName,
                visible.flattenToString(), window.title?.toString(),
            )).toString()
            val nodes = JSONArray()
            val focused = mutableListOf<FocusedField>()
            var remaining = 450
            fun collect(node: AccessibilityNodeInfo, parentClickable: Boolean, depth: Int, path: String) {
                if (--remaining < 0 || depth > 40 || nodes.length() >= 100 || node.isPassword) return
                val clickable = node.isEnabled && (node.isClickable || parentClickable)
                val editable = node.isEnabled && node.isEditable
                val label = sequenceOf(node.text, node.contentDescription, node.hintText)
                    .firstOrNull { !it.isNullOrBlank() }?.toString()?.take(160)
                    ?: if (node.isClickable || editable) node.viewIdResourceName?.substringAfterLast('/') else null
                if (node.isVisibleToUser && (!label.isNullOrBlank() || editable)) {
                    val bounds = Rect().also { node.getBoundsInScreen(it) }
                    if (bounds.intersect(visible) && !covered.contains(bounds.centerX(), bounds.centerY())) {
                        val key = fieldKey(displayId, windowKey, path, node)
                        if (key != null) {
                            focused.add(FocusedField(node) { fieldKey(displayId, windowKey, path, node) })
                        }
                        nodes.put(JSONObject()
                            .put("text", label ?: "Text field")
                            .put("package", root.packageName?.toString())
                            .put("clickable", clickable)
                            .put("editable", editable)
                            .put("focused", key != null)
                            .put("fieldKey", key)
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
                    node.getChild(i)?.let { collect(it, clickable && !node.isScrollable, depth + 1, "$path/$i") }
                }
            }
            collect(root, false, 0, "")
            return use(nodes, focused)
        } finally {
            UiAutomation::class.java.getMethod("disconnect").invoke(automation)
        }
    }
}
