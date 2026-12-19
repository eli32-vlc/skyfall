package com.luna.luna

import android.content.Context
import android.content.ComponentName
import android.app.role.RoleManager
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.luna.luna.bridge.LunaDaemonManager
import com.luna.luna.overlay.LunaOverlayService
import com.luna.luna.voice.ActivationChime
import com.luna.luna.voice.SpeechPlayer
import com.luna.luna.voice.VoiceModels
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import org.json.JSONArray
import org.json.JSONObject
import rikka.shizuku.Shizuku
import java.util.concurrent.Executors

private const val PICK_VOICE = 4104
private const val SAVE_LOG = 4105
private const val PICK_ASSISTANT = 4106

class MainActivity : FlutterActivity() {
    companion object {
        private var runtime: LunaRuntime? = null

        fun ensureEngine(context: Context): FlutterEngine {
            val app = runtime ?: LunaRuntime(context.applicationContext).also { runtime = it }
            return app.engine
        }
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val engine = ensureEngine(context)
        runtime?.activity = this
        return engine
    }

    override fun shouldDestroyEngineWithHost() = false

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == PICK_VOICE) {
            runtime?.voiceSelected(if (resultCode == RESULT_OK) data?.data else null)
        } else if (requestCode == SAVE_LOG) {
            runtime?.saveLog(if (resultCode == RESULT_OK) data?.data else null)
        } else if (requestCode == PICK_ASSISTANT) {
            runtime?.assistantSelected(resultCode == RESULT_OK)
        } else {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        if (runtime?.activity === this) runtime?.activity = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        runtime?.permissionsUpdated()
    }
}

// Keep the same Dart task and event stream when the settings activity closes.
private class LunaRuntime(context: Context) : ContextWrapper(context) {
    var activity: MainActivity? = null
    val engine = FlutterEngine(context)
    private val automations = Automations(context)
    private val askLuna = ComponentName(context, "${context.packageName}.assistant.AskLuna")
    private val askLunaEnabled get() =
        packageManager.getComponentEnabledSetting(askLuna) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    private val jev = JevSettings(context)
    private val channelName = "com.luna.luna/bridge"
    private val eventChannelName = "com.luna.luna/events"
    private val worker = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var voicePicker: MethodChannel.Result? = null
    private var assistantPicker: MethodChannel.Result? = null

