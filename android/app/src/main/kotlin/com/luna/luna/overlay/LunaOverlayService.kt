package com.luna.luna.overlay

import android.animation.ValueAnimator
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.ColorStateList
import com.luna.luna.voice.ActivationChime
import com.luna.luna.voice.SpeechPlayer
import com.luna.luna.voice.VoiceModels
import com.luna.luna.voice.DictationActivity
import com.luna.luna.assistant.LunaAssistActivity
import com.luna.luna.MainActivity
import android.app.PendingIntent
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.RuntimeShader
import android.graphics.SweepGradient
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.TextUtils
import android.text.TextWatcher
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Base64
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.luna.luna.bridge.LunaDaemonManager
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.abs

class LunaOverlayService : Service() {
    companion object {
        private const val CHANNEL_ID = "luna_overlay_channel"
        private const val TASK_CHANNEL = "luna_task_status"
        private const val NOTIF_ID = 1091

        const val ACTION_START = "com.luna.luna.overlay.START"
        const val ACTION_STOP = "com.luna.luna.overlay.STOP"
        const val ACTION_UPDATE = "com.luna.luna.overlay.UPDATE"
        const val ACTION_SET_EXPANDED = "com.luna.luna.overlay.SET_EXPANDED"
        @Volatile
        internal var running: LunaOverlayService? = null
            private set
        val isRunning get() = running != null

        @Volatile
        var eventListener: ((Map<String, Any?>) -> Unit)? = null

        private val pendingEvents = mutableListOf<Map<String, Any?>>()

        fun flushPendingEvents() {
            val listener = eventListener ?: return
            val copy: List<Map<String, Any?>>
            synchronized(pendingEvents) {
                copy = pendingEvents.toList()
                pendingEvents.clear()
            }
            for (ev in copy) {
                listener.invoke(ev)
            }
        }

        fun sendUpdate(context: Context, state: Map<String, Any?>) {
            if (!isRunning) return
            val intent = Intent(context, LunaOverlayService::class.java).apply {
                action = ACTION_UPDATE
                putExtra("modelUsage", state["modelUsage"] as? String ?: "")
                putExtra("status", state["status"] as? String ?: "idle")
                putExtra("title", state["title"] as? String ?: "Zenith Skyfall")
                putExtra("step", state["step"] as? String ?: "")
                putExtra("app", state["app"] as? String ?: "")
                putExtra("displayId", (state["displayId"] as? Number)?.toInt() ?: -1)
                putExtra("confirmPrompt", state["confirmPrompt"] as? String ?: "")
                putExtra("result", state["result"] as? String ?: "")
            }
            context.startService(intent)
        }

        fun setExpanded(context: Context, expanded: Boolean) {
            if (!isRunning) return
            val intent = Intent(context, LunaOverlayService::class.java).apply {
                action = ACTION_SET_EXPANDED
                putExtra("expanded", expanded)
            }
            context.startService(intent)
        }
    }

    // Font Awesome solid glyph, centred in the view.
    private class FaIconView(
        context: Context,
        icon: String,
        color: Int,
    ) : View(context) {
        private val glyph = when (icon) {
            "plus" -> "\u002b"
            "x" -> "\uf00d"
            "arrow-up" -> "\uf062"
            "open" -> "\uf08e"
            "mic" -> "\uf130"
            "expand" -> "\uf065"
            else -> "\uf066"
        }
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            typeface = context.resources.getFont(com.luna.luna.R.font.fa_solid)
            textAlign = Paint.Align.CENTER
        }

