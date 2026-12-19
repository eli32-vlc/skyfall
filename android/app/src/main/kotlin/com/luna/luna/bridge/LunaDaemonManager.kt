package com.luna.luna.bridge

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.IBinder
import android.app.role.RoleManager
import android.os.Build
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import com.luna.luna.assistant.LunaVoiceInteractionService
import com.luna.luna.BuildConfig
import com.luna.luna.ILunaShizukuService
import com.luna.luna.daemon.LunaShizukuService
import org.json.JSONObject
import rikka.shizuku.Shizuku
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.InetSocketAddress
import java.net.Socket
import java.security.SecureRandom
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

object LunaDaemonManager {
    private const val SHIZUKU_PERMISSION_REQUEST_CODE = 4201

    @Volatile
    private var activePort: Int = 19742

    @Volatile
    private var activeToken: String = generateToken()

    private fun allocateFreePort(): Int {
        return try {
            java.net.ServerSocket(0, 1, java.net.InetAddress.getByName("127.0.0.1")).use { it.localPort }
        } catch (_: Throwable) {
            19742
        }
    }

    @Volatile
    private var activeMode: String = "none" // "root" | "shizuku" | "none"

    @Volatile
    private var rootProcess: Process? = null

    @Volatile
    private var shizukuService: ILunaShizukuService? = null

    @Volatile
    private var shizukuConnection: ServiceConnection? = null

    private fun generateToken(): String {
        val bytes = ByteArray(16)
        SecureRandom().nextBytes(bytes)
        return bytes.joinToString("") { "%02x".format(it) }
    }

    fun getStatus(): JSONObject {
        val rootAvailable = activeMode == "root" ||
            System.getenv("PATH").orEmpty().split(':').any { java.io.File(it, "su").canExecute() }
        val shizukuRunning = try {
            Shizuku.pingBinder()
        } catch (_: Throwable) {
            false
        }
        val shizukuPermission = if (shizukuRunning) {
            try {
                Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
            } catch (_: Throwable) {
                false
            }
        } else {
            false
        }

        val ping = if (activeMode != "none") call("ping", JSONObject()) else null
        val daemonConnected = ping?.optBoolean("ok", false) == true

        return JSONObject()
            .put("activeMode", if (daemonConnected) activeMode else "none")
            .put("connected", daemonConnected)
            .put("uid", ping?.optInt("uid", -1) ?: -1)
            .put("virtualDisplayId", ping?.optInt("virtualDisplayId", -1) ?: -1)
            .put("virtualWidth", ping?.optInt("virtualWidth", 0) ?: 0)
            .put("virtualHeight", ping?.optInt("virtualHeight", 0) ?: 0)
            .put("rootAvailable", rootAvailable)
            .put("shizukuRunning", shizukuRunning)
            .put("shizukuPermission", shizukuPermission)
    }

