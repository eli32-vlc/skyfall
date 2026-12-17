package com.luna.luna.daemon

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock
import android.util.Base64
import android.view.InputDevice
import android.view.InputEvent
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import org.xmlpull.v1.XmlPullParserFactory
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.io.StringReader
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class LunaDaemonCore(
    private val mode: String,
    private val port: Int,
    private val token: String,
) {
    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null
    private val executor = Executors.newCachedThreadPool()

    private var imageThread: HandlerThread? = null
    private var imageHandler: Handler? = null
    private var imageReader: ImageReader? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var virtualDisplayId: Int = -1
    private var virtualWidth: Int = 720
    private var virtualHeight: Int = 1280
    private var virtualDpi: Int = 320
    private var virtualFlagsUsed: Int = 0

    private val frameLock = Any()
    private var latestBitmap: Bitmap? = null

    fun start() {
        if (!running.compareAndSet(false, true)) return
        val ss = ServerSocket(port, 32, InetAddress.getByName("127.0.0.1"))
        ss.reuseAddress = true
        serverSocket = ss

        executor.execute {
            while (running.get()) {
                try {
                    val client = ss.accept()
                    executor.execute { handleClient(client) }
                } catch (_: Exception) {
                    if (!running.get()) break
                }
            }
        }
    }

    @Volatile
    private var powerWatcherProcess: java.lang.Process? = null
    private val powerWatcherRunning = AtomicBoolean(false)

    fun stop() {
        if (!running.compareAndSet(true, false)) return
        stopPowerKeyWatcher()
        destroyVirtualDisplay()
        try {
            serverSocket?.close()
        } catch (_: Exception) {
        }
        executor.shutdownNow()
    }

    private fun handleClient(socket: Socket) {
        socket.use { s ->
            s.soTimeout = 30000
            val reader = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
            val writer = OutputStreamWriter(s.getOutputStream(), Charsets.UTF_8)
            val line = reader.readLine() ?: return
            val response = try {
                val req = JSONObject(line)
                if (req.optString("token") != token) {
                    JSONObject().put("ok", false).put("error", "unauthorized")
                } else {
                    dispatch(req.optString("method"), req.optJSONObject("params") ?: JSONObject())
                }
            } catch (e: Throwable) {
                val root = if (e is java.lang.reflect.InvocationTargetException && e.targetException != null) {
                    e.targetException
                } else {
                    e
                }
                JSONObject()
                    .put("ok", false)
                    .put("error", "${root.javaClass.simpleName}: ${root.message}")
            }
            writer.write(response.toString())
            writer.write("\n")
            writer.flush()
        }
    }

    private fun dispatch(method: String, params: JSONObject): JSONObject {
        return when (method) {
            "ping" -> JSONObject()
                .put("ok", true)
                .put("uid", Process.myUid())
                .put("mode", mode)
                .put("virtualDisplayId", virtualDisplayId)
                .put("virtualWidth", virtualWidth)
                .put("virtualHeight", virtualHeight)
                .put("virtualFlags", virtualFlagsUsed)

            "create_virtual_display" -> {
                val w = params.optInt("width", 720)
                val h = params.optInt("height", 1280)
                val dpi = params.optInt("dpi", 320)
                createVirtualDisplay(w, h, dpi)
            }

            "destroy_virtual_display" -> {
                destroyVirtualDisplay()
                JSONObject().put("ok", true)
            }

            "launch_app" -> {
                val pkg = params.getString("packageName")
                val displayId = params.optInt("displayId", if (virtualDisplayId > 0) virtualDisplayId else 0)
                launchApp(pkg, displayId)
            }

            "capture_frame" -> {
                val displayId = params.optInt("displayId", if (virtualDisplayId > 0) virtualDisplayId else 0)
                val quality = params.optInt("quality", 75)
                val maxWidth = params.optInt("maxWidth", 720)
                val grid = params.optBoolean("grid", false)
                captureFrame(displayId, quality, maxWidth, grid)
            }

            "dump_ui" -> {
                val displayId = params.optInt("displayId", 0)
                dumpUi(displayId)
            }

            "tap" -> {
                val displayId = params.optInt("displayId", 0)
                val x = params.getDouble("x").toFloat()
                val y = params.getDouble("y").toFloat()
                injectTap(displayId, x, y)
            }

            "long_press" -> {
                val displayId = params.optInt("displayId", 0)
                val x = params.getDouble("x").toFloat()
                val y = params.getDouble("y").toFloat()
                val durationMs = params.optLong("durationMs", 600L)
                injectLongPress(displayId, x, y, durationMs)
            }

            "swipe" -> {
                val displayId = params.optInt("displayId", 0)
                val x1 = params.getDouble("x1").toFloat()
                val y1 = params.getDouble("y1").toFloat()
                val x2 = params.getDouble("x2").toFloat()
                val y2 = params.getDouble("y2").toFloat()
                val durationMs = params.optLong("durationMs", 320L)
                injectSwipe(displayId, x1, y1, x2, y2, durationMs)
            }

            "key" -> {
                val displayId = params.optInt("displayId", 0)
                val keyCode = params.getInt("keyCode")
                injectKey(displayId, keyCode)
            }

            "text" -> {
                val displayId = params.optInt("displayId", 0)
                val text = params.getString("text")
                injectText(displayId, text)
            }

            "batch" -> {
                val displayId = params.optInt("displayId", 0)
                val actions = params.optJSONArray("actions") ?: JSONArray()
                val results = JSONArray()
                for (i in 0 until actions.length()) {
                    val act = actions.getJSONObject(i)
                    val type = act.optString("type")
                    val r = when (type) {
                        "click", "tap" -> injectTap(
                            displayId,
                            act.getDouble("x").toFloat(),
                            act.getDouble("y").toFloat(),
                        )
                        "long_press" -> injectLongPress(
                            displayId,
                            act.getDouble("x").toFloat(),
                            act.getDouble("y").toFloat(),
                            act.optLong("durationMs", 500L),
                        )
                        "swipe" -> injectSwipe(
                            displayId,
                            act.getDouble("x1").toFloat(),
                            act.getDouble("y1").toFloat(),
                            act.getDouble("x2").toFloat(),
                            act.getDouble("y2").toFloat(),
                            act.optLong("durationMs", 180L),
                        )
                        "type", "text" -> injectText(displayId, act.optString("text", ""))
                        "key" -> injectKey(displayId, act.getInt("keyCode"))
                        "wait" -> {
                            SystemClock.sleep(act.optLong("ms", 250L).coerceIn(50L, 5000L))
                            JSONObject().put("ok", true)
                        }
                        else -> JSONObject().put("ok", false).put("error", "unsupported batch action: $type")
                    }
                    results.put(r)
                    if (i + 1 < actions.length() && type != "wait") {
                        SystemClock.sleep(60L)
                    }
                }
                JSONObject().put("ok", true).put("results", results)
            }

            "exec_shell" -> {
                val cmd = params.getString("cmd")
                val res = runShell(cmd)
                JSONObject()
                    .put("ok", res.exitCode == 0)
                    .put("exitCode", res.exitCode)
                    .put("stdout", res.stdout)
                    .put("stderr", res.stderr)
            }

            "start_power_key_watcher" -> {
                val pkg = params.optString("packageName", "com.luna.luna")
                startPowerKeyWatcher(pkg)
            }

            "stop_power_key_watcher" -> {
                stopPowerKeyWatcher()
                JSONObject().put("ok", true)
            }

            "shutdown" -> {
                executor.execute {
                    Thread.sleep(50)
                    stop()
                }
                JSONObject().put("ok", true)
            }

            else -> JSONObject().put("ok", false).put("error", "unknown method: $method")
        }
    }

    @Volatile
    private var cachedSystemContext: Context? = null

    private fun obtainSystemContext(): Context {
        cachedSystemContext?.let { return it }
        val latch = java.util.concurrent.CountDownLatch(1)
        var result: Context? = null
        var error: Throwable? = null
        val initBlock = {
            try {
                val atClass = Class.forName("android.app.ActivityThread")
                val currentAt = atClass.getMethod("currentActivityThread").invoke(null)
                    ?: atClass.getMethod("systemMain").invoke(null)
                val sysCtx = atClass.getMethod("getSystemContext").invoke(currentAt) as Context
                val spoofPkg = if (Process.myUid() == 2000) "com.android.shell" else "android"
                result = FakeContext(sysCtx, spoofPkg)
            } catch (t: Throwable) {
                error = t
            } finally {
                latch.countDown()
            }
        }
        val mainLooper = android.os.Looper.getMainLooper()
        if (mainLooper != null && android.os.Looper.myLooper() != mainLooper) {
            Handler(mainLooper).post(initBlock)
            latch.await(5, java.util.concurrent.TimeUnit.SECONDS)
        } else {
            initBlock()
        }
        if (error != null) throw error!!
        val ctx = result ?: throw IllegalStateException("Failed to obtain system context")
        cachedSystemContext = ctx
        return ctx
    }

    private fun bypassHiddenApis() {
        try {
            val forName = Class::class.java.getDeclaredMethod("forName", String::class.java)
            val getDeclaredMethod = Class::class.java.getDeclaredMethod(
                "getDeclaredMethod",
                String::class.java,
                emptyArray<Class<*>>().javaClass,
            )
            val vmRuntimeClass = forName.invoke(null, "dalvik.system.VMRuntime") as Class<*>
            val getRuntime = getDeclaredMethod.invoke(vmRuntimeClass, "getRuntime", emptyArray<Class<*>>()) as java.lang.reflect.Method
            val setExemptions = getDeclaredMethod.invoke(
                vmRuntimeClass,
                "setHiddenApiExemptions",
                arrayOf<Class<*>>(Array<String>::class.java),
            ) as java.lang.reflect.Method
            val runtime = getRuntime.invoke(null)
            setExemptions.invoke(runtime, arrayOf("L"))
        } catch (_: Throwable) {
        }
    }

    private fun hideVirtualKeyboard(displayId: Int): Boolean {
        if (displayId <= 0 || Build.VERSION.SDK_INT < 31) return false
        return try {
            val wm = Class.forName("android.view.WindowManagerGlobal")
                .getMethod("getWindowManagerService").invoke(null)
            val api = Class.forName("android.view.IWindowManager")
            val hide = android.view.WindowManager::class.java.getField("DISPLAY_IME_POLICY_HIDE").getInt(null)
            val get = api.getMethod("getDisplayImePolicy", Integer.TYPE)
            if (get.invoke(wm, displayId) != hide) {
                api.getMethod("setDisplayImePolicy", Integer.TYPE, Integer.TYPE).invoke(wm, displayId, hide)
            }
            get.invoke(wm, displayId) == hide
        } catch (_: ReflectiveOperationException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    private fun createVirtualDisplay(width: Int, height: Int, dpi: Int): JSONObject {
        bypassHiddenApis()
        val existing = virtualDisplay
        if (existing != null && virtualDisplayId > 0 && virtualWidth == width && virtualHeight == height && virtualDpi == dpi) {
            return JSONObject()
                .put("ok", true)
                .put("displayId", virtualDisplayId)
                .put("width", width)
                .put("height", height)
                .put("dpi", dpi)
                .put("flags", virtualFlagsUsed)
                .put("trusted", (virtualFlagsUsed and (1 shl 10)) != 0)
                .put("imeHidden", hideVirtualKeyboard(virtualDisplayId))
                .put("reused", true)
        }
        destroyVirtualDisplay()
        virtualWidth = width
        virtualHeight = height
        virtualDpi = dpi

        val thread = HandlerThread("LunaImageReader")
        thread.start()
        val handler = Handler(thread.looper)
        imageThread = thread
        imageHandler = handler

        val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3)
        reader.setOnImageAvailableListener({ r ->
            val img = try {
                r.acquireLatestImage()
            } catch (_: Exception) {
                null
            } ?: return@setOnImageAvailableListener
            try {
                val plane = img.planes[0]
                val buffer = plane.buffer
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * width
                val rawBmp = Bitmap.createBitmap(
                    width + rowPadding / pixelStride,
                    height,
                    Bitmap.Config.ARGB_8888,
                )
                rawBmp.copyPixelsFromBuffer(buffer)
                val cropped = if (rawBmp.width != width) {
                    Bitmap.createBitmap(rawBmp, 0, 0, width, height).also { rawBmp.recycle() }
                } else {
                    rawBmp
                }
                synchronized(frameLock) {
                    latestBitmap?.recycle()
                    latestBitmap = cropped
                }
            } catch (_: Exception) {
            } finally {
                try {
                    img.close()
                } catch (_: Exception) {
                }
            }
        }, handler)
        imageReader = reader

        val fakeCtx = obtainSystemContext()
        val dmCtor = DisplayManager::class.java.getDeclaredConstructor(Context::class.java)
        dmCtor.isAccessible = true
        val dm = dmCtor.newInstance(fakeCtx)

        val flagPublic = 1 shl 0
        val flagOwnContentOnly = 1 shl 3
        val flagSupportsTouch = 1 shl 6
        val flagRotatesWithContent = 1 shl 7
        val flagDestroyOnRemoval = 1 shl 8
        val flagTrusted = 1 shl 10
        val flagAlwaysUnlocked = 1 shl 12
        val flagOwnFocus = 1 shl 14
        val noFocusSteal = runCatching {
            DisplayManager::class.java.getField("VIRTUAL_DISPLAY_FLAG_STEAL_TOP_FOCUS_DISABLED").getInt(null)
        }.getOrDefault(0)
        val interactive = flagPublic or flagOwnContentOnly or flagSupportsTouch or
            flagRotatesWithContent or flagDestroyOnRemoval or flagTrusted or flagAlwaysUnlocked or flagOwnFocus

        val flagCandidates = listOf(
            interactive or noFocusSteal,
            interactive,
            flagPublic or flagOwnContentOnly or flagSupportsTouch or
                flagDestroyOnRemoval or flagTrusted,
            flagPublic or flagOwnContentOnly or flagSupportsTouch,
            flagPublic or flagOwnContentOnly,
        ).distinct()

        var created: VirtualDisplay? = null
        var lastError: String? = null
        var chosenFlags = 0
        for (flags in flagCandidates) {
            try {
                val vd = dm.createVirtualDisplay(
                    "SecondaryDisplay",
                    width,
                    height,
                    dpi,
                    reader.surface,
                    flags,
                )
                if (vd != null && vd.display != null && vd.display.displayId > 0) {
                    created = vd
                    chosenFlags = flags
                    break
                }
            } catch (e: Throwable) {
                lastError = "${e.javaClass.simpleName}: ${e.message}"
            }
        }

        // Best-effort Android 14/15/16 fallback via VirtualDisplayConfig.Builder + DisplayManagerGlobal
        if (created == null) {
            for (flags in flagCandidates) {
                try {
                    val builderCls = Class.forName("android.hardware.display.VirtualDisplayConfig\$Builder")
                    val builder = builderCls
                        .getConstructor(String::class.java, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType)
                        .newInstance("SecondaryDisplay", width, height, dpi)
                    builderCls.getMethod("setSurface", android.view.Surface::class.java).invoke(builder, reader.surface)
                    builderCls.getMethod("setFlags", Int::class.javaPrimitiveType).invoke(builder, flags)
                    val cfg = builderCls.getMethod("build").invoke(builder)
                    val createMethod = DisplayManager::class.java.getMethod(
                        "createVirtualDisplay",
                        Class.forName("android.hardware.display.VirtualDisplayConfig"),
                    )
                    val vd = createMethod.invoke(dm, cfg) as? VirtualDisplay
                    if (vd != null && vd.display != null && vd.display.displayId > 0) {
                        created = vd
                        chosenFlags = flags
                        break
                    }
                } catch (e: Throwable) {
                    lastError = "${e.javaClass.simpleName}: ${e.message}"
                }
            }
        }

        if (created == null) {
            destroyVirtualDisplay()
            return JSONObject()
                .put("ok", false)
                .put("error", lastError ?: "createVirtualDisplay returned null")
        }

        virtualDisplay = created
        virtualDisplayId = created.display.displayId
        virtualFlagsUsed = chosenFlags

        return JSONObject()
            .put("ok", true)
            .put("displayId", virtualDisplayId)
            .put("width", width)
            .put("height", height)
            .put("dpi", dpi)
            .put("flags", chosenFlags)
            .put("trusted", (chosenFlags and flagTrusted) != 0)
            .put("imeHidden", hideVirtualKeyboard(virtualDisplayId))
    }

    private fun destroyVirtualDisplay() {
        try {
            virtualDisplay?.release()
        } catch (_: Exception) {
        }
        virtualDisplay = null
        virtualDisplayId = -1
        virtualFlagsUsed = 0

        try {
            imageReader?.close()
        } catch (_: Exception) {
        }
        imageReader = null

        try {
            imageThread?.quitSafely()
        } catch (_: Exception) {
        }
        imageThread = null
        imageHandler = null

        synchronized(frameLock) {
            latestBitmap?.recycle()
            latestBitmap = null
        }
    }

    private fun launchApp(packageName: String, displayId: Int): JSONObject {
        var targetId = displayId
        if (targetId > 0 && (virtualDisplay == null || targetId != virtualDisplayId)) {
            val created = createVirtualDisplay(720, 1280, 320)
            if (created.optBoolean("ok", false)) {
                targetId = created.optInt("displayId", targetId)
            }
        }

        val resolve = runShell("cmd package resolve-activity --brief -c android.intent.category.LAUNCHER $packageName")
        val component = resolve.stdout
            .lines()
            .map { it.trim() }
            .lastOrNull { it.contains("/") && !it.startsWith("priority=") }

        fun buildStartCmd(forceStop: Boolean): String {
            val stopFlag = if (forceStop) "-S " else ""
            // FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_MULTIPLE_TASK | FLAG_ACTIVITY_CLEAR_TASK = 0x18008000
            return if (component != null) {
                "am start --user 0 --display $targetId --windowingMode 1 ${stopFlag}-f 0x18008000 -n $component"
            } else {
                "am start --user 0 --display $targetId --windowingMode 1 ${stopFlag}-a android.intent.action.MAIN -c android.intent.category.LAUNCHER $packageName"
            }
        }

        var res = runShell(buildStartCmd(forceStop = false))
        // If the app was already open on Display 0 and Android refused to move it, relaunch cleanly on targetId
        if (targetId > 0 && (res.stdout.contains("Warning: Activity not started") || res.exitCode != 0)) {
            res = runShell(buildStartCmd(forceStop = true))
        }
        // Fallback without --windowingMode on older ROMs if rejected
        if (res.exitCode != 0 && (res.stderr.contains("windowingMode") || res.stdout.contains("windowingMode"))) {
            val fallback = if (component != null) {
                "am start --user 0 --display $targetId -S -f 0x10008000 -n $component"
            } else {
                "am start --user 0 --display $targetId -S -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $packageName"
            }
            res = runShell(fallback)
        }

        val ok = res.exitCode == 0 && !res.stderr.contains("Error:") && !res.stdout.contains("Error:")
        return JSONObject()
            .put("ok", ok)
            .put("displayId", targetId)
            .put("component", component ?: packageName)
            .put("stdout", res.stdout.trim())
            .put("stderr", res.stderr.trim())
    }

    private fun captureFrame(displayId: Int, quality: Int, maxWidth: Int, withGrid: Boolean = false): JSONObject {
        if (displayId > 0 && displayId == virtualDisplayId) {
            var bmpCopy: Bitmap? = null
            // Wait briefly for ImageReader to produce the first frame on a newly opened background app
            for (attempt in 0 until 6) {
                bmpCopy = synchronized(frameLock) {
                    latestBitmap?.copy(Bitmap.Config.ARGB_8888, true)
                }
                if (bmpCopy != null) break
                if (attempt < 5) {
                    try {
                        Thread.sleep(180)
                    } catch (_: InterruptedException) {
                        break
                    }
                }
            }
            if (bmpCopy != null) {
                if (withGrid) {
                    drawCoordinateGrid(bmpCopy, virtualWidth, virtualHeight)
                }
                val encoded = encodeBitmap(bmpCopy, quality, maxWidth)
                bmpCopy.recycle()
                return JSONObject()
                    .put("ok", true)
                    .put("displayId", displayId)
                    .put("width", encoded.width)
                    .put("height", encoded.height)
                    .put("sourceWidth", virtualWidth)
                    .put("sourceHeight", virtualHeight)
                    .put("jpegBase64", encoded.base64)
            }
        }

        val proc = ProcessBuilder("screencap", "-d", displayId.toString(), "-p").start()
        val pngBytes = proc.inputStream.readBytes()
        proc.waitFor()
        if (pngBytes.isEmpty()) {
            return JSONObject().put("ok", false).put("error", "screencap returned empty output for display $displayId")
        }
        val decoded = BitmapFactory.decodeByteArray(pngBytes, 0, pngBytes.size)
            ?: return JSONObject().put("ok", false).put("error", "failed to decode screencap png")
        val raw = if (withGrid && !decoded.isMutable) {
            decoded.copy(Bitmap.Config.ARGB_8888, true).also { decoded.recycle() }
        } else {
            decoded
        }
        val srcW = raw.width
        val srcH = raw.height
        if (withGrid) {
            drawCoordinateGrid(raw, srcW, srcH)
        }
        val encoded = encodeBitmap(raw, quality, maxWidth)
        raw.recycle()
        return JSONObject()
            .put("ok", true)
            .put("displayId", displayId)
            .put("width", encoded.width)
            .put("height", encoded.height)
            .put("sourceWidth", srcW)
            .put("sourceHeight", srcH)
            .put("jpegBase64", encoded.base64)
    }

    private fun drawCoordinateGrid(bmp: Bitmap, logicalW: Int, logicalH: Int) {
        try {
            val canvas = android.graphics.Canvas(bmp)
            val w = bmp.width.toFloat()
            val h = bmp.height.toFloat()
            val step = if (logicalW >= 1000) 200 else 100
            val linePaint = android.graphics.Paint().apply {
                color = android.graphics.Color.argb(105, 0, 229, 255)
                strokeWidth = (w / 420f).coerceAtLeast(1.2f)
            }
            val bgPaint = android.graphics.Paint().apply {
                color = android.graphics.Color.argb(185, 0, 0, 0)
            }
            val fgPaint = android.graphics.Paint().apply {
                color = android.graphics.Color.rgb(0, 255, 224)
            }
            val pxScale = (w / 240f).coerceIn(2f, 4f)

            var x = step
            while (x < logicalW) {
                val px = (x.toFloat() / logicalW) * w
                canvas.drawLine(px, 0f, px, h, linePaint)
                drawBitmapDigits(canvas, x.toString(), px, 4f, pxScale, bgPaint, fgPaint, centerX = true)
                x += step
            }

            var y = step
            while (y < logicalH) {
                val py = (y.toFloat() / logicalH) * h
                canvas.drawLine(0f, py, w, py, linePaint)
                drawBitmapDigits(canvas, y.toString(), 4f, py - (2.5f * pxScale), pxScale, bgPaint, fgPaint, centerX = false)
                y += step
            }
        } catch (_: Throwable) {
        }
    }

    private fun drawBitmapDigits(
        canvas: android.graphics.Canvas,
        text: String,
        x: Float,
        y: Float,
        s: Float,
        bgPaint: android.graphics.Paint,
        fgPaint: android.graphics.Paint,
        centerX: Boolean,
    ) {
        // 3x5 pixel font for digits 0-9 (zero Typeface dependency in headless app_process)
        val glyphs = arrayOf(
            intArrayOf(7, 5, 5, 5, 7), // 0
            intArrayOf(2, 6, 2, 2, 7), // 1
            intArrayOf(7, 1, 7, 4, 7), // 2
            intArrayOf(7, 1, 7, 1, 7), // 3
            intArrayOf(5, 5, 7, 1, 1), // 4
            intArrayOf(7, 4, 7, 1, 7), // 5
            intArrayOf(7, 4, 7, 5, 7), // 6
            intArrayOf(7, 1, 1, 1, 1), // 7
            intArrayOf(7, 5, 7, 5, 7), // 8
            intArrayOf(7, 5, 7, 1, 7), // 9
        )
        val totalW = text.length * 4f * s - s
        val totalH = 5f * s
        val startX = if (centerX) x - totalW / 2f else x
        val pad = s
        canvas.drawRect(startX - pad, y - pad, startX + totalW + pad, y + totalH + pad, bgPaint)
        var cx = startX
        for (ch in text) {
            val idx = ch - '0'
            if (idx in 0..9) {
                val rows = glyphs[idx]
                for (r in 0 until 5) {
                    val bits = rows[r]
                    for (c in 0 until 3) {
                        if ((bits and (1 shl (2 - c))) != 0) {
                            canvas.drawRect(cx + c * s, y + r * s, cx + (c + 1) * s, y + (r + 1) * s, fgPaint)
                        }
                    }
                }
            }
            cx += 4f * s
        }
    }

    private data class EncodedFrame(val base64: String, val width: Int, val height: Int)

    private fun encodeBitmap(src: Bitmap, quality: Int, maxWidth: Int): EncodedFrame {
        val scaled = if (maxWidth > 0 && src.width > maxWidth) {
            val targetH = (src.height * (maxWidth.toFloat() / src.width)).toInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(src, maxWidth, targetH, true)
        } else {
            src
        }
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(20, 95), out)
        val w = scaled.width
        val h = scaled.height
        if (scaled !== src) scaled.recycle()
        return EncodedFrame(
            base64 = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP),
            width = w,
            height = h,
        )
    }

    private fun dumpUi(displayId: Int): JSONObject {
        val nodes = JSONArray()
        var resumedActivity = ""
        val focusRes = runShell("dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity|displayId=$displayId' | head -n 20")
        resumedActivity = focusRes.stdout.trim()

        if (displayId == 0) {
            val dumpRes = runShell("uiautomator dump /data/local/tmp/luna_ui.xml && cat /data/local/tmp/luna_ui.xml")
            val xmlStart = dumpRes.stdout.indexOf("<?xml")
            if (xmlStart >= 0) {
                parseUiXml(dumpRes.stdout.substring(xmlStart), nodes)
            }
        }

        return JSONObject()
            .put("ok", true)
            .put("displayId", displayId)
            .put("activity", resumedActivity)
            .put("nodes", nodes)
    }

    private fun parseUiXml(xml: String, out: JSONArray) {
        try {
            val factory = XmlPullParserFactory.newInstance()
            val parser = factory.newPullParser()
            parser.setInput(StringReader(xml))
            var event = parser.eventType
            val boundsRegex = Regex("""\[(\d+),(\d+)]\[(\d+),(\d+)]""")
            while (event != XmlPullParser.END_DOCUMENT && out.length() < 80) {
                if (event == XmlPullParser.START_TAG && parser.name == "node") {
                    val text = parser.getAttributeValue(null, "text") ?: ""
                    val desc = parser.getAttributeValue(null, "content-desc") ?: ""
                    val clickable = parser.getAttributeValue(null, "clickable") == "true"
                    val editable = (parser.getAttributeValue(null, "class") ?: "").contains("EditText")
                    val boundsStr = parser.getAttributeValue(null, "bounds") ?: ""
                    if (text.isNotEmpty() || desc.isNotEmpty() || clickable || editable) {
                        val m = boundsRegex.find(boundsStr)
                        if (m != null) {
                            val l = m.groupValues[1].toInt()
                            val t = m.groupValues[2].toInt()
                            val r = m.groupValues[3].toInt()
                            val b = m.groupValues[4].toInt()
                            if (r > l && b > t) {
                                out.put(
                                    JSONObject()
                                        .put("text", text)
                                        .put("desc", desc)
                                        .put("clickable", clickable)
                                        .put("editable", editable)
                                        .put("cx", (l + r) / 2)
                                        .put("cy", (t + b) / 2)
                                        .put("bounds", JSONArray().put(l).put(t).put(r).put(b)),
                                )
                            }
                        }
                    }
                }
                event = parser.next()
            }
        } catch (_: Exception) {
        }
    }

    private fun injectInputEvent(event: InputEvent): Boolean {
        return try {
            val imInstance = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val cls = Class.forName("android.hardware.input.InputManagerGlobal")
                cls.getMethod("getInstance").invoke(null)
            } else {
                val cls = Class.forName("android.hardware.input.InputManager")
                cls.getMethod("getInstance").invoke(null)
            }
            val method = imInstance.javaClass.getMethod(
                "injectInputEvent",
                InputEvent::class.java,
                Int::class.javaPrimitiveType,
            )
            // INJECT_INPUT_EVENT_MODE_WAIT_FOR_FINISH = 2
            method.invoke(imInstance, event, 2) as? Boolean ?: true
        } catch (_: Throwable) {
            false
        }
    }

    private fun setEventDisplayId(event: InputEvent, displayId: Int) {
        try {
            val m = InputEvent::class.java.getMethod("setDisplayId", Int::class.javaPrimitiveType)
            m.invoke(event, displayId)
        } catch (_: Throwable) {
        }
    }

    @Volatile
    private var cachedTouchDeviceId: Int = -1
    private val rng = java.util.Random()

    private fun touchDeviceId(): Int {
        if (cachedTouchDeviceId >= 0) return cachedTouchDeviceId
        try {
            for (id in InputDevice.getDeviceIds()) {
                val dev = InputDevice.getDevice(id) ?: continue
                if ((dev.sources and InputDevice.SOURCE_TOUCHSCREEN) == InputDevice.SOURCE_TOUCHSCREEN) {
                    cachedTouchDeviceId = id
                    return id
                }
            }
        } catch (_: Throwable) {
        }
        cachedTouchDeviceId = 0
        return 0
    }

    private fun obtainFingerEvent(
        downTime: Long,
        eventTime: Long,
        action: Int,
        x: Float,
        y: Float,
        pressure: Float,
        displayId: Int,
    ): MotionEvent {
        val props = arrayOf(
            MotionEvent.PointerProperties().apply {
                id = 0
                toolType = MotionEvent.TOOL_TYPE_FINGER
            },
        )
        val major = 20f + rng.nextFloat() * 14f
        val minor = major * (0.72f + rng.nextFloat() * 0.18f)
        val coords = arrayOf(
            MotionEvent.PointerCoords().apply {
                this.x = x
                this.y = y
                this.pressure = pressure.coerceIn(0.15f, 0.92f)
                this.size = 0.07f + rng.nextFloat() * 0.06f
                this.touchMajor = major
                this.touchMinor = minor
                this.toolMajor = major
                this.toolMinor = minor
                this.orientation = (rng.nextFloat() - 0.5f) * 0.35f
            },
        )
        val ev = MotionEvent.obtain(
            downTime,
            eventTime,
            action,
            1,
            props,
            coords,
            0,
            0,
            1.0f,
            1.0f,
            if (displayId > 0) 0 else touchDeviceId(),
            0,
            InputDevice.SOURCE_TOUCHSCREEN,
            0,
        )
        setEventDisplayId(ev, displayId)
        return ev
    }

    private fun jitter(maxPx: Float): Float = (rng.nextFloat() * 2f - 1f) * maxPx

    private fun injectTap(displayId: Int, x: Float, y: Float): JSONObject {
        val tx = (x + jitter(0.5f)).coerceAtLeast(1f)
        val ty = (y + jitter(0.5f)).coerceAtLeast(1f)
        val basePressure = 0.48f + rng.nextFloat() * 0.24f
        val now = SystemClock.uptimeMillis()

        val down = obtainFingerEvent(now, now, MotionEvent.ACTION_DOWN, tx, ty, basePressure * 0.85f, displayId)
        val okDown = injectInputEvent(down)
        down.recycle()

        val dwell = 40L + rng.nextInt(32)
        SystemClock.sleep(dwell / 2)

        val mx = (tx + jitter(0.3f)).coerceAtLeast(1f)
        val my = (ty + jitter(0.3f)).coerceAtLeast(1f)
        val move = obtainFingerEvent(now, SystemClock.uptimeMillis(), MotionEvent.ACTION_MOVE, mx, my, basePressure, displayId)
        injectInputEvent(move)
        move.recycle()

        SystemClock.sleep(dwell - dwell / 2)

        val up = obtainFingerEvent(now, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, mx, my, basePressure * 0.4f, displayId)
        val okUp = injectInputEvent(up)
        up.recycle()

        if (!okDown || !okUp) {
            val fallback = runShell("input -d $displayId tap ${x.toInt()} ${y.toInt()}")
            return JSONObject().put("ok", fallback.exitCode == 0).put("fallback", true)
        }
        return JSONObject().put("ok", true)
    }

    private fun injectLongPress(displayId: Int, x: Float, y: Float, durationMs: Long): JSONObject {
        val tx = (x + jitter(2.0f)).coerceAtLeast(1f)
        val ty = (y + jitter(2.0f)).coerceAtLeast(1f)
        val basePressure = 0.55f + rng.nextFloat() * 0.2f
        val now = SystemClock.uptimeMillis()

        val down = obtainFingerEvent(now, now, MotionEvent.ACTION_DOWN, tx, ty, basePressure, displayId)
        val okDown = injectInputEvent(down)
        down.recycle()

        val total = durationMs.coerceIn(220, 3000)
        val chunks = 4
        for (i in 1..chunks) {
            SystemClock.sleep(total / chunks)
            val move = obtainFingerEvent(
                now,
                SystemClock.uptimeMillis(),
                MotionEvent.ACTION_MOVE,
                (tx + jitter(1.2f)).coerceAtLeast(1f),
                (ty + jitter(1.2f)).coerceAtLeast(1f),
                basePressure + jitter(0.05f),
                displayId,
            )
            injectInputEvent(move)
            move.recycle()
        }

        val up = obtainFingerEvent(now, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, tx, ty, 0.25f, displayId)
        val okUp = injectInputEvent(up)
        up.recycle()
        return JSONObject().put("ok", okDown && okUp)
    }

    private fun injectSwipe(
        displayId: Int,
        x1: Float,
        y1: Float,
        x2: Float,
        y2: Float,
        durationMs: Long,
    ): JSONObject {
        val steps = 14 + rng.nextInt(6)
        val dur = (durationMs.coerceIn(110, 2000) + rng.nextInt(35) - 15).coerceAtLeast(90)
        val sx = (x1 + jitter(3.0f)).coerceAtLeast(1f)
        val sy = (y1 + jitter(3.0f)).coerceAtLeast(1f)
        val ex = (x2 + jitter(3.0f)).coerceAtLeast(1f)
        val ey = (y2 + jitter(3.0f)).coerceAtLeast(1f)

        // Quadratic Bezier control point with natural perpendicular arc
        val dx = ex - sx
        val dy = ey - sy
        val dist = kotlin.math.hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(1f)
        val bend = (12f + rng.nextFloat() * 18f) * (if (rng.nextBoolean()) 1f else -1f)
        val cpx = (sx + ex) * 0.5f + (-dy / dist) * bend
        val cpy = (sy + ey) * 0.5f + (dx / dist) * bend

        val basePressure = 0.52f + rng.nextFloat() * 0.2f
        val start = SystemClock.uptimeMillis()
        val down = obtainFingerEvent(start, start, MotionEvent.ACTION_DOWN, sx, sy, basePressure * 0.8f, displayId)
        val okDown = injectInputEvent(down)
        down.recycle()

        var lastX = sx
        var lastY = sy
        for (i in 1..steps) {
            val linear = i.toFloat() / steps
            // Smooth cubic ease-in-out velocity curve
            val t = if (linear < 0.5f) {
                4f * linear * linear * linear
            } else {
                1f - (-2f * linear + 2f).let { it * it * it } / 2f
            }
            val omt = 1f - t
            val cx = (omt * omt * sx + 2f * omt * t * cpx + t * t * ex + jitter(1.1f)).coerceAtLeast(1f)
            val cy = (omt * omt * sy + 2f * omt * t * cpy + t * t * ey + jitter(1.1f)).coerceAtLeast(1f)
            lastX = cx
            lastY = cy
            val stepSleep = (dur / steps + rng.nextInt(5) - 2).coerceAtLeast(4)
            SystemClock.sleep(stepSleep)
            val p = basePressure * (0.85f + 0.25f * kotlin.math.sin(linear * Math.PI).toFloat())
            val move = obtainFingerEvent(start, SystemClock.uptimeMillis(), MotionEvent.ACTION_MOVE, cx, cy, p, displayId)
            injectInputEvent(move)
            move.recycle()
        }

        val up = obtainFingerEvent(start, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, lastX, lastY, 0.22f, displayId)
        val okUp = injectInputEvent(up)
        up.recycle()

        if (!okDown || !okUp) {
            val fallback = runShell("input -d $displayId swipe ${x1.toInt()} ${y1.toInt()} ${x2.toInt()} ${y2.toInt()} $dur")
            return JSONObject().put("ok", fallback.exitCode == 0).put("fallback", true)
        }
        return JSONObject().put("ok", true)
    }

    private fun injectKey(displayId: Int, keyCode: Int): JSONObject {
        val now = SystemClock.uptimeMillis()
        val down = KeyEvent(
            now,
            now,
            KeyEvent.ACTION_DOWN,
            keyCode,
            0,
            0,
            KeyCharacterMap.VIRTUAL_KEYBOARD,
            0,
            0,
            InputDevice.SOURCE_KEYBOARD,
        )
        setEventDisplayId(down, displayId)
        val okDown = injectInputEvent(down)

        val up = KeyEvent(
            now,
            SystemClock.uptimeMillis(),
            KeyEvent.ACTION_UP,
            keyCode,
            0,
            0,
            KeyCharacterMap.VIRTUAL_KEYBOARD,
            0,
            0,
            InputDevice.SOURCE_KEYBOARD,
        )
        setEventDisplayId(up, displayId)
        val okUp = injectInputEvent(up)

        if (!okDown || !okUp) {
            val fallback = runShell("input -d $displayId keyevent $keyCode")
            return JSONObject().put("ok", fallback.exitCode == 0).put("fallback", true)
        }
        return JSONObject().put("ok", true)
    }

    private fun injectText(displayId: Int, text: String): JSONObject {
        val isAsciiSimple = text.all { it.code in 32..126 }
        if (isAsciiSimple) {
            // Native KeyCharacterMap injection works directly on virtual displays without needing IME focus
            try {
                val kcm = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD)
                val events = kcm.getEvents(text.toCharArray())
                if (events != null && events.isNotEmpty()) {
                    var allOk = true
                    for (ev in events) {
                        val now = SystemClock.uptimeMillis()
                        val stamped = KeyEvent(
                            now,
                            now,
                            ev.action,
                            ev.keyCode,
                            ev.repeatCount,
                            ev.metaState,
                            KeyCharacterMap.VIRTUAL_KEYBOARD,
                            0,
                            0,
                            InputDevice.SOURCE_KEYBOARD,
                        )
                        setEventDisplayId(stamped, displayId)
                        if (!injectInputEvent(stamped)) {
                            allOk = false
                            break
                        }
                        if (ev.action == KeyEvent.ACTION_UP) {
                            SystemClock.sleep(10)
                        }
                    }
                    if (allOk) {
                        return JSONObject().put("ok", true)
                    }
                }
            } catch (_: Throwable) {
            }

            val escaped = text
                .replace("\\", "\\\\")
                .replace("\"", "\\\"")
                .replace("'", "\\'")
                .replace(" ", "%s")
                .replace("&", "\\&")
                .replace("(", "\\(")
                .replace(")", "\\)")
                .replace(";", "\\;")
                .replace("<", "\\<")
                .replace(">", "\\>")
                .replace("|", "\\|")
                .replace("$", "\\$")
                .replace("`", "\\`")
            val res = runShell("input -d $displayId text \"$escaped\"")
            return JSONObject().put("ok", res.exitCode == 0).put("stderr", res.stderr.trim())
        }

        // Unicode / CJK: set clipboard then paste
        val b64 = Base64.encodeToString(text.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
        runShell("echo '$b64' | base64 -d | cmd clipboard set-text 2>/dev/null || true")
        return injectKey(displayId, KeyEvent.KEYCODE_PASTE)
    }

    private data class ShellResult(val exitCode: Int, val stdout: String, val stderr: String)

    private fun startPowerKeyWatcher(pkg: String): JSONObject {
        if (Process.myUid() != 0) {
            return JSONObject().put("ok", false).put("error", "getevent power watcher requires root")
        }
        stopPowerKeyWatcher()
        powerWatcherRunning.set(true)
        Thread({
            try {
                val proc = ProcessBuilder("getevent", "-l").redirectErrorStream(true).start()
                powerWatcherProcess = proc
                val reader = BufferedReader(InputStreamReader(proc.inputStream))
                var downAt = 0L
                var fired = false
                while (powerWatcherRunning.get()) {
                    val line = reader.readLine() ?: break
                    if (line.contains("KEY_POWER")) {
                        if (line.contains("DOWN")) {
                            downAt = System.currentTimeMillis()
                            fired = false
                            val stamp = downAt
                            executor.execute {
                                Thread.sleep(480)
                                if (powerWatcherRunning.get() && downAt == stamp && !fired) {
                                    fired = true
                                    runShell("am start -a android.intent.action.ASSIST -n $pkg/.assistant.LunaAssistActivity --user 0 2>/dev/null || true")
                                }
                            }
                        } else if (line.contains("UP")) {
                            downAt = 0L
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }, "LunaPowerWatcher").apply { isDaemon = true }.start()
        return JSONObject().put("ok", true)
    }

    private fun stopPowerKeyWatcher() {
        powerWatcherRunning.set(false)
        try {
            powerWatcherProcess?.destroy()
        } catch (_: Throwable) {
        }
        powerWatcherProcess = null
    }

    private fun runShell(cmd: String): ShellResult {
        return try {
            val proc = ProcessBuilder("sh", "-c", cmd).start()
            val stdout = proc.inputStream.bufferedReader().readText()
            val stderr = proc.errorStream.bufferedReader().readText()
            val code = proc.waitFor()
            ShellResult(code, stdout, stderr)
        } catch (e: Throwable) {
            ShellResult(-1, "", "${e.javaClass.simpleName}: ${e.message}")
        }
    }
}