        override fun onDraw(canvas: Canvas) {
            paint.textSize = minOf(width, height) * 0.62f
            val metrics = paint.fontMetrics
            canvas.drawText(glyph, width / 2f, height / 2f - (metrics.ascent + metrics.descent) / 2f, paint)
        }
    }

    private class ChromaticLiquidGlowFrame(
        context: Context,
        private val padPx: Float,
        private val radiusPx: Float,
    ) : FrameLayout(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        private var timeSec = 0f
        private val animator = ValueAnimator.ofFloat(0f, 6.283185f).apply {
            duration = 22000L
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener {
                timeSec = it.animatedValue as Float
                invalidate()
            }
        }

        private val agslSource = """
            uniform float2 uSize;
            uniform float uTime;
            uniform float uPad;
            uniform float uRadius;

            float sdRoundBox(float2 p, float2 b, float r) {
                float2 q = abs(p) - b + r;
                return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
            }

            half4 main(float2 fragCoord) {
                float2 center = uSize * 0.5;
                float2 halfInner = max(center - float2(uPad, uPad), float2(1.0, 1.0));
                float2 p = fragCoord - center;
                float d = sdRoundBox(p, halfInner, uRadius);

                // Slow organic liquid-metal shape morphing along the card rim
                float ang = atan(p.y, p.x);
                float morph = sin(ang * 3.0 + uTime * 2.0) * (uPad * 0.16)
                            + cos(ang * 5.0 - uTime * 3.0) * (uPad * 0.09)
                            + sin(ang * 2.0 - uTime * 1.0 + (p.x - p.y) * 0.008) * (uPad * 0.10);
                float dm = d - morph;

                // Viscous silver/mercury liquid-metal specular waves
                float flow = sin(ang * 2.0 + uTime * 1.0 + morph * 0.15) * 0.5 + 0.5;
                float ridge = sin(ang * 4.0 - uTime * 2.0 + (p.x + p.y) * 0.01) * 0.5 + 0.5;
                float spec = pow(clamp(flow * 0.55 + ridge * 0.45, 0.0, 1.0), 3.2);
                float glint = pow(max(0.0, sin(ang * 3.0 - uTime * 1.0 + ridge * 2.2)), 8.0);

                // True metallic mercury palette (gunmetal -> polished silver -> white chrome)
                // with a very subtle cool metallic pearl sheen
                float3 gunmetal = float3(0.36, 0.40, 0.46);
                float3 silver = float3(0.78, 0.82, 0.87);
                float3 chrome = float3(0.97, 0.98, 1.00);
                float3 tint = float3(
                    0.04 * sin(ang + uTime),
                    0.03 * sin(ang + uTime + 2.1),
                    0.06 * sin(ang + uTime + 4.2)
                );
                float3 col = mix(gunmetal, silver, spec) + tint;
                col = mix(col, chrome, glint * 0.78);

                // Liquid-metal body + soft edge falloff to exact 0.0 before view bounds
                float edgeMask = smoothstep(uPad * 0.96, uPad * 0.16, d);
                float rim = exp(-abs(dm) / max(uPad * 0.15, 2.2));
                float bloom = exp(-max(dm, 0.0) / max(uPad * 0.36, 4.8)) * smoothstep(-2.5, 1.5, dm);
                float alpha = clamp((rim * 0.92 + bloom * 0.62) * edgeMask, 0.0, 1.0);
                if (d < -uPad * 0.15) {
                    alpha = 0.0;
                }
                return half4(col * alpha, alpha);
            }
        """.trimIndent()

        private val runtimeShader: Any? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                RuntimeShader(agslSource)
            } catch (_: Throwable) {
                null
            }
        } else {
            null
        }

        private val fallbackColors = intArrayOf(
            Color.parseColor("#6A657C"),
            Color.parseColor("#E3DDF0"),
            Color.parseColor("#F3F0FA"),
            Color.parseColor("#9891AD"),
            Color.parseColor("#C9C0DE"),
            Color.parseColor("#6A657C"),
        )
        private val fallbackMatrix = Matrix()
        private val fallbackRect = RectF()

        init {
            setWillNotDraw(false)
            val pad = padPx.toInt()
            setPadding(pad, pad, pad, pad)
            clipToPadding = false
            clipChildren = false
        }

        override fun setVisibility(visibility: Int) {
            super.setVisibility(visibility)
            if (visibility == View.VISIBLE && isAttachedToWindow) {
                if (!animator.isStarted) animator.start()
            } else {
                if (animator.isRunning) animator.cancel()
            }
        }

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            if (visibility == View.VISIBLE && !animator.isStarted) {
                animator.start()
            }
        }

        override fun onDetachedFromWindow() {
            if (animator.isRunning) animator.cancel()
            super.onDetachedFromWindow()
        }

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && runtimeShader is RuntimeShader) {
                runtimeShader.setFloatUniform("uSize", w, h)
                runtimeShader.setFloatUniform("uTime", timeSec)
                runtimeShader.setFloatUniform("uPad", padPx)
                runtimeShader.setFloatUniform("uRadius", radiusPx)
                paint.shader = runtimeShader
                paint.style = Paint.Style.FILL
                canvas.drawRect(0f, 0f, w, h, paint)
            } else {
                val sg = SweepGradient(w / 2f, h / 2f, fallbackColors, null)
                fallbackMatrix.setRotate((timeSec * 45f) % 360f, w / 2f, h / 2f)
                sg.setLocalMatrix(fallbackMatrix)
                paint.shader = sg
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = padPx * 0.45f
                fallbackRect.set(padPx * 0.85f, padPx * 0.85f, w - padPx * 0.85f, h - padPx * 0.85f)
                canvas.drawRoundRect(fallbackRect, radiusPx, radiusPx, paint)
            }
            super.onDraw(canvas)
        }
    }

    private lateinit var windowManager: WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val bgExecutor = Executors.newSingleThreadExecutor()

    private var rootView: View? = null
    private var params: WindowManager.LayoutParams? = null
    private var expanded = false
    private var closing = false
    private var cardHost: TaskCardActivity? = null
    internal val dictating get() = listeningVoice
    private val checkCardFocus = Runnable {
        if (expanded && unlocked && !listeningVoice && cardHost == null &&
            rootView?.hasWindowFocus() == false) {
            runCatching {
                startActivity(Intent(this, TaskCardActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
            }.onFailure { setBoxExpanded(false) }
        }
    }
    private val power by lazy { getSystemService(PowerManager::class.java) }
    private val taskCpu by lazy {
        power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Skyfall:Task").apply {
            setReferenceCounted(false)
        }
    }
    private val unlocked get() = power.isInteractive &&
        !getSystemService(android.app.KeyguardManager::class.java).isKeyguardLocked
    private val screenOff = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_OFF && (expanded || closing)) setBoxExpanded(false)
        }
    }

    private fun updateTaskPower() {
        // Renew on progress only, so a wedged engine cannot hold the CPU indefinitely.
        if (currentStatus == "running") taskCpu.acquire(180_000L)
        else if (taskCpu.isHeld) taskCpu.release()
    }
    private var hasPreviewFrame = false
    private var previewGeneration = 0
    private var fetchingFrame = false

    // Current task state
    private var currentStatus = "idle"
    private val needsResponse get() = currentStatus == "confirm" || currentStatus == "clarify" || currentStatus == "takeover"
    private val isPaused get() = currentStatus == "paused" || currentStatus == "manual"
    private val isActiveTask get() = currentStatus == "running" || isPaused || needsResponse
    private val hasReply get() = currentStatus == "done" || currentStatus == "report"
    private var currentTitle = "Zenith Skyfall"
    private var currentStep = ""
    private var modelUsage = ""
    private var currentApp = ""
    private var currentDisplayId = -1
    private var currentConfirmPrompt = ""
    private var currentResult = ""
    private var lastSourceW = 720
    private var lastSourceH = 1280

    // Views
    private var sheetContainer: View? = null
    private val bodyFont by lazy { Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/DMSans.ttf") }
    private val labelFont by lazy {
        Typeface.Builder(assets, "flutter_assets/assets/fonts/DMSans.ttf")
            .setFontVariationSettings("'wght' 650").build() ?: bodyFont
    }
    private lateinit var layoutVoiceHeader: (Boolean) -> Unit
    private lateinit var sendButton: View
    private val voicePrefs by lazy { getSharedPreferences("voice", MODE_PRIVATE) }
    private lateinit var readAloud: android.widget.Switch
    private val voiceChanges = SharedPreferences.OnSharedPreferenceChangeListener { prefs, key ->
        if (key == "auto") readAloud.isChecked = prefs.getBoolean(key, false)
        if (key == VoiceModels.KEY) refreshUi()
    }
    private var headerTitle: TextView? = null
    private var statusBadgeContainer: LinearLayout? = null
    private var statusBadgeDot: View? = null
    private var statusSubtitle: TextView? = null
    private var replyActionsRow: LinearLayout? = null
    private var resultTextView: TextView? = null

    private var previewWrapper: FrameLayout? = null
    private var previewImage: ImageView? = null
    private var previewFrame: FrameLayout? = null
    private var previewGrow: View? = null
    private var previewShrink: View? = null
    private var previewLarge = true

    private var activeActionsRow: LinearLayout? = null
    private var takeOverBtn: TextView? = null
    private var pauseBtn: TextView? = null

    private var confirmCard: LinearLayout? = null
    private var confirmText: TextView? = null
    private var confirmAction: TextView? = null

    private var inputField: EditText? = null
    private var micBtnView: FrameLayout? = null
    private var listeningVoice = false
    private var reading = false
    private var listenButton: TextView? = null
    private var message: TextView? = null
    private var contentScroll: android.widget.ScrollView? = null
    private var rendered = ""

    private val previewPoller = object : Runnable {
        override fun run() {
            if (!isRunning) return
            if (!fetchingFrame && currentDisplayId > 0 && expanded && !listeningVoice && isActiveTask) {
                fetchPreviewFrame(currentDisplayId)
            }
            mainHandler.postDelayed(this, 450)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        startForegroundWithNotif()
        buildAndAttachOverlay()
        registerReceiver(screenOff, android.content.IntentFilter(Intent.ACTION_SCREEN_OFF))
        voicePrefs.registerOnSharedPreferenceChangeListener(voiceChanges)
        running = this
        mainHandler.post(previewPoller)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                if (intent.getBooleanExtra("expand", false)) {
                    summonCard()
                    mainHandler.post { MainActivity.ensureEngine(this) }
                }
            }
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                val previous = currentResult
                val previousStatus = currentStatus
                currentStatus = intent.getStringExtra("status") ?: currentStatus
                updateTaskPower()
                currentTitle = intent.getStringExtra("title") ?: currentTitle
                currentStep = intent.getStringExtra("step") ?: currentStep
                modelUsage = intent.getStringExtra("modelUsage").orEmpty()
                currentApp = intent.getStringExtra("app") ?: currentApp
                val incomingVd = intent.getIntExtra("displayId", currentDisplayId)
                if (currentDisplayId != incomingVd) {
                    previewGeneration++
                    hasPreviewFrame = false
                    previewImage?.setImageDrawable(null)
                    currentDisplayId = incomingVd
                }
                currentConfirmPrompt = intent.getStringExtra("confirmPrompt") ?: ""
                currentResult = intent.getStringExtra("result") ?: ""
                if (expanded && previousStatus != currentStatus && !listeningVoice) {
                    setWindowFocusable(currentStatus != "running" || currentDisplayId > 0)
                }
                val newAnswer = currentResult.isNotBlank() &&
                    (previous != currentResult || previousStatus != currentStatus)
                if (reading && (newAnswer || !hasReply)) SpeechPlayer.stop()
                if (newAnswer || previousStatus != currentStatus) startForegroundWithNotif()
                val promptArrived = needsResponse && previousStatus != currentStatus
                val alreadyOpen = expanded
                if ((promptArrived || newAnswer) && !expanded && !listeningVoice && unlocked) {
                    setBoxExpanded(true, passive = true)
                }
                // Android may have hidden the open card while the task ran; show the reply in the fallback.
                if ((promptArrived || newAnswer) && alreadyOpen && cardHost == null) {
                    mainHandler.removeCallbacks(checkCardFocus)
                    mainHandler.postDelayed(checkCardFocus, 650)
                }
                if (newAnswer && hasReply && alreadyOpen && !listeningVoice && unlocked &&
                    voicePrefs.getBoolean("auto", false)) readReply()
                refreshUi()
            }
            ACTION_SET_EXPANDED -> {
                if (intent.getBooleanExtra("expanded", false)) summonCard() else setBoxExpanded(false)
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        unregisterReceiver(screenOff)
        if (taskCpu.isHeld) taskCpu.release()
        voicePrefs.unregisterOnSharedPreferenceChangeListener(voiceChanges)
        running = null
        mainHandler.removeCallbacks(checkCardFocus)
        cardHost?.finish()
        cardHost = null
        listeningVoice = false
        mainHandler.removeCallbacks(previewPoller)
        try {
            rootView?.let { windowManager.removeView(it) }
        } catch (_: Exception) {
        }
        if (reading) SpeechPlayer.stop()
        sheetContainer?.animate()?.cancel()
        bgExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun startForegroundWithNotif() {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val task = currentStatus != "idle"
        val channel = if (task) TASK_CHANNEL else CHANNEL_ID
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                channel,
                if (task) "Task Status" else "Zenith Skyfall",
                if (task) NotificationManager.IMPORTANCE_DEFAULT else NotificationManager.IMPORTANCE_LOW,
            )
            if (task) ch.setSound(null, null)
            ch.setShowBadge(false)
            nm.createNotificationChannel(ch)
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        if (Build.VERSION.SDK_INT >= 31 && task) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val notif = builder
            .setVisibility(if (task) Notification.VISIBILITY_PUBLIC else Notification.VISIBILITY_SECRET)
            .setCategory(Notification.CATEGORY_STATUS)
            .setContentTitle("Zenith Skyfall")
            .setContentText(when (currentStatus) {
                "running" -> "Task running · View progress"
                "stopped" -> "Task stopped"
                "paused" -> "Paused · Return to task"
                "manual" -> "You’re in control · Return to task"
                "takeover" -> "Your turn · Tap to take over"
                "clarify" -> "Skyfall needs your input"
                "confirm" -> "Waiting for your confirmation"
                "done" -> "Reply ready · Tap to read"
                "report" -> "Progress report · Tap to read"
                "error" -> "Task failed · Tap for details"
                else -> "Tap to ask Skyfall"
            })
            .setContentIntent(PendingIntent.getActivity(this, 19, Intent(this, LunaAssistActivity::class.java)
                .setAction(LunaAssistActivity.SHOW_TASK)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .setOnlyAlertOnce(true)
            .setSmallIcon(com.luna.luna.R.drawable.ic_zenith)
            .setOngoing(true)
            .build()
        startForeground(NOTIF_ID, notif)
    }

    private fun buildAndAttachOverlay() {
        val wrapper = object : FrameLayout(this) {
            override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
                super.onWindowFocusChanged(hasWindowFocus)
                if (hasWindowFocus) mainHandler.removeCallbacks(checkCardFocus)
            }

            override fun dispatchKeyEvent(event: KeyEvent?): Boolean {
                if (event?.keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP && expanded) {
                    setBoxExpanded(false)
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }

        val dm = resources.displayMetrics
        val glowPad = dp(12)
        val sheetWidth = minOf(dm.widthPixels - glowPad * 2, dp(480))

        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = FrameLayout.LayoutParams(sheetWidth, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER)
            setPadding(dp(14), dp(8), dp(14), dp(14))
            background = roundRect(Color.parseColor("#FFFFFF"), dp(24))
            elevation = dp(4).toFloat()
        }

        val glowHost = ChromaticLiquidGlowFrame(this, glowPad.toFloat(), dp(24).toFloat()).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER_HORIZONTAL,
            )
            visibility = View.GONE
            addView(sheet)
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
        }

        val cardIdentity = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(ImageView(context).apply {
                setImageResource(com.luna.luna.R.drawable.ic_zenith)
                setColorFilter(Color.parseColor("#5B34D6"))
            }, dp(36), dp(36))
            addView(TextView(context).apply {
                text = "Zenith Skyfall"
                textSize = 22f
                typeface = labelFont
                setTextColor(Color.parseColor("#1A1724"))
            })
        }
        readAloud = android.widget.Switch(this).apply {
            text = "Read Aloud"
            setTextColor(Color.parseColor("#1A1724"))
            textSize = 16f
            typeface = labelFont
            minHeight = dp(48)
            switchPadding = dp(6)
            thumbTintList = ColorStateList.valueOf(Color.WHITE)
            trackTintList = ColorStateList(
                arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()),
                intArrayOf(Color.parseColor("#5B34D6"), Color.parseColor("#6A657C")),
            )
            isChecked = voicePrefs.getBoolean("auto", false)
            setOnCheckedChangeListener { _, enabled ->
                if (enabled == voicePrefs.getBoolean("auto", false)) return@setOnCheckedChangeListener
                voicePrefs.edit().putBoolean("auto", enabled).apply()
                eventListener?.invoke(mapOf("type" to "auto_speak", "enabled" to enabled))
                if (!enabled) SpeechPlayer.stop()
                else if (hasReply && !reading) readReply()
            }
        }

        val headerClose = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            contentDescription = "Hide Skyfall"
            setOnClickListener { setBoxExpanded(false) }
        }
        headerClose.addView(
            FaIconView(this, "x", Color.parseColor("#6A657C")).apply {
                layoutParams = FrameLayout.LayoutParams(dp(34), dp(34), Gravity.CENTER)
            },
        )

        val request = TextView(this).apply {
            textSize = 17f
            typeface = bodyFont
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            setTextColor(Color.WHITE)
            background = roundRect(Color.parseColor("#5B34D6"), dp(18))
            setPadding(dp(14), dp(9), dp(14), dp(9))
            layoutParams = LinearLayout.LayoutParams(-2, -2, 0f).apply {
                gravity = Gravity.END
                marginStart = dp(32)
                bottomMargin = dp(8)
            }
        }
        val leading = FrameLayout(this).apply {
            addView(cardIdentity)
            addView(readAloud)
        }
        header.addView(leading, LinearLayout.LayoutParams(0, -2, 1f))
        val newChatLabel = TextView(this).apply {
            text = "New Chat"
            textSize = 16f
            typeface = labelFont
            setTextColor(Color.parseColor("#4424B0"))
            setPaddingRelative(0, 0, dp(8), 0)
        }
        val newChat = LinearLayout(this).apply {
            contentDescription = "New Chat"
            tooltipText = contentDescription
            gravity = Gravity.CENTER
            minimumWidth = dp(48)
            minimumHeight = dp(48)
            setPadding(dp(6), 0, dp(6), 0)
            background = roundRect(Color.parseColor("#EDE7FD"), dp(16))
            addView(FaIconView(context, "plus", Color.parseColor("#4424B0")), dp(30), dp(30))
            addView(newChatLabel)
            setOnClickListener {
                SpeechPlayer.stop()
                inputField?.text?.clear()
                currentStatus = "idle"
                updateTaskPower()
                currentTitle = "Zenith Skyfall"
                currentResult = ""
                currentStep = ""
                modelUsage = ""
                currentConfirmPrompt = ""
                currentApp = ""
                currentDisplayId = -1
                hasPreviewFrame = false
                previewGeneration++
                rendered = ""
                resultTextView?.text = ""
                previewImage?.setImageDrawable(null)
                showMessage(null)
                emitEvent(mapOf("type" to "new_chat"))
                refreshUi()
                startForegroundWithNotif()
            }
        }
        layoutVoiceHeader = { enabled ->
            cardIdentity.visibility = if (enabled) View.GONE else View.VISIBLE
            readAloud.visibility = if (enabled) View.VISIBLE else View.GONE
            leading.measure(0, 0)
            newChatLabel.visibility = View.VISIBLE
            newChat.measure(0, 0)
            val available = sheetWidth - sheet.paddingStart - sheet.paddingEnd
            if (leading.measuredWidth + newChat.measuredWidth + dp(56) > available) {
                newChatLabel.visibility = View.GONE
            }
        }
        layoutVoiceHeader(VoiceModels.enabled(this))
        header.addView(newChat)
        header.addView(headerClose)
        sheet.addView(header)

        // Let the task body shrink before the keyboard can clip the composer.
        val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val scroll = object : android.widget.ScrollView(this) {
            override fun onMeasure(widthSpec: Int, heightSpec: Int) {
                val limit = resources.displayMetrics.heightPixels / 2
                val spec = if (currentResult.isNotBlank() && !isActiveTask && MeasureSpec.getSize(heightSpec) > limit) {
                    MeasureSpec.makeMeasureSpec(limit, MeasureSpec.AT_MOST)
                } else heightSpec
                super.onMeasure(widthSpec, spec)
            }
        }.apply {
            layoutParams = LinearLayout.LayoutParams(-1, -2, 1f)
            addView(body, FrameLayout.LayoutParams(-1, -2))
        }
        contentScroll = scroll
        sheet.addView(scroll)
        body.addView(request)
        headerTitle = request

        // Visible Material 3 tonal status badge element (never tiny loose text)
        val statusBadge = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(9), dp(14), dp(9))
            background = roundRect(Color.parseColor("#EDE7FD"), dp(12))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            visibility = View.GONE
        }
        val statusDot = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(8), dp(8)).apply {
                marginEnd = dp(9)
            }
            background = roundRect(Color.parseColor("#5B34D6"), dp(99))
        }
        val subtitle = TextView(this).apply {
            setTextColor(Color.parseColor("#2E1687"))
            textSize = 16f
            typeface = labelFont
            setLineSpacing(dp(2).toFloat(), 1f)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        statusBadge.addView(statusDot)
        statusBadge.addView(subtitle)
        body.addView(statusBadge)
        statusBadgeContainer = statusBadge
        statusBadgeDot = statusDot
        statusSubtitle = subtitle

        val resTv = TextView(this).apply {
            setTextColor(Color.parseColor("#1A1724"))
            setPadding(dp(4), dp(8), dp(4), dp(10))
            setLineSpacing(dp(4).toFloat(), 1f)
            setTextIsSelectable(true)
            textSize = 17f
            typeface = bodyFont
            visibility = View.GONE
        }
        body.addView(resTv)
        val replyActions = LinearLayout(this).apply {
            setPadding(0, dp(6), 0, dp(12))
        }
        val listen = makeControlButton("Listen", "#EDE7FD", "#4424B0", "#EDE7FD").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f).apply { marginEnd = dp(8) }
            setOnClickListener { readReply() }
        }
        listenButton = listen
        val copyBtn = makeControlButton("Copy", "#F3F0FA", "#1A1724", "#F3F0FA").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f)
            setOnClickListener {
                try {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? android.content.ClipboardManager
                    cm?.setPrimaryClip(android.content.ClipData.newPlainText("Zenith Skyfall", currentResult))
                    text = "Copied"
                    postDelayed({ text = "Copy" }, 1400)
                } catch (_: Throwable) {
                }
            }
        }
        replyActions.addView(listen)
        replyActions.addView(copyBtn)
        sheet.addView(replyActions)
        replyActionsRow = replyActions
        resultTextView = resTv

        // Sleek centered 9:16 portrait live background screen inside the floating box
        val pvHolder = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            visibility = View.GONE
        }

        val pvFrame = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(0, 0, Gravity.CENTER_HORIZONTAL)
            background = roundRect(Color.parseColor("#14111C"), dp(18), Color.parseColor("#DAD3EA"), dp(1))
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, dp(18).toFloat())
                }
            }
            elevation = dp(4).toFloat()
        }

        val pvImg = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.parseColor("#14111C"))
            contentDescription = "Live screen. Double tap to take over."
            val detector = android.view.GestureDetector(context, object : android.view.GestureDetector.SimpleOnGestureListener() {
                override fun onDown(e: MotionEvent) = true
                override fun onDoubleTap(e: MotionEvent): Boolean {
                    if (currentStatus == "running") takeOverBtn?.performClick()
                    return true
                }
            })
            var touchDownX = 0f
            var touchDownY = 0f
            var touchDownTime = 0L
            var touchDisplay = -1
            setOnTouchListener { v, event ->
                val targetId = currentDisplayId
                if (targetId <= 0) return@setOnTouchListener false
                if (currentStatus == "running") {
                    touchDisplay = -1
                    detector.onTouchEvent(event)
                    return@setOnTouchListener true
                }
                if (currentStatus != "manual" && currentStatus != "takeover") return@setOnTouchListener true
                when (event.action) {
                    MotionEvent.ACTION_DOWN -> {
                        touchDisplay = targetId
                        v.parent.requestDisallowInterceptTouchEvent(true)
                        touchDownX = event.x
                        touchDownY = event.y
                        touchDownTime = System.currentTimeMillis()
                        true
                    }
                    MotionEvent.ACTION_UP -> {
                        if (touchDisplay != targetId) return@setOnTouchListener true
                        touchDisplay = -1
                        val dx = event.x - touchDownX
                        val dy = event.y - touchDownY
                        val dist = kotlin.math.hypot(dx.toDouble(), dy.toDouble())
                        val dur = (System.currentTimeMillis() - touchDownTime).coerceIn(80L, 900L)
                        val p1 = mapPreviewPoint(v, touchDownX, touchDownY)
                        if (dist > dp(16)) {
                            val p2 = mapPreviewPoint(v, event.x, event.y)
                            emitEvent(
                                mapOf(
                                    "type" to "preview_swipe",
                                    "displayId" to targetId,
                                    "x1" to p1.first,
                                    "y1" to p1.second,
                                    "x2" to p2.first,
                                    "y2" to p2.second,
                                    "durationMs" to dur.toInt(),
                                ),
                            )
                        } else {
                            emitEvent(
                                mapOf(
                                    "type" to "preview_tap",
                                    "displayId" to targetId,
                                    "x" to p1.first,
                                    "y" to p1.second,
                                ),
                            )
                        }
                        true
                    }
                    else -> true
                }
            }
        }

        val openMainBtn = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(30), dp(30), Gravity.TOP or Gravity.END).apply {
                topMargin = dp(8)
                marginEnd = dp(8)
            }
            background = roundRect(Color.parseColor("#B3000000"), dp(99))
            addView(
                FaIconView(this@LunaOverlayService, "open", Color.WHITE).apply {
                    layoutParams = FrameLayout.LayoutParams(dp(15), dp(15), Gravity.CENTER)
                },
            )
            contentDescription = "Open on this screen"
            setOnClickListener {
                if (currentStatus == "running") emitEvent(mapOf("type" to "pause"))
                emitEvent(mapOf("type" to "open_foreground", "app" to currentApp))
                setBoxExpanded(false)
            }
        }

        val sizeBtn = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(48), dp(48), Gravity.TOP or Gravity.START)
            contentDescription = "Resize live screen"
            val disc = FrameLayout(this@LunaOverlayService).apply {
                layoutParams = FrameLayout.LayoutParams(dp(30), dp(30), Gravity.CENTER)
                background = roundRect(Color.parseColor("#B3000000"), dp(99))
            }
            for (name in listOf("compress", "expand")) {
                val icon = FaIconView(this@LunaOverlayService, name, Color.WHITE).apply {
                    layoutParams = FrameLayout.LayoutParams(dp(15), dp(15), Gravity.CENTER)
                }
                if (name == "compress") previewShrink = icon else previewGrow = icon
                disc.addView(icon)
            }
            addView(disc)
            setOnClickListener {
                previewLarge = !previewLarge
                sizePreview()
            }
        }

        pvFrame.addView(pvImg)
        pvFrame.addView(openMainBtn)
        pvFrame.addView(sizeBtn)
        previewFrame = pvFrame
        sizePreview()
        pvHolder.addView(pvFrame)
        body.addView(pvHolder)
        previewWrapper = pvHolder
        previewImage = pvImg

        // Active monochrome controls (ONLY when running/paused or preview active)
        val actionsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            visibility = View.GONE
        }

        val toBtn = makeControlButton("Take Over", "#FFFFFF", "#1A1724", "#E3DDF0").apply {
            layoutParams = LinearLayout.LayoutParams(0, -2, 1.3f)
            setOnClickListener {
                emitEvent(mapOf("type" to "takeover_toggle"))
            }
        }
        val pBtn = makeControlButton("Pause", "#FFFFFF", "#1A1724", "#E3DDF0").apply {
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply {
                marginStart = dp(8)
            }
            setOnClickListener {
                val action = if (this@LunaOverlayService.isPaused) "resume" else "pause"
                emitEvent(mapOf("type" to action))
            }
        }
        val stBtn = makeControlButton("Stop", "#FFFFFF", "#DC2626", "#FECACA").apply {
            layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply {
                marginStart = dp(8)
            }
            setOnClickListener {
                emitEvent(mapOf("type" to "stop"))
            }
        }

        actionsRow.addView(toBtn)
        actionsRow.addView(pBtn)
        actionsRow.addView(stBtn)
        sheet.addView(actionsRow)

        activeActionsRow = actionsRow
        takeOverBtn = toBtn
        pauseBtn = pBtn

        // Confirmation card
        val cCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            background = roundRect(Color.parseColor("#F3F0FA"), dp(12), Color.parseColor("#E3DDF0"), dp(1))
            visibility = View.GONE
        }
        val cTxt = TextView(this).apply {
            setTextColor(Color.parseColor("#1A1724"))
            textSize = 16f
            typeface = labelFont
        }
        val cBtns = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                topMargin = dp(8)
            }
        }
        val cYes = makeControlButton("Confirm", "#5B34D6", "#FFFFFF", "#5B34D6").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f)
            setOnClickListener { emitEvent(mapOf("type" to "confirm_continue")) }
        }
        val cNo = makeControlButton("Stop", "#FFFFFF", "#B42318", "#E3DDF0").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f).apply {
                marginStart = dp(8)
            }
            setOnClickListener { emitEvent(mapOf("type" to "stop")) }
        }
        cBtns.addView(cYes)
        cBtns.addView(cNo)
        cCard.addView(cTxt)
        cCard.addView(cBtns)
        body.addView(cCard)

        confirmCard = cCard
        confirmText = cTxt
        confirmAction = cYes

        message = TextView(this).apply {
            textSize = 16f
            typeface = bodyFont
            setTextColor(Color.parseColor("#AE2828"))
            setPadding(0, dp(6), 0, dp(8))
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            visibility = View.GONE
            body.addView(this)
        }

        val inputRow = LinearLayout(this).apply {
            minimumHeight = dp(56)
            setPaddingRelative(dp(12), dp(4), dp(4), dp(4))
            background = roundRect(Color.parseColor("#F3F0FA"), dp(28))
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
        }

        val edit = EditText(this).apply {
            hint = "Ask Skyfall"
            setHintTextColor(Color.parseColor("#6A657C"))
            setTextColor(Color.parseColor("#1A1724"))
            textSize = 18f
            typeface = bodyFont
            isSingleLine = true
            isFocusable = true
            isFocusableInTouchMode = true
            imeOptions = EditorInfo.IME_ACTION_SEND
            setPadding(dp(4), 0, dp(8), 0)
            background = null
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            val imm = context.getSystemService(InputMethodManager::class.java)
            var attempts = 0
            val showKeyboard = object : Runnable {
                override fun run() {
                    if (!expanded || !isAttachedToWindow || !isFocused) return
                    // The shade can still own the input connection after focus moves.
                    if (hasWindowFocus() && imm.isActive(this@apply)) {
                        if (Build.VERSION.SDK_INT >= 30) {
                            windowInsetsController?.show(WindowInsets.Type.ime())
                        } else {
                            imm.showSoftInput(this@apply, InputMethodManager.SHOW_IMPLICIT)
                        }
                    } else if (++attempts < 12) {
                        postDelayed(this, 50)
                    }
                }
            }
            setOnTouchListener { v, event ->
                if (event.actionMasked == MotionEvent.ACTION_DOWN) {
                    setWindowFocusable(true)
                    v.requestFocus()
                    removeCallbacks(showKeyboard)
                    attempts = 0
                    post(showKeyboard)
                }
                false
            }
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE) {
                    submitInputText()
                    true
                } else {
                    false
                }
            }
        }

        val sendIcon = FaIconView(this, "arrow-up", Color.WHITE).apply {
            layoutParams = FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER)
        }
        val sendBtn = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            background = roundRect(Color.parseColor("#C9C0DE"), dp(99))
            scaleX = 0.92f
            scaleY = 0.92f
            setOnTouchListener { v, ev ->
                when (ev.action) {
                    MotionEvent.ACTION_DOWN -> v.animate().scaleX(0.86f).scaleY(0.86f).setDuration(80).start()
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        val target = if ((inputField?.text?.trim()?.isNotEmpty() == true)) 1f else 0.92f
                        v.animate().scaleX(target).scaleY(target).setDuration(140)
                            .setInterpolator(OvershootInterpolator(1.6f)).start()
                    }
                }
                false
            }
            setOnClickListener {
                sendIcon.animate().translationY(-dp(3).toFloat()).setDuration(80).withEndAction {
                    sendIcon.animate().translationY(0f).setDuration(130).setInterpolator(DecelerateInterpolator()).start()
                }.start()
                submitInputText()
            }
        }
        sendBtn.contentDescription = "Send"
        sendButton = sendBtn
        sendBtn.addView(sendIcon)

        edit.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                val hasText = !s.isNullOrBlank()
                updateComposer(VoiceModels.enabled(this@LunaOverlayService), hasText)
                sendBtn.animate()
                    .scaleX(if (hasText) 1f else 0.92f)
                    .scaleY(if (hasText) 1f else 0.92f)
                    .setDuration(150)
                    .setInterpolator(OvershootInterpolator(1.5f))
                    .start()
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        val micBtn = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            background = roundRect(Color.parseColor("#EDE7FD"), dp(99))
            contentDescription = "Speak"
            setOnClickListener {
                startVoiceInput()
            }
        }
        micBtn.addView(
            FaIconView(this, "mic", Color.parseColor("#5B34D6")).apply {
                layoutParams = FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER)
            },
        )
        micBtnView = micBtn

        inputRow.addView(edit)
        inputRow.addView(micBtn)
        inputRow.addView(sendBtn)
        sheet.addView(inputRow)

        sheetContainer = glowHost
        inputField = edit

        wrapper.addView(glowHost)
        rootView = wrapper

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            x = 0
            y = dp(16)
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        }
        params = lp
        windowManager.addView(wrapper, lp)
        refreshUi()
    }

    private fun showMessage(value: String?) {
        message?.text = value
        message?.visibility = if (value.isNullOrBlank()) View.GONE else View.VISIBLE
    }

    private fun readReply() {
        if (reading) {
            SpeechPlayer.stop()
            return
        }
        if (listeningVoice || !hasReply || !VoiceModels.enabled(this)) return
        val spoken = currentResult.replace("\\n", "\n")
            .replace(Regex("(?s)```.*?```"), " ")
            .replace(Regex("!?\\[([^]]+)]\\([^)]+\\)"), "$1")
            .replace(Regex("https?://\\S+"), "")
            .replace(Regex("""(?m)^[ \t]*(?:#+[ \t]+|>[ \t]*|(?:[-+*]|\d+[.)])[ \t]+)"""), "")
            .replace(Regex("[*_`~|]"), "")
            .replace(Regex("\\s*\\n+"), ". ").trim()
        if (!spoken.any { it in 'a'..'z' || it in 'A'..'Z' }) {
            showMessage("Listen supports English text.")
            return
        }
        showMessage(null)
        reading = true
        listenButton?.text = "Stop loading"
        SpeechPlayer.speak(this, spoken, { listenButton?.text = "Stop audio" }) { error ->
            reading = false
            listenButton?.text = "Listen"
            showMessage(error)
        }
    }

    private fun startVoiceInput() {
        if (listeningVoice || !VoiceModels.enabled(this)) return
        SpeechPlayer.stop()
        hideKeyboard()
        showMessage(null)
        listeningVoice = true
        val receiver = object : android.os.ResultReceiver(mainHandler) {
            override fun onReceiveResult(code: Int, data: android.os.Bundle?) {
                if (!isRunning || !listeningVoice) return
                listeningVoice = false
                setBoxExpanded(true)
                val transcript = data?.getString("text").orEmpty()
                if (transcript.isNotBlank()) {
                    inputField?.setText(listOf(inputField?.text.toString().trim(), transcript)
                        .filter { it.isNotBlank() }.joinToString(" "))
                    submitInputText()
                }
            }
        }
        try {
            rootView?.visibility = View.GONE
            startActivity(Intent(this, DictationActivity::class.java)
                .putExtra("receiver", receiver).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            listeningVoice = false
            setBoxExpanded(true)
            showMessage("Couldn’t open the microphone. Try opening Skyfall first.")
        }
    }

    private fun submitInputText() {
        val edit = inputField ?: return
        SpeechPlayer.stop()
        showMessage(null)
        val txt = edit.text.toString().trim()
        if (txt.isEmpty()) return
        edit.setText("")
        currentResult = ""
        hideKeyboard()
        // Let foreground navigation keys reach the app, not the card's Back handler.
        if (currentDisplayId <= 0) setWindowFocusable(false)
        val evType = if (isActiveTask) "steer" else "new_task"
        emitEvent(mapOf("type" to evType, "text" to txt))
    }

    private fun safeUpdateLayout() {
        if (cardHost != null) return
        val lp = params ?: return
        val rv = rootView ?: return
        // A cold tile launch can expand the card before its first traversal.
        if (!rv.isAttachedToWindow) {
            rv.post { if (rv.isAttachedToWindow) safeUpdateLayout() }
            return
        }
        windowManager.updateViewLayout(rv, lp)
    }

    private fun hideKeyboard() {
        try {
            val edit = inputField ?: return
            val token = edit.windowToken
            if (token != null) {
                val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                imm?.hideSoftInputFromWindow(token, 0)
            }
            edit.clearFocus()
        } catch (_: Throwable) {
        }
    }

    private fun setWindowFocusable(focusable: Boolean) {
        val lp = params ?: return
        val newFlags = if (focusable) {
            (lp.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()) or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
        } else {
            lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        }
        if (newFlags != lp.flags || (focusable && rootView?.hasWindowFocus() == false)) {
            lp.flags = newFlags
            safeUpdateLayout()
        }
    }

    private fun summonCard() {
        if (!unlocked) return
        ActivationChime.play(this)
        setBoxExpanded(true)
        mainHandler.removeCallbacks(checkCardFocus)
        if (rootView?.hasWindowFocus() == false) mainHandler.postDelayed(checkCardFocus, 650)
    }

    internal fun attachCard(host: TaskCardActivity): Boolean {
        val sheet = sheetContainer ?: return false
        val wrapper = rootView as? FrameLayout ?: return false
        if (!expanded || !unlocked || wrapper.hasWindowFocus() || cardHost != null) return false
        cardHost = host
        wrapper.visibility = View.GONE
        wrapper.removeView(sheet)
        val page = FrameLayout(host).apply {
            setBackgroundColor(Color.parseColor("#F3F0FA"))
            fitsSystemWindows = true
            addView(sheet, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
        }
        host.setContentView(page)
        return true
    }

    internal fun beforeForegroundCapture(capture: () -> Unit) {
        val host = cardHost ?: return capture()
        val decor = host.window.decorView
        if (!decor.isAttachedToWindow) return capture()
        // Unlike the overlay, the secure fallback is itself the foreground app.
        decor.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(view: View) = Unit
            override fun onViewDetachedFromWindow(view: View) {
                view.removeOnAttachStateChangeListener(this)
                mainHandler.post { capture() }
            }
        })
        host.finish()
    }

    internal fun detachCard(host: TaskCardActivity) {
        if (cardHost !== host) return
        cardHost = null
        val sheet = sheetContainer ?: return
        (sheet.parent as? FrameLayout)?.removeView(sheet)
        (rootView as? FrameLayout)?.addView(sheet, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL))
        if (!host.isChangingConfigurations) {
            expanded = false
            if (reading) SpeechPlayer.stop()
            refreshUi()
        }
    }

    private fun setBoxExpanded(expand: Boolean, passive: Boolean = false) {
        if (expand && !unlocked) return
        mainHandler.removeCallbacks(checkCardFocus)
        val lp = params ?: return
        val sheet = sheetContainer ?: return
        val wasVisible = rootView?.visibility == View.VISIBLE || cardHost != null
        val animate = unlocked && ValueAnimator.areAnimatorsEnabled()
        expanded = expand
        closing = false
        sheet.animate().cancel()
        if (expand) {
            if (cardHost == null) rootView?.visibility = View.VISIBLE
            lp.flags = lp.flags and WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE.inv()
            lp.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            lp.x = 0
            lp.y = dp(4)
            // Unsolicited replies must not take keyboard focus from another app.
            lp.flags = if (passive) {
                (lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE) and
                    WindowManager.LayoutParams.FLAG_DIM_BEHIND.inv()
            } else {
                (lp.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()) or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                    WindowManager.LayoutParams.FLAG_DIM_BEHIND
            }
            lp.dimAmount = if (passive) 0f else 0.22f
            safeUpdateLayout()
            refreshUi()
            if (!wasVisible) {
                sheet.alpha = 0f
                sheet.translationY = if (animate) dp(14).toFloat() else 0f
                sheet.scaleX = if (animate) 0.98f else 1f
                sheet.scaleY = sheet.scaleX
            }
            sheet.animate().alpha(1f).translationY(0f).scaleX(1f).scaleY(1f)
                .setDuration(200).setInterpolator(DecelerateInterpolator(1.6f)).start()
        } else {
            if (reading) SpeechPlayer.stop()
            listeningVoice = false
            hideKeyboard()
            lp.flags = (lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE) and
                WindowManager.LayoutParams.FLAG_DIM_BEHIND.inv()
            lp.dimAmount = 0f
            closing = wasVisible && animate
            safeUpdateLayout()
            if (!closing) {
                refreshUi()
                cardHost?.finish()
                return
            }
            sheet.animate().alpha(0f).translationY(dp(12).toFloat()).scaleX(0.99f).scaleY(0.99f)
                .setDuration(150).setInterpolator(DecelerateInterpolator(1.5f))
                .withEndAction {
                    closing = false
                    if (!expanded) {
                        refreshUi()
                        cardHost?.finish()
                    }
                }.start()
        }
    }

    private fun refreshUi() {
        if (listeningVoice || closing) return
        val cleanResult = currentResult.trim()
        val hasResult = cleanResult.isNotEmpty() && !isActiveTask
        val showPreview = hasPreviewFrame && currentDisplayId > 0 && isActiveTask && currentStatus != "clarify"
        val cleanStep = currentStep.trim()
        val showSubtitle = modelUsage.isNotBlank() ||
            (!(hasResult && currentStatus == "done") && cleanStep.isNotEmpty() && !cleanStep.equals("Ready", ignoreCase = true))

        if (expanded) {
            if (cardHost == null) rootView?.visibility = View.VISIBLE
            sheetContainer?.visibility = View.VISIBLE
        } else {
            sheetContainer?.visibility = View.GONE
            rootView?.visibility = View.GONE
        }

        previewWrapper?.visibility = if (showPreview) View.VISIBLE else View.GONE

        val showHeader = isActiveTask || showSubtitle || showPreview || hasResult
        headerTitle?.visibility = if (showHeader && currentTitle.isNotBlank() && currentTitle != "Zenith Skyfall") View.VISIBLE else View.GONE
        headerTitle?.text = currentTitle

        statusBadgeContainer?.visibility = if (showSubtitle) View.VISIBLE else View.GONE
        if (showSubtitle) {
            val formattedStep = when {
                currentStatus == "manual" -> "You control the screen"
                currentStatus == "paused" -> "Paused"
                currentStatus == "done" -> "Done"
                cleanStep.equals("stopped", ignoreCase = true) -> "Stopped"
                cleanStep.equals("done", ignoreCase = true) -> "Done"
                cleanStep.equals("paused", ignoreCase = true) -> "Paused"
                else -> cleanStep.replaceFirstChar { it.uppercase() }
            }
            val (bgHex, dotHex, textHex) = when {
                currentStatus == "error" -> Triple("#FEE2E2", "#DC2626", "#991B1B")
                currentStatus == "stopped" -> Triple("#F3F0FA", "#6A657C", "#3C3750")
                isPaused || needsResponse -> Triple("#FEF3C7", "#D97706", "#92400E")
                currentStatus == "done" -> Triple("#DCFCE7", "#15803D", "#14532D")
                else -> Triple("#EDE7FD", "#5B34D6", "#2E1687")
            }
            statusBadgeContainer?.background = roundRect(Color.parseColor(bgHex), dp(12))
            statusBadgeDot?.background = roundRect(Color.parseColor(dotHex), dp(99))
            statusSubtitle?.setTextColor(Color.parseColor(textHex))
            statusSubtitle?.text = if (modelUsage.isBlank()) formattedStep
                else if (currentStatus == "done") "Done · $modelUsage"
                else "$modelUsage\n$formattedStep"
        }

        resultTextView?.visibility = if (hasResult) View.VISIBLE else View.GONE
        replyActionsRow?.visibility = if (hasResult) View.VISIBLE else View.GONE
        val voiceEnabled = VoiceModels.enabled(this)
        if ((readAloud.visibility == View.VISIBLE) != voiceEnabled) {
            layoutVoiceHeader(voiceEnabled)
        }
        updateComposer(voiceEnabled, !inputField?.text.isNullOrBlank())
        listenButton?.visibility = if (voiceEnabled && hasReply) View.VISIBLE else View.GONE
        if (hasResult && rendered != cleanResult) {
            rendered = cleanResult
            resultTextView?.text = renderMarkdown(cleanResult)
            contentScroll?.scrollTo(0, 0)
        }

        activeActionsRow?.visibility = if (isActiveTask && !needsResponse) View.VISIBLE else View.GONE
        takeOverBtn?.visibility = if (showPreview && currentStatus == "running") View.VISIBLE else View.GONE
        pauseBtn?.text = if (isPaused) "Resume" else "Pause"

        if (needsResponse && currentConfirmPrompt.isNotBlank()) {
            confirmCard?.visibility = View.VISIBLE
            confirmText?.text = currentConfirmPrompt
            confirmAction?.visibility = if (currentStatus == "clarify") View.GONE else View.VISIBLE
            confirmAction?.text = if (currentStatus == "takeover") "I’m Done" else "Confirm"
        } else {
            confirmCard?.visibility = View.GONE
        }

        inputField?.hint = when {
            currentStatus == "clarify" -> "Your Answer"
            isActiveTask -> "Add Instructions"
            hasReply -> "Ask a Follow-Up"
            else -> "Ask Skyfall"
        }
    }

    private fun updateComposer(voiceEnabled: Boolean, hasText: Boolean) {
        val showMic = voiceEnabled && !hasText
        micBtnView?.visibility = if (showMic) View.VISIBLE else View.GONE
        sendButton.visibility = if (showMic) View.GONE else View.VISIBLE
        if (sendButton.isEnabled != hasText) {
            sendButton.isEnabled = hasText
            sendButton.background = roundRect(Color.parseColor(if (hasText) "#5B34D6" else "#A99BE0"), dp(99))
        }
    }

    // Large fills most of the screen height; small leaves the app behind the card visible.
    private fun sizePreview() {
        val frame = previewFrame ?: return
        val metrics = resources.displayMetrics
        val width = minOf(metrics.widthPixels, dp(520)) - dp(48)
        val wanted = if (previewLarge) metrics.heightPixels * 58 / 100 else metrics.heightPixels * 26 / 100
        // Never narrower than the two 48dp corner buttons side by side.
        val h = maxOf(minOf(wanted, width * lastSourceH / lastSourceW), dp(100) * lastSourceH / lastSourceW)
        val w = h * lastSourceW / lastSourceH
        val params = frame.layoutParams
        if (params.width != w || params.height != h) {
            params.width = w
            params.height = h
            frame.layoutParams = params
        }
        previewShrink?.visibility = if (previewLarge) View.VISIBLE else View.GONE
        previewGrow?.visibility = if (previewLarge) View.GONE else View.VISIBLE
    }

    private fun fetchPreviewFrame(displayId: Int) {
        val generation = previewGeneration
        fetchingFrame = true
        bgExecutor.execute {
            try {
                loadFrame(displayId, generation)
            } finally {
                mainHandler.post { fetchingFrame = false }
            }
        }
    }

    private fun loadFrame(displayId: Int, generation: Int) {
        val res = LunaDaemonManager.call(
            "capture_frame",
            JSONObject()
                .put("displayId", displayId)
                .put("quality", 66)
                .put("maxWidth", 720),
        )
        if (!res.optBoolean("ok", false)) return
        val b64 = res.optString("jpegBase64", "").ifEmpty { res.optString("base64", "") }
        if (b64.isEmpty()) return
        val bytes = Base64.decode(b64, Base64.DEFAULT)
        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return
        mainHandler.post {
            if (generation != previewGeneration || displayId != currentDisplayId || !isRunning) return@post
            lastSourceW = res.optInt("sourceWidth", 720)
            lastSourceH = res.optInt("sourceHeight", 1280)
            val firstFrame = !hasPreviewFrame
            hasPreviewFrame = true
            previewImage?.setImageBitmap(bmp)
            sizePreview()
            if (firstFrame) refreshUi()
        }
    }

    private fun mapPreviewPoint(view: View, touchX: Float, touchY: Float): Pair<Double, Double> {
        val vw = view.width.toDouble().coerceAtLeast(1.0)
        val vh = view.height.toDouble().coerceAtLeast(1.0)
        val aspectSrc = lastSourceW.toDouble() / lastSourceH.toDouble()
        val aspectView = vw / vh
        val drawW: Double
        val drawH: Double
        val offsetX: Double
        val offsetY: Double
        if (aspectView > aspectSrc) {
            drawH = vh
            drawW = vh * aspectSrc
            offsetX = (vw - drawW) / 2.0
            offsetY = 0.0
        } else {
            drawW = vw
            drawH = vw / aspectSrc
            offsetX = 0.0
            offsetY = (vh - drawH) / 2.0
        }
        val normX = ((touchX - offsetX) / drawW).coerceIn(0.0, 1.0)
        val normY = ((touchY - offsetY) / drawH).coerceIn(0.0, 1.0)
        return Pair(normX * lastSourceW, normY * lastSourceH)
    }

    private fun emitEvent(event: Map<String, Any?>) {
        mainHandler.post {
            val listener = eventListener
            if (listener != null) {
                listener.invoke(event)
            } else {
                synchronized(pendingEvents) {
                    pendingEvents.add(event)
                }
                MainActivity.ensureEngine(this)
            }
        }
    }

    private fun renderMarkdown(md: String): CharSequence {
        val sb = android.text.SpannableStringBuilder()
        val lines = md.replace("\r\n", "\n").replace("\\n", "\n").split("\n")
        var inCodeBlock = false
        for (idx in lines.indices) {
            val raw = lines[idx]
            val trimmed = raw.trim()
            if (trimmed.startsWith("```")) {
                inCodeBlock = !inCodeBlock
                continue
            }
            if (sb.isNotEmpty()) sb.append("\n")
            val lineStart = sb.length
            if (inCodeBlock) {
                sb.append(raw)
                sb.setSpan(
                    android.text.style.TypefaceSpan("monospace"),
                    lineStart,
                    sb.length,
                    android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                sb.setSpan(
                    android.text.style.BackgroundColorSpan(Color.parseColor("#E3DDF0")),
                    lineStart,
                    sb.length,
                    android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                sb.setSpan(
                    android.text.style.RelativeSizeSpan(0.92f),
                    lineStart,
                    sb.length,
                    android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                continue
            }
            var content = raw
            var headingScale = 1.0f
            var isHeading = false
            when {
                trimmed.startsWith("### ") -> {
                    content = trimmed.removePrefix("### ")
                    headingScale = 1.06f
                    isHeading = true
                }
                trimmed.startsWith("## ") -> {
                    content = trimmed.removePrefix("## ")
                    headingScale = 1.14f
                    isHeading = true
                }
                trimmed.startsWith("# ") -> {
                    content = trimmed.removePrefix("# ")
                    headingScale = 1.24f
                    isHeading = true
                }
                trimmed.startsWith("- ") || trimmed.startsWith("* ") -> {
                    content = "• " + trimmed.substring(2)
                }
            }
            appendInlineMarkdown(sb, content)
            if (isHeading && sb.length > lineStart) {
                sb.setSpan(
                    android.text.style.StyleSpan(Typeface.BOLD),
                    lineStart,
                    sb.length,
                    android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                sb.setSpan(
                    android.text.style.RelativeSizeSpan(headingScale),
                    lineStart,
                    sb.length,
                    android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
            }
        }
        return sb
    }

    private fun appendInlineMarkdown(sb: android.text.SpannableStringBuilder, line: String) {
        val tokenRegex = Regex("""(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\[[^\]]+\]\([^)]+\)|\*[^*\s][^*]*\*)""")
        var cursor = 0
        for (m in tokenRegex.findAll(line)) {
            if (m.range.first > cursor) {
                sb.append(line.substring(cursor, m.range.first))
            }
            val tok = m.value
            val start = sb.length
            when {
                (tok.startsWith("**") && tok.endsWith("**")) || (tok.startsWith("__") && tok.endsWith("__")) -> {
                    sb.append(tok.substring(2, tok.length - 2))
                    sb.setSpan(
                        android.text.style.StyleSpan(Typeface.BOLD),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
                tok.startsWith("`") && tok.endsWith("`") -> {
                    sb.append(tok.substring(1, tok.length - 1))
                    sb.setSpan(
                        android.text.style.TypefaceSpan("monospace"),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                    sb.setSpan(
                        android.text.style.BackgroundColorSpan(Color.parseColor("#E3DDF0")),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
                tok.startsWith("[") && tok.contains("](") -> {
                    val split = tok.indexOf("](")
                    val label = tok.substring(1, split)
                    sb.append(label)
                    sb.setSpan(
                        android.text.style.ForegroundColorSpan(Color.parseColor("#5B34D6")),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                    sb.setSpan(
                        android.text.style.UnderlineSpan(),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
                tok.startsWith("*") && tok.endsWith("*") -> {
                    sb.append(tok.substring(1, tok.length - 1))
                    sb.setSpan(
                        android.text.style.StyleSpan(Typeface.ITALIC),
                        start,
                        sb.length,
                        android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
                else -> sb.append(tok)
            }
            cursor = m.range.last + 1
        }
        if (cursor < line.length) {
            sb.append(line.substring(cursor))
        }
    }

    private fun makeControlButton(label: String, bgHex: String, fgHex: String, borderHex: String): TextView {
        return TextView(this).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor(fgHex))
            textSize = 16f
            typeface = labelFont
            minHeight = dp(48)
            background = roundRect(Color.parseColor(bgHex), dp(10), Color.parseColor(borderHex), dp(1))
        }
    }

    private fun roundRect(
        fillColor: Int,
        radiusPx: Int,
        strokeColor: Int? = null,
        strokePx: Int = 0,
    ): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusPx.toFloat()
            setColor(fillColor)
            if (strokeColor != null && strokePx > 0) {
                setStroke(strokePx, strokeColor)
            }
        }
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        v.toFloat(),
        resources.displayMetrics,
    ).toInt()
}