    fun requestShizukuPermission(): JSONObject {
        return try {
            if (!Shizuku.pingBinder()) {
                return JSONObject().put("ok", false).put("error", "Shizuku service is not running")
            }
            if (Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED) {
                return JSONObject().put("ok", true).put("granted", true)
            }
            if (Shizuku.shouldShowRequestPermissionRationale()) {
                return JSONObject().put("ok", false).put("error", "Shizuku permission denied previously")
            }
            Shizuku.requestPermission(SHIZUKU_PERMISSION_REQUEST_CODE)
            JSONObject().put("ok", true).put("requested", true)
        } catch (e: Throwable) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    fun startRoot(context: Context): JSONObject {
        stop()
        val suPrefix = detectSuPrefix()
            ?: return JSONObject().put("ok", false).put("error", "su binary not available")

        val apkPath = context.applicationInfo.sourceDir
        val token = generateToken()
        val port = allocateFreePort()
        activeToken = token
        activePort = port

        // Kill any previous Skyfall daemon listening on our port
        runCommand(suPrefix + listOf("pkill -f com.luna.luna.daemon.LunaDaemonMain 2>/dev/null || true"))

        val launchCmd =
            "CLASSPATH=\"$apkPath\" app_process /system/bin com.luna.luna.daemon.LunaDaemonMain " +
                "--mode root --port $port --token $token"

        val pb = ProcessBuilder(suPrefix + listOf(launchCmd))
        pb.redirectErrorStream(true)
        rootProcess = pb.start()

        val ready = waitForDaemon(timeoutMs = 6000)
        if (!ready) {
            val errOut = try {
                val p = rootProcess
                if (p != null && !p.isAlive) p.inputStream.bufferedReader().readText() else "timed out waiting for daemon"
            } catch (_: Throwable) {
                "timed out waiting for daemon"
            }
            stop()
            return JSONObject().put("ok", false).put("error", errOut.trim().ifEmpty { "root daemon failed to start" })
        }

        activeMode = "root"
        return getStatus().put("ok", true)
    }

    fun autoGrantPermissionsViaRoot(context: Context): JSONObject {
        val suPrefix = detectSuPrefix()
            ?: return JSONObject().put("ok", false).put("error", "su not available")
        val pkg = context.packageName
        val cmds = listOf(
            "appops set $pkg SYSTEM_ALERT_WINDOW allow",
            "pm grant $pkg android.permission.POST_NOTIFICATIONS 2>/dev/null || true",
            "dumpsys deviceidle whitelist +$pkg 2>/dev/null || true",
        ).joinToString(" && ")
        val res = runCommand(suPrefix + listOf(cmds))
        return JSONObject().put("ok", res.first == 0).put("output", res.second)
    }

    fun isDefaultAssistant(context: Context): Boolean {
        return try {
            val service = ComponentName(context, LunaVoiceInteractionService::class.java)
            val assistant = Settings.Secure.getString(context.contentResolver, "assistant")
            val roleHeld = Build.VERSION.SDK_INT < 29 ||
                context.getSystemService(RoleManager::class.java).run {
                    !isRoleAvailable(RoleManager.ROLE_ASSISTANT) || isRoleHeld(RoleManager.ROLE_ASSISTANT)
                }
            roleHeld && assistant?.let(ComponentName::unflattenFromString) == service &&
                VoiceInteractionService.isActiveService(context, service)
        } catch (_: Throwable) {
            false
        }
    }

    @Synchronized
    fun setDefaultAssistant(context: Context): JSONObject {
        if (activeMode == "none") return disconnected()
        val pkg = context.packageName
        val component = ComponentName(context, LunaVoiceInteractionService::class.java).flattenToString()
        val realRecog = findRealRecognitionService(context)
        val settings = "settings --user current"
        val script = buildList {
            add("$settings put secure assistant $component")
            add("$settings put secure voice_interaction_service $component")
            add("$settings put secure assist_long_press_home_enabled 1")
            add("$settings put secure assist_touch_gesture_enabled 1")
            if (Build.VERSION.SDK_INT >= 29) {
                add("cmd role add-role-holder --user $(am get-current-user) android.app.role.ASSISTANT $pkg")
            }
            if (realRecog != null) {
                add("case \"\$($settings get secure voice_recognition_service)\" in $pkg/*) " +
                    "$settings put secure voice_recognition_service '$realRecog';; esac")
            }
        }.joinToString("\n")
        call("exec_shell", JSONObject().put("cmd", script))
        val active = awaitSetting { isDefaultAssistant(context) }
        return JSONObject()
            .put("ok", active)
            .put("isDefaultAssistant", active)
            .put("error", if (active) null else "Select Skyfall in Android Settings → Default apps → Digital assistant.")
    }

    private fun disconnected() =
        JSONObject().put("ok", false).put("error", "Connect Shizuku or Root first.")

    private fun awaitSetting(matches: () -> Boolean): Boolean {
        repeat(10) {
            if (matches()) return true
            Thread.sleep(100)
        }
        return matches()
    }

    private fun powerMode(context: Context) =
        Settings.Global.getInt(context.contentResolver, "power_button_long_press", -1)

    fun isPowerButtonTriggerEnabled(context: Context): Boolean {
        return try {
            powerMode(context) == 5 && isDefaultAssistant(context)
        } catch (_: Throwable) {
            false
        }
    }

    private fun findRealRecognitionService(context: Context): String? {
        return try {
            val intent = android.content.Intent(android.speech.RecognitionService.SERVICE_INTERFACE)
            val services = context.packageManager.queryIntentServices(intent, 0)
                .filter { it.serviceInfo.packageName != context.packageName }
            val preferred = listOf(
                "com.google.android.tts",
                "com.google.android.as",
                "com.google.android.googlequicksearchbox",
            )
            val chosen = preferred.firstNotNullOfOrNull { p ->
                services.firstOrNull { it.serviceInfo.packageName == p }
            } ?: services.firstOrNull()
            chosen?.let { "${it.serviceInfo.packageName}/${it.serviceInfo.name}" }
        } catch (_: Throwable) {
            null
        }
    }

    @Synchronized
    fun setPowerButtonTrigger(context: Context, enabled: Boolean, restoreWithRoot: Boolean): JSONObject {
        val restoreCommand = if (activeMode == "none") {
            if (enabled || !restoreWithRoot) return disconnected()
            detectSuPrefix() ?: return disconnected()
        } else null
        if (enabled && !isDefaultAssistant(context)) {
            val binding = setDefaultAssistant(context)
            if (!binding.optBoolean("ok")) return binding
        }
        val prefs = context.getSharedPreferences("assistant", Context.MODE_PRIVATE)
        val before = powerMode(context)
        val target = if (enabled) 5 else prefs.getInt("previousPowerMode", 1)
        val script = listOf(
            "settings --user current put secure long_press_power_for_assistant ${if (enabled) 1 else 0}",
            "settings put global power_button_long_press_for_assistant ${if (enabled) 1 else 0}",
            "settings put global power_button_long_press $target",
        ).joinToString("\n")
        if (restoreCommand != null) {
            runCommand(restoreCommand + script)
        } else {
            call("exec_shell", JSONObject().put("cmd", script))
        }
        val verified = awaitSetting {
            powerMode(context) == target && (!enabled || isDefaultAssistant(context))
        }
        if (verified) {
            if (enabled && before in 0..4) prefs.edit().putInt("previousPowerMode", before).apply()
            if (!enabled) prefs.edit().remove("previousPowerMode").apply()
            if (activeMode == "root") {
                if (enabled) call("start_power_key_watcher", JSONObject().put("packageName", context.packageName))
                else call("stop_power_key_watcher")
            }
        }
        return JSONObject()
            .put("ok", verified)
            .put("powerButtonTrigger", isPowerButtonTriggerEnabled(context))
            .put("error", if (verified) null else "Android didn’t apply Hold Power. Check your phone’s side button settings.")
    }

    fun startShizuku(context: Context): JSONObject {
        stop()
        if (!try { Shizuku.pingBinder() } catch (_: Throwable) { false }) {
            return JSONObject().put("ok", false).put("error", "Shizuku is not running")
        }
        if (Shizuku.checkSelfPermission() != PackageManager.PERMISSION_GRANTED) {
            return JSONObject().put("ok", false).put("error", "Shizuku permission not granted")
        }

        val token = generateToken()
        val port = allocateFreePort()
        activeToken = token
        activePort = port

        val latch = CountDownLatch(1)
        var bindError: String? = null
        var boundUid = -1

        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                try {
                    val svc = ILunaShizukuService.Stub.asInterface(service)
                    shizukuService = svc
                    boundUid = svc.startDaemon(port, token)
                } catch (e: Throwable) {
                    bindError = "${e.javaClass.simpleName}: ${e.message}"
                } finally {
                    latch.countDown()
                }
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                shizukuService = null
                if (activeMode == "shizuku") activeMode = "none"
            }
        }
        shizukuConnection = conn