    private fun requestAssistantRole(result: MethodChannel.Result) {
        val host = activity
        if (host == null || Build.VERSION.SDK_INT < 29 || assistantPicker != null) {
            return result.success(false)
        }
        val roles = host.getSystemService(RoleManager::class.java)
        if (!roles.isRoleAvailable(RoleManager.ROLE_ASSISTANT) ||
            roles.isRoleHeld(RoleManager.ROLE_ASSISTANT)) return result.success(false)
        assistantPicker = result
        try {
            host.startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_ASSISTANT), PICK_ASSISTANT)
        } catch (_: Exception) {
            assistantSelected(false)
        }
    }

    fun assistantSelected(accepted: Boolean) {
        val pending = assistantPicker ?: return
        assistantPicker = null
        pending.success(accepted)
    }

    private fun openSystemSettings(vararg actions: String): Boolean {
        val host = activity ?: return false
        for (action in actions) {
            if (runCatching { host.startActivity(Intent(action)) }.isSuccess) return true
        }
        return false
    }
    private val logWorker = Executors.newSingleThreadExecutor()
    private val logPrefs = getSharedPreferences("diagnostics", Context.MODE_PRIVATE)
    private val log by lazy { AgentLog(noBackupFilesDir) }
    @Volatile private var debugging = logPrefs.getBoolean("enabled", false)
    private var logPicker: MethodChannel.Result? = null
    private var logFailed = false

    private fun record(event: String, fields: Map<String, *> = emptyMap<String, Int>()) {
        if (!debugging) return
        logWorker.execute {
            runCatching { log.record(event, fields) }.onFailure { logFailed = true }
        }
    }

    private fun exportLog(result: MethodChannel.Result) {
        if (logPicker != null) return result.error("busy", "Already exporting", null)
        logPicker = result
        try {
            checkNotNull(activity).startActivityForResult(
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TITLE, "Skyfall-Debug.txt")
                }, SAVE_LOG,
            )
        } catch (_: Exception) {
            logPicker = null
            result.error("picker", "Could not open the file picker", null)
        }
    }

    fun saveLog(uri: Uri?) {
        val result = logPicker ?: return
        logPicker = null
        if (uri == null) return result.success(false)
        logWorker.execute {
            val saved = runCatching {
                require(uri.scheme == "content")
                checkNotNull(contentResolver.openOutputStream(uri, "wt")).use(log::export)
            }
            mainHandler.post {
                if (saved.isSuccess) result.success(true)
                else result.error("log", "Could not export log", null)
            }
        }
    }

    private fun screenUnavailable() =
        !getSystemService(android.os.PowerManager::class.java).isInteractive ||
            getSystemService(android.app.KeyguardManager::class.java).isKeyguardLocked

    private fun dispatchDaemonCall(call: MethodCall, operation: Runnable) {
        val overlay = LunaOverlayService.running
        if (overlay != null && call.argument<String>("method") == "capture_frame" &&
            call.argument<Map<String, Any?>>("params")?.get("displayId") == 0) {
            overlay.beforeForegroundCapture { worker.execute(operation) }
        } else {
            worker.execute(operation)
        }
    }

    private fun pickVoice(result: MethodChannel.Result) {
        if (voicePicker != null) return result.error("busy", "Import already running", null)
        voicePicker = result
        try {
            checkNotNull(activity).startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }, PICK_VOICE,
            )
        } catch (_: Exception) {
            voicePicker = null
            result.error("picker", "Could not open the file picker", null)
        }
    }

    fun voiceSelected(uri: Uri?) {
        val result = voicePicker ?: return
        if (uri == null) {
            voicePicker = null
            return result.success(false)
        }
        worker.execute {
            val error = try {
                require(uri.scheme == "content")
                checkNotNull(contentResolver.openInputStream(uri)).use { input ->
                    VoiceModels.install(this, input) { percent ->
                        mainHandler.post {
                            eventSink?.success(mapOf("type" to "voice_import", "percent" to percent))
                        }
                    }
                }
                null
            } catch (_: Exception) {
                "Check the Skyfall Voice ZIP and free up 350 MB, then retry."
            }
            mainHandler.post {
                voicePicker = null
                if (error == null) {
                    VoiceModels.setEnabled(this, true)
                    result.success(true)
                } else {
                    result.error("voice", error, null)
                }
            }
        }
    }

    private val shizukuPermListener = Shizuku.OnRequestPermissionResultListener { _, grantResult ->
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "shizuku_permission",
                    "granted" to (grantResult == PackageManager.PERMISSION_GRANTED),
                ),
            )
        }
    }

    override fun startActivity(intent: Intent) {
        activity?.startActivity(intent) ?: super.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    init {
        val flutterEngine = engine
        automations.restore()

        try {
            Shizuku.addRequestPermissionResultListener(shizukuPermListener)
        } catch (_: Throwable) {
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    LunaOverlayService.eventListener = { map ->
                        mainHandler.post { eventSink?.success(map) }
                    }
                    LunaOverlayService.flushPendingEvents()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    LunaOverlayService.eventListener = null
                }
            },
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "exportLog" -> exportLog(result)
                "debugEvent" -> {
                    record(call.argument<String>("event").orEmpty(), call.argument<Map<String, Int>>("fields") ?: emptyMap<String, Int>())
                    result.success(null)
                }
                "debugLog" -> {
                    call.argument<Boolean>("enabled")?.let {
                        if (!it) record("disabled")
                        debugging = it
                        logPrefs.edit().putBoolean("enabled", it).apply()
                        if (it) record("enabled")
                    }
                    logWorker.execute {
                        val state = runCatching {
                            if (call.argument<Boolean>("clear") == true) {
                                log.clear()
                                logFailed = false
                            }
                            mapOf("bytes" to log.size, "enabled" to debugging, "failed" to logFailed)
                        }
                        mainHandler.post {
                            if (state.isSuccess) result.success(state.getOrNull())
                            else result.error("log", "Could not access log", null)
                        }
                    }
                }
                "jevSettings" -> worker.execute {
                    try {
                        val config = call.argument<String>("config")
                        if (config != null) jev.save(config)
                        val saved = if (config == null) jev.read() else null
                        mainHandler.post { result.success(saved) }
                    } catch (_: Exception) {
                        mainHandler.post { result.error("jev", "Unable to access Jev settings", null) }
                    }
                }
                "automations" -> {
                    try {
                        result.success(automations.handle(call).toString())
                    } catch (e: Exception) {
                        result.error("schedule", e.message, null)
                    }
                }
                "getStatus" -> worker.execute {
                    val micGranted = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
                        PackageManager.PERMISSION_GRANTED
                    val notifGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED
                    } else {
                        true
                    }
                    val status = LunaDaemonManager.getStatus()
                        .put("overlayPermission", Settings.canDrawOverlays(this))
                        .put("overlayRunning", LunaOverlayService.isRunning)
                        .put("isDefaultAssistant", LunaDaemonManager.isDefaultAssistant(this))
                        .put("powerButtonTrigger", LunaDaemonManager.isPowerButtonTriggerEnabled(this))
                        .put("askLunaIcon", askLunaEnabled)
                        .put("supportsVolumeShortcut", Build.VERSION.SDK_INT >= 30)
                        .put("micPermission", micGranted)
                        .put("notificationPermission", notifGranted)
                    replyJson(result, status)
                }

                "requestMicPermission" -> {
                    if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(mapOf("ok" to true, "granted" to true))
                    } else {
                        activity?.requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 4102)
                        result.success(mapOf("ok" to true, "granted" to false))
                    }
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(mapOf("ok" to true, "granted" to true))
                    } else {
                        activity?.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 4103)
                        result.success(mapOf("ok" to true, "granted" to false))
                    }
                }

                "previewVoice" -> {
                    SpeechPlayer.speak(this, "Hi, I’m Luna. This is how I sound.", {
                        eventSink?.success(mapOf("type" to "speaking"))
                    }) { error -> result.success(error) }
                }
                "stopSpeech" -> {
                    SpeechPlayer.stop()
                    result.success(true)
                }
                "importVoice" -> pickVoice(result)
                "voiceInstalled" -> result.success(VoiceModels.installed(this))
                "voiceModels" -> {
                    call.argument<Boolean>("enabled")?.let { VoiceModels.setEnabled(this, it) }
                    result.success(VoiceModels.enabled(this))
                }
                "activationChime" -> {
                    call.argument<Boolean>("enabled")?.let { ActivationChime.setEnabled(this, it) }
                    result.success(ActivationChime.enabled(this))
                }
                "autoSpeak" -> {
                    val prefs = getSharedPreferences("voice", MODE_PRIVATE)
                    call.argument<Boolean>("enabled")?.let {
                        prefs.edit().putBoolean("auto", it).apply()
                        if (!it) SpeechPlayer.stop()
                    }
                    result.success(prefs.getBoolean("auto", false))
                }
                "addTile" -> {
                    if (Build.VERSION.SDK_INT >= 33) {
                        getSystemService(android.app.StatusBarManager::class.java).requestAddTileService(
                            android.content.ComponentName(this, com.luna.luna.assistant.LunaQuickTileService::class.java),
                            "Zenith Skyfall", android.graphics.drawable.Icon.createWithResource(this, R.drawable.ic_zenith),
                            mainExecutor,
                        ) { code -> result.success(code == 1 || code == 2) }
                    } else result.success(false)
                }
                "appSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(true)
                }

                "setDefaultAssistant" -> worker.execute {
                    replyJson(result, LunaDaemonManager.setDefaultAssistant(this))
                }

                "setPowerButtonTrigger" -> worker.execute {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val restoreWithRoot = call.argument<Boolean>("restoreWithRoot") == true
                    replyJson(result, LunaDaemonManager.setPowerButtonTrigger(this, enabled, restoreWithRoot))
                }

                "requestAssistantRole" -> requestAssistantRole(result)
                "setAskLunaIcon" -> {
                    val enabled = call.argument<Boolean>("enabled") == true
                    val state = if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                    result.success(runCatching {
                        packageManager.setComponentEnabledSetting(askLuna, state, PackageManager.DONT_KILL_APP)
                        askLunaEnabled == enabled
                    }.getOrDefault(false))
                }
                "openAssistantSettings" -> result.success(openSystemSettings(
                    Settings.ACTION_VOICE_INPUT_SETTINGS, Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS,
                ))
                "openPowerSettings" -> result.success(openSystemSettings(
                    "android.settings.ACTION_POWER_MENU_SETTINGS", Settings.ACTION_SETTINGS,
                ))
                "openAccessibilitySettings" -> result.success(openSystemSettings(Settings.ACTION_ACCESSIBILITY_SETTINGS))

                "startRoot" -> worker.execute {
                    replyJson(result, LunaDaemonManager.startRoot(this))
                }

                "autoGrantRootPermissions" -> worker.execute {
                    replyJson(result, LunaDaemonManager.autoGrantPermissionsViaRoot(this))
                }

                "requestShizukuPermission" -> {
                    replyJson(result, LunaDaemonManager.requestShizukuPermission())
                }

                "startShizuku" -> worker.execute {
                    replyJson(result, LunaDaemonManager.startShizuku(this))
                }

                "stopDaemon" -> worker.execute {
                    LunaDaemonManager.stop()
                    replyJson(result, JSONObject().put("ok", true))
                }

                "daemonCall" -> dispatchDaemonCall(call) {
                    val method = call.argument<String>("method") ?: ""
                    val paramsMap = call.argument<Map<String, Any?>>("params") ?: emptyMap()
                    val start = android.os.SystemClock.elapsedRealtime()
                    val foreground = (paramsMap["displayId"] as? Number)?.toInt() == 0
                    var res = if (foreground && screenUnavailable()) {
                        JSONObject().put("ok", false).put("locked", true)
                    } else {
                        LunaDaemonManager.call(method, JSONObject(paramsMap))
                    }
                    if (foreground && screenUnavailable()) {
                        res = JSONObject().put("ok", false).put("locked", true)
                    }
                    if (method == "dump_ui" && res.has("nodes")) {
                        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                        val launcher = packageManager.resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)
                        res.put("homePackage", launcher?.activityInfo?.packageName)
                    }
                    if (debugging) {
                        val numbers = paramsMap.filterValues { it is Number }.toMutableMap()
                        numbers["ms"] = android.os.SystemClock.elapsedRealtime() - start
                        numbers["ok"] = if (res.optBoolean("ok")) 1 else 0
                        if (res.optBoolean("locked")) numbers["locked"] = 1
                        res.optJSONArray("nodes")?.let { numbers["nodes"] = it.length() }
                        for (key in listOf("width", "height", "frameAgeMs", "sourceWidth", "sourceHeight")) {
                            if (res.has(key)) numbers[key] = res.optLong(key)
                        }
                        record(method, numbers)
                    }
                    replyJson(result, res)
                }

                "savePersistentConfig" -> worker.execute {
                    val json = call.argument<String>("json") ?: ""
                    replyJson(result, LunaDaemonManager.savePersistentConfig(json))
                }

                "loadPersistentConfig" -> worker.execute {
                    replyJson(result, LunaDaemonManager.loadPersistentConfig())
                }

                "requestOverlayPermission" -> {
                    if (!Settings.canDrawOverlays(this)) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName"),
                        )
                        startActivity(intent)
                    }
                    result.success(Settings.canDrawOverlays(this))
                }

                "startOverlay" -> {
                    if (!Settings.canDrawOverlays(this)) {
                        result.success(mapOf("ok" to false, "error" to "Overlay permission required"))
                    } else {
                        val intent = Intent(this, LunaOverlayService::class.java).apply {
                            action = LunaOverlayService.ACTION_START
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(mapOf("ok" to true))
                    }
                }

                "stopOverlay" -> {
                    val intent = Intent(this, LunaOverlayService::class.java).apply {
                        action = LunaOverlayService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(mapOf("ok" to true))
                }

                "updateOverlay" -> {
                    @Suppress("UNCHECKED_CAST")
                    val state = call.arguments as? Map<String, Any?> ?: emptyMap()
                    LunaOverlayService.sendUpdate(this, state)
                    result.success(true)
                }

                "setOverlayExpanded" -> {
                    val expanded = call.argument<Boolean>("expanded") ?: false
                    LunaOverlayService.setExpanded(this, expanded)
                    result.success(true)
                }

                "listInstalledApps" -> worker.execute {
                    val apps = listLaunchableApps()
                    mainHandler.post { result.success(apps) }
                }

                else -> result.notImplemented()
            }
        }
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
    }

    private fun listLaunchableApps(): List<Map<String, String>> {
        val intent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = packageManager.queryIntentActivities(intent, 0)
        val seen = HashSet<String>()
        val list = mutableListOf<Map<String, String>>()
        for (ri in resolveInfos) {
            val pkg = ri.activityInfo.packageName
            if (pkg == packageName || !seen.add(pkg)) continue
            val label = ri.loadLabel(packageManager)?.toString() ?: pkg
            list.add(mapOf("packageName" to pkg, "label" to label))
        }
        list.sortBy { it["label"]?.lowercase() }
        return list
    }

    fun permissionsUpdated() {
        mainHandler.post {
            eventSink?.success(mapOf("type" to "permissions_updated"))
        }
    }

    private fun replyJson(result: MethodChannel.Result, json: JSONObject) {
        mainHandler.post {
            result.success(jsonToMap(json))
        }
    }

    private fun jsonToMap(obj: JSONObject): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            map[k] = jsonValue(obj.opt(k))
        }
        return map
    }

    private fun jsonValue(v: Any?): Any? {
        return when (v) {
            null, JSONObject.NULL -> null
            is JSONObject -> jsonToMap(v)
            is JSONArray -> (0 until v.length()).map { jsonValue(v.opt(it)) }
            else -> v
        }
    }
}