        val args = Shizuku.UserServiceArgs(ComponentName(context.packageName, LunaShizukuService::class.java.name))
            .daemon(false)
            .processNameSuffix("luna_shizuku")
            .debuggable(BuildConfig.DEBUG)
            .version(BuildConfig.VERSION_CODE)

        try {
            Shizuku.bindUserService(args, conn)
        } catch (e: Throwable) {
            return JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }

        if (!latch.await(8, TimeUnit.SECONDS)) {
            stop()
            return JSONObject().put("ok", false).put("error", "timed out binding Shizuku UserService")
        }
        if (bindError != null) {
            stop()
            return JSONObject().put("ok", false).put("error", bindError)
        }

        val ready = waitForDaemon(timeoutMs = 5000)
        if (!ready) {
            stop()
            return JSONObject().put("ok", false).put("error", "Shizuku daemon did not respond on port $port")
        }

        activeMode = "shizuku"
        return getStatus().put("ok", true).put("boundUid", boundUid)
    }

    fun stop() {
        try {
            if (activeMode != "none") {
                call("shutdown", JSONObject())
            }
        } catch (_: Throwable) {
        }
        try {
            shizukuService?.destroy()
        } catch (_: Throwable) {
        }
        shizukuService = null
        shizukuConnection = null
        try {
            rootProcess?.destroy()
        } catch (_: Throwable) {
        }
        rootProcess = null
        activeMode = "none"
    }

    fun call(method: String, params: JSONObject = JSONObject()): JSONObject {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress("127.0.0.1", activePort), 2500)
                socket.soTimeout = 25000
                val payload = JSONObject()
                    .put("token", activeToken)
                    .put("method", method)
                    .put("params", params)
                val writer = OutputStreamWriter(socket.getOutputStream(), Charsets.UTF_8)
                writer.write(payload.toString())
                writer.write("\n")
                writer.flush()

                val reader = BufferedReader(InputStreamReader(socket.getInputStream(), Charsets.UTF_8))
                val line = reader.readLine()
                if (line != null) JSONObject(line) else JSONObject().put("ok", false).put("error", "empty response")
            }
        } catch (e: Throwable) {
            JSONObject().put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
        }
    }

    private const val PERSISTENT_CONFIG_PATH = "/data/local/tmp/.luna_config.b64"

    fun savePersistentConfig(jsonString: String): JSONObject {
        val b64 = android.util.Base64.encodeToString(
            jsonString.toByteArray(Charsets.UTF_8),
            android.util.Base64.NO_WRAP,
        )
        val cmd = "printf '%s' '$b64' > $PERSISTENT_CONFIG_PATH && chmod 600 $PERSISTENT_CONFIG_PATH"
        if (activeMode != "none") {
            return call("exec_shell", JSONObject().put("cmd", cmd))
        }
        val suPrefix = detectSuPrefix()
            ?: return JSONObject().put("ok", false).put("error", "No privileged backend active")
        val res = runCommand(suPrefix + listOf(cmd))
        return JSONObject().put("ok", res.first == 0)
    }

    fun loadPersistentConfig(): JSONObject {
        val cmd = "cat $PERSISTENT_CONFIG_PATH 2>/dev/null || true"
        val rawB64: String = if (activeMode != "none") {
            val res = call("exec_shell", JSONObject().put("cmd", cmd))
            res.optString("stdout", "").trim()
        } else {
            val suPrefix = detectSuPrefix()
                ?: return JSONObject().put("ok", false).put("json", "")
            val res = runCommand(suPrefix + listOf(cmd))
            if (res.first == 0) res.second.trim() else ""
        }
        if (rawB64.isEmpty()) {
            return JSONObject().put("ok", false).put("json", "")
        }
        return try {
            val decoded = String(
                android.util.Base64.decode(rawB64, android.util.Base64.DEFAULT),
                Charsets.UTF_8,
            )
            JSONObject().put("ok", true).put("json", decoded)
        } catch (e: Throwable) {
            JSONObject().put("ok", false).put("json", "").put("error", e.message ?: "")
        }
    }

    private fun waitForDaemon(timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            val res = call("ping", JSONObject())
            if (res.optBoolean("ok", false)) return true
            Thread.sleep(120)
        }
        return false
    }

    private fun detectSuPrefix(): List<String>? {
        val candidates = listOf(
            listOf("su", "-c"),
            listOf("su", "0", "sh", "-c"),
            listOf("/sbin/su", "-c"),
            listOf("/debug_ramdisk/su", "-c"),
            listOf("/system/xbin/su", "0", "sh", "-c"),
            listOf("/system/bin/su", "0", "sh", "-c"),
        )
        for (prefix in candidates) {
            val res = runCommand(prefix + listOf("id"))
            if (res.first == 0 && res.second.contains("uid=0")) {
                return prefix
            }
        }
        return null
    }

    private fun runCommand(cmd: List<String>): Pair<Int, String> {
        return try {
            val proc = ProcessBuilder(cmd).redirectErrorStream(true).start()
            val out = proc.inputStream.bufferedReader().readText()
            val code = proc.waitFor()
            Pair(code, out)
        } catch (e: Throwable) {
            Pair(-1, e.message ?: "")
        }
    }
}
