package com.luna.luna.overlay

import android.Manifest
import android.animation.ValueAnimator
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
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
import android.util.Base64
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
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
        private const val NOTIF_ID = 1091

        const val ACTION_START = "com.luna.luna.overlay.START"
        const val ACTION_STOP = "com.luna.luna.overlay.STOP"
        const val ACTION_UPDATE = "com.luna.luna.overlay.UPDATE"
        const val ACTION_SET_EXPANDED = "com.luna.luna.overlay.SET_EXPANDED"
        const val ACTION_SET_ISLAND_POS = "com.luna.luna.overlay.SET_ISLAND_POS"

        @Volatile
        var isRunning: Boolean = false

        @Volatile
        var islandBehindCamera: Boolean = false

        fun setIslandBehindCamera(context: Context, behind: Boolean) {
            islandBehindCamera = behind
            if (!isRunning) return
            val intent = Intent(context, LunaOverlayService::class.java).apply {
                action = ACTION_SET_ISLAND_POS
                putExtra("behindCamera", behind)
            }
            try {
                context.startService(intent)
            } catch (_: Throwable) {
            }
        }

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
                putExtra("status", state["status"] as? String ?: "idle")
                putExtra("title", state["title"] as? String ?: "Luna")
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

    // Crisp Lucide 24x24 vector icon renderer (zero emojis or Unicode glyphs)
    private class LucideIconView(
        context: Context,
        private val icon: String,
        color: Int,
        private val strokeDp: Float = 1.9f,
    ) : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            val pad = w * 0.16f
            val scale = (minOf(w, h) - pad * 2f) / 24f
            paint.strokeWidth = TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP,
                strokeDp,
                resources.displayMetrics,
            )
            canvas.save()
            canvas.translate(pad, pad)
            val p = Path()
            when (icon) {
                "x" -> {
                    p.moveTo(18f * scale, 6f * scale)
                    p.lineTo(6f * scale, 18f * scale)
                    p.moveTo(6f * scale, 6f * scale)
                    p.lineTo(18f * scale, 18f * scale)
                }
                "arrow-up" -> {
                    p.moveTo(12f * scale, 19f * scale)
                    p.lineTo(12f * scale, 5f * scale)
                    p.moveTo(5f * scale, 12f * scale)
                    p.lineTo(12f * scale, 5f * scale)
                    p.lineTo(19f * scale, 12f * scale)
                }
                "arrow-up-right" -> {
                    p.moveTo(7f * scale, 17f * scale)
                    p.lineTo(17f * scale, 7f * scale)
                    p.moveTo(7f * scale, 7f * scale)
                    p.lineTo(17f * scale, 7f * scale)
                    p.lineTo(17f * scale, 17f * scale)
                }
                "mic" -> {
                    // Lucide mic: capsule + U-arc + stem
                    val capRect = RectF(9f * scale, 2f * scale, 15f * scale, 13f * scale)
                    p.addRoundRect(capRect, 3f * scale, 3f * scale, Path.Direction.CW)
                    val arcRect = RectF(5f * scale, 6f * scale, 19f * scale, 19f * scale)
                    p.addArc(arcRect, 0f, 180f)
                    p.moveTo(12f * scale, 19f * scale)
                    p.lineTo(12f * scale, 22f * scale)
                }
            }
            canvas.drawPath(p, paint)
            canvas.restore()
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
            Color.parseColor("#64748B"),
            Color.parseColor("#E2E8F0"),
            Color.parseColor("#F8FAFC"),
            Color.parseColor("#94A3B8"),
            Color.parseColor("#CBD5E1"),
            Color.parseColor("#64748B"),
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
    private var takeOverEnabled = false
    private var hasPreviewFrame = false

    // Current task state
    private var currentStatus = "idle" // idle | running | paused | confirm
    private var currentTitle = "Luna"
    private var currentStep = ""
    private var currentApp = ""
    private var currentDisplayId = -1
    private var currentConfirmPrompt = ""
    private var currentResult = ""
    private var lastSourceW = 720
    private var lastSourceH = 1280

    // Views
    private var capsuleContainer: LinearLayout? = null
    private var capsuleLabel: TextView? = null

    private var sheetContainer: View? = null
    private var headerRow: LinearLayout? = null
    private var headerTitle: TextView? = null
    private var statusBadgeContainer: LinearLayout? = null
    private var statusBadgeDot: View? = null
    private var statusSubtitle: TextView? = null
    private var resultCardContainer: FrameLayout? = null
    private var resultTextView: TextView? = null
    private var resultCopyBtn: TextView? = null
    private var inlineCloseBtn: View? = null

    private var previewWrapper: FrameLayout? = null
    private var previewImage: ImageView? = null
    private var takeOverBadge: TextView? = null

    private var activeActionsRow: LinearLayout? = null
    private var takeOverBtn: TextView? = null
    private var pauseBtn: TextView? = null
    private var stopBtn: TextView? = null

    private var confirmCard: LinearLayout? = null
    private var confirmText: TextView? = null

    private var inputField: EditText? = null
    private var micBtnView: FrameLayout? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var listeningVoice = false
    private var micPulseAnimator: ValueAnimator? = null

    // Top Doubao-style Dynamic Island live background screen window
    private var islandRoot: FrameLayout? = null
    private var islandParams: WindowManager.LayoutParams? = null
    private var islandCompactView: LinearLayout? = null
    private var islandExpandedView: FrameLayout? = null
    private var islandThumbImage: ImageView? = null
    private var islandStatusText: TextView? = null
    private var islandScreenImage: ImageView? = null
    private var islandExpanded = false

    private val previewPoller = object : Runnable {
        override fun run() {
            if (!isRunning) return
            val isActiveTask = currentStatus == "running" || currentStatus == "paused" || currentStatus == "confirm"
            if (currentDisplayId > 0) {
                fetchPreviewFrame(currentDisplayId)
                mainHandler.postDelayed(this, if (islandExpanded) 280 else 450)
            } else if (expanded || isActiveTask) {
                bgExecutor.execute {
                    val vd = LunaDaemonManager.getStatus().optInt("virtualDisplayId", -1)
                    if (vd > 0) {
                        currentDisplayId = vd
                        mainHandler.post { refreshUi() }
                        fetchPreviewFrame(vd)
                    }
                }
                mainHandler.postDelayed(this, 700)
            } else {
                mainHandler.postDelayed(this, 900)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        startForegroundWithNotif()
        buildAndAttachOverlay()
        buildAndAttachDynamicIsland()
        isRunning = true
        mainHandler.post(previewPoller)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                if (intent.getBooleanExtra("expand", false)) {
                    setBoxExpanded(true)
                }
            }
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                currentStatus = intent.getStringExtra("status") ?: currentStatus
                currentTitle = intent.getStringExtra("title") ?: currentTitle
                currentStep = intent.getStringExtra("step") ?: currentStep
                currentApp = intent.getStringExtra("app") ?: currentApp
                val incomingVd = intent.getIntExtra("displayId", currentDisplayId)
                if (incomingVd > 0) currentDisplayId = incomingVd
                currentConfirmPrompt = intent.getStringExtra("confirmPrompt") ?: ""
                currentResult = intent.getStringExtra("result") ?: ""
                if (currentStatus == "confirm" && !expanded) {
                    setBoxExpanded(true)
                }
                refreshUi()
            }
            ACTION_SET_EXPANDED -> {
                setBoxExpanded(intent.getBooleanExtra("expanded", false))
            }
            ACTION_SET_ISLAND_POS -> {
                islandBehindCamera = intent.getBooleanExtra("behindCamera", false)
                applyIslandPosition()
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        stopVoiceInput()
        mainHandler.removeCallbacks(previewPoller)
        try {
            rootView?.let { windowManager.removeView(it) }
        } catch (_: Exception) {
        }
        try {
            islandRoot?.let { windowManager.removeView(it) }
        } catch (_: Exception) {
        }
        bgExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun startForegroundWithNotif() {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Luna Assistant",
                NotificationManager.IMPORTANCE_LOW,
            )
            ch.setShowBadge(false)
            nm.createNotificationChannel(ch)
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setContentTitle("Luna")
            .setContentText("Ready")
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setOngoing(true)
            .build()
        startForeground(NOTIF_ID, notif)
    }

    private fun buildAndAttachOverlay() {
        val wrapper = object : FrameLayout(this) {
            override fun dispatchKeyEvent(event: KeyEvent?): Boolean {
                if (event?.keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP && expanded) {
                    setBoxExpanded(false)
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }

        // 1. Minimal dark top pill ONLY when minimized during an active task
        val capsule = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = roundRect(Color.parseColor("#111113"), dp(99))
            elevation = dp(8).toFloat()
            visibility = View.GONE
        }

        val cLabel = TextView(this).apply {
            text = "Luna"
            setTextColor(Color.WHITE)
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        capsule.addView(cLabel)
        capsule.setOnClickListener { setBoxExpanded(true) }

        capsuleContainer = capsule
        capsuleLabel = cLabel

        // 2. Ultra-clean monochrome bottom sheet (strictly centered inside screen width)
        val dm = resources.displayMetrics
        val glowPad = dp(18)
        val sheetWidth = minOf(dm.widthPixels - glowPad * 2 - dp(16), dp(376))

        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = FrameLayout.LayoutParams(sheetWidth, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER)
            setPadding(dp(16), dp(14), dp(16), dp(14))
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

        // Header row (shown only when active or displaying a message/preview)
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
            visibility = View.GONE
        }

        val hTitle = TextView(this).apply {
            text = "Luna"
            setTextColor(Color.parseColor("#111113"))
            textSize = 14f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }

        val headerClose = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(28), dp(28))
            setOnClickListener { setBoxExpanded(false) }
        }
        headerClose.addView(
            LucideIconView(this, "x", Color.parseColor("#6E6E73"), 1.8f).apply {
                layoutParams = FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER)
            },
        )

        header.addView(hTitle)
        header.addView(headerClose)
        sheet.addView(header)

        headerRow = header
        headerTitle = hTitle

        // Visible Material 3 tonal status badge element (never tiny loose text)
        val statusBadge = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(9), dp(14), dp(9))
            background = roundRect(Color.parseColor("#E6F4F1"), dp(12))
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
            background = roundRect(Color.parseColor("#0F766E"), dp(99))
        }
        val subtitle = TextView(this).apply {
            setTextColor(Color.parseColor("#0B3D38"))
            textSize = 14f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 4
            ellipsize = TextUtils.TruncateAt.END
            setLineSpacing(dp(2).toFloat(), 1f)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        statusBadge.addView(statusDot)
        statusBadge.addView(subtitle)
        sheet.addView(statusBadge)
        statusBadgeContainer = statusBadge
        statusBadgeDot = statusDot
        statusSubtitle = subtitle

        // Dedicated scrollable Markdown response card (never cramped inside the status badge)
        val resCard = FrameLayout(this).apply {
            background = roundRect(Color.parseColor("#F8FAF9"), dp(14), Color.parseColor("#DDE5E2"), dp(1))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            visibility = View.GONE
        }
        val resScroll = object : android.widget.ScrollView(this) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val maxH = dp(260)
                val constrained = View.MeasureSpec.makeMeasureSpec(maxH, View.MeasureSpec.AT_MOST)
                super.onMeasure(widthMeasureSpec, constrained)
            }
        }.apply {
            isVerticalScrollBarEnabled = true
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
            )
            setPadding(dp(14), dp(12), dp(14), dp(12))
        }
        val resTv = TextView(this).apply {
            setTextColor(Color.parseColor("#111817"))
            textSize = 14f
            setLineSpacing(dp(4).toFloat(), 1f)
            setTextIsSelectable(true)
            setPadding(0, 0, dp(44), 0)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
            )
        }
        resScroll.addView(resTv)
        val copyBtn = TextView(this).apply {
            text = "Copy"
            setTextColor(Color.parseColor("#0F766E"))
            textSize = 11.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            setPadding(dp(9), dp(4), dp(9), dp(4))
            background = roundRect(Color.parseColor("#E6F4F1"), dp(8))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP or Gravity.END,
            ).apply {
                topMargin = dp(8)
                marginEnd = dp(8)
            }
            setOnClickListener {
                try {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? android.content.ClipboardManager
                    cm?.setPrimaryClip(android.content.ClipData.newPlainText("Luna", currentResult))
                    text = "Copied"
                    postDelayed({ text = "Copy" }, 1400)
                } catch (_: Throwable) {
                }
            }
        }
        resCard.addView(resScroll)
        resCard.addView(copyBtn)
        sheet.addView(resCard)
        resultCardContainer = resCard
        resultTextView = resTv
        resultCopyBtn = copyBtn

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
            layoutParams = FrameLayout.LayoutParams(dp(186), dp(330), Gravity.CENTER_HORIZONTAL)
            background = roundRect(Color.parseColor("#0B0F0E"), dp(18), Color.parseColor("#DCE4E1"), dp(1))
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
            setBackgroundColor(Color.parseColor("#0B0F0E"))
            var touchDownX = 0f
            var touchDownY = 0f
            var touchDownTime = 0L
            setOnTouchListener { v, event ->
                val targetId = currentDisplayId
                if (targetId <= 0) return@setOnTouchListener false
                when (event.action) {
                    MotionEvent.ACTION_DOWN -> {
                        touchDownX = event.x
                        touchDownY = event.y
                        touchDownTime = System.currentTimeMillis()
                        true
                    }
                    MotionEvent.ACTION_UP -> {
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
                LucideIconView(this@LunaOverlayService, "arrow-up-right", Color.WHITE, 2.0f).apply {
                    layoutParams = FrameLayout.LayoutParams(dp(15), dp(15), Gravity.CENTER)
                },
            )
            setOnClickListener {
                emitEvent(mapOf("type" to "open_app"))
            }
        }

        pvFrame.addView(pvImg)
        pvFrame.addView(openMainBtn)
        pvHolder.addView(pvFrame)
        sheet.addView(pvHolder)
        previewWrapper = pvHolder
        previewImage = pvImg
        takeOverBadge = null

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

        val toBtn = makeControlButton("Take Over", "#FFFFFF", "#111113", "#E5E5EA").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f)
            setOnClickListener {
                takeOverEnabled = !takeOverEnabled
                emitEvent(mapOf("type" to "takeover_toggle", "enabled" to takeOverEnabled))
                refreshUi()
            }
        }
        val pBtn = makeControlButton("Pause", "#FFFFFF", "#111113", "#E5E5EA").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f).apply {
                marginStart = dp(8)
            }
            setOnClickListener {
                val action = if (currentStatus == "paused") "resume" else "pause"
                emitEvent(mapOf("type" to action))
            }
        }
        val stBtn = makeControlButton("Stop", "#FFFFFF", "#DC2626", "#FECACA").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f).apply {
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
        stopBtn = stBtn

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
            background = roundRect(Color.parseColor("#F5F5F7"), dp(12), Color.parseColor("#E5E5EA"), dp(1))
            visibility = View.GONE
        }
        val cTxt = TextView(this).apply {
            setTextColor(Color.parseColor("#111113"))
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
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
        val cYes = makeControlButton("Continue", "#111113", "#FFFFFF", "#111113").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f)
            setOnClickListener { emitEvent(mapOf("type" to "confirm_continue")) }
        }
        val cNo = makeControlButton("Cancel", "#FFFFFF", "#111113", "#E5E5EA").apply {
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f).apply {
                marginStart = dp(8)
            }
            setOnClickListener { emitEvent(mapOf("type" to "stop")) }
        }
        cBtns.addView(cYes)
        cBtns.addView(cNo)
        cCard.addView(cTxt)
        cCard.addView(cBtns)
        sheet.addView(cCard)

        confirmCard = cCard
        confirmText = cTxt

        // Single clean input row with Lucide arrow-up send button + Lucide x dismiss
        val inputRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(42),
            )
        }

        val edit = EditText(this).apply {
            hint = "Ask Luna..."
            setHintTextColor(Color.parseColor("#8E8E93"))
            setTextColor(Color.parseColor("#111113"))
            textSize = 15f
            isSingleLine = true
            isFocusable = true
            isFocusableInTouchMode = true
            imeOptions = EditorInfo.IME_ACTION_SEND
            setPadding(dp(4), 0, dp(8), 0)
            background = null
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            setOnTouchListener { v, event ->
                if (event.action == MotionEvent.ACTION_UP) {
                    setWindowFocusable(true)
                    v.requestFocus()
                    mainHandler.post {
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                        imm.showSoftInput(v, InputMethodManager.SHOW_IMPLICIT)
                    }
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

        val sendIcon = LucideIconView(this, "arrow-up", Color.WHITE, 2.0f).apply {
            layoutParams = FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER)
        }
        val sendBtn = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36))
            background = roundRect(Color.parseColor("#CBD9D5"), dp(99))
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
        sendBtn.addView(sendIcon)

        edit.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                val hasText = !s.isNullOrBlank()
                sendBtn.background = roundRect(
                    Color.parseColor(if (hasText) "#0F766E" else "#CBD9D5"),
                    dp(99),
                )
                sendBtn.animate()
                    .scaleX(if (hasText) 1f else 0.92f)
                    .scaleY(if (hasText) 1f else 0.92f)
                    .setDuration(150)
                    .setInterpolator(OvershootInterpolator(1.5f))
                    .start()
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        val closeInlineBtn = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34)).apply {
                marginStart = dp(6)
            }
            setOnClickListener { setBoxExpanded(false) }
        }
        closeInlineBtn.addView(
            LucideIconView(this, "x", Color.parseColor("#6E6E73"), 1.8f).apply {
                layoutParams = FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER)
            },
        )

        val micBtn = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36)).apply {
                marginEnd = dp(6)
            }
            background = roundRect(Color.parseColor("#EDF4F2"), dp(99))
            setOnClickListener {
                if (listeningVoice) stopVoiceInput() else startVoiceInput()
            }
        }
        micBtn.addView(
            LucideIconView(this, "mic", Color.parseColor("#0F766E"), 1.9f).apply {
                layoutParams = FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER)
            },
        )
        micBtnView = micBtn

        inputRow.addView(edit)
        inputRow.addView(micBtn)
        inputRow.addView(sendBtn)
        inputRow.addView(closeInlineBtn)
        sheet.addView(inputRow)

        sheetContainer = glowHost
        inputField = edit
        inlineCloseBtn = closeInlineBtn

        wrapper.addView(capsule)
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

    private fun createRealSpeechRecognizer(): SpeechRecognizer? {
        // Never bind to Luna's own stub LunaRecognitionService — pick a real system RecognitionService first
        try {
            val queryIntent = Intent(android.speech.RecognitionService.SERVICE_INTERFACE)
            val services = packageManager.queryIntentServices(queryIntent, 0)
                .filter { it.serviceInfo.packageName != packageName }
            val preferred = listOf(
                "com.google.android.tts",
                "com.google.android.as",
                "com.google.android.googlequicksearchbox",
            )
            val chosen = preferred.firstNotNullOfOrNull { p ->
                services.firstOrNull { it.serviceInfo.packageName == p }
            } ?: services.firstOrNull()
            if (chosen != null) {
                val cn = android.content.ComponentName(
                    chosen.serviceInfo.packageName,
                    chosen.serviceInfo.name,
                )
                return SpeechRecognizer.createSpeechRecognizer(this, cn)
            }
        } catch (_: Throwable) {
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                if (SpeechRecognizer.isOnDeviceRecognitionAvailable(this)) {
                    return SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
                }
            } catch (_: Throwable) {
            }
        }

        val defaultRecog = try {
            android.provider.Settings.Secure.getString(contentResolver, "voice_recognition_service").orEmpty()
        } catch (_: Throwable) {
            ""
        }
        if (!defaultRecog.contains(packageName) && SpeechRecognizer.isRecognitionAvailable(this)) {
            return SpeechRecognizer.createSpeechRecognizer(this)
        }
        return null
    }

    private fun startVoiceInput() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED
        ) {
            currentStep = "Allow Microphone permission in Luna setup"
            refreshUi()
            return
        }
        stopVoiceInput()
        val sr = try {
            createRealSpeechRecognizer()
        } catch (_: Throwable) {
            null
        }
        if (sr == null) {
            currentStep = "No speech engine found — install Speech Recognition & Synthesis (Google)"
            refreshUi()
            return
        }
        try {
            speechRecognizer = sr
            listeningVoice = true
            var lastPartial = ""
            inputField?.hint = "Listening..."
            micBtnView?.background = roundRect(Color.parseColor("#0F766E"), dp(99))
            micPulseAnimator = ValueAnimator.ofFloat(1f, 1.12f, 1f).apply {
                duration = 900L
                repeatCount = ValueAnimator.INFINITE
                addUpdateListener {
                    val s = it.animatedValue as Float
                    micBtnView?.scaleX = s
                    micBtnView?.scaleY = s
                }
                start()
            }
            sr.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: android.os.Bundle?) {
                    inputField?.hint = "Speak now..."
                }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {
                    val norm = ((rmsdB + 2f) / 12f).coerceIn(0f, 1f)
                    val s = 1f + norm * 0.16f
                    micBtnView?.scaleX = s
                    micBtnView?.scaleY = s
                }
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    inputField?.hint = "Processing..."
                }
                override fun onError(error: Int) {
                    val fallback = lastPartial.trim()
                    stopVoiceInput()
                    if (fallback.isNotEmpty()) {
                        inputField?.setText(fallback)
                        submitInputText()
                        return
                    }
                    val msg = when (error) {
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Allow Microphone permission"
                        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Didn't catch that"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Voice network error"
                        SpeechRecognizer.ERROR_AUDIO -> "Microphone busy or unavailable"
                        else -> "Voice input error ($error)"
                    }
                    currentStep = msg
                    refreshUi()
                }
                override fun onResults(results: android.os.Bundle?) {
                    val spoken = results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull()
                        ?.trim()
                        .orEmpty()
                        .ifEmpty { lastPartial.trim() }
                    stopVoiceInput()
                    if (spoken.isNotEmpty()) {
                        inputField?.setText(spoken)
                        submitInputText()
                    }
                }
                override fun onPartialResults(partialResults: android.os.Bundle?) {
                    val partial = partialResults
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull()
                        ?.trim()
                        .orEmpty()
                    if (partial.isNotEmpty()) {
                        lastPartial = partial
                        inputField?.setText(partial)
                        inputField?.setSelection(partial.length)
                    }
                }
                override fun onEvent(eventType: Int, params: android.os.Bundle?) {}
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            sr.startListening(intent)
        } catch (t: Throwable) {
            stopVoiceInput()
            currentStep = "Voice input failed: ${t.message ?: t.javaClass.simpleName}"
            refreshUi()
        }
    }

    private fun stopVoiceInput() {
        listeningVoice = false
        try {
            micPulseAnimator?.cancel()
            micPulseAnimator = null
            micBtnView?.scaleX = 1f
            micBtnView?.scaleY = 1f
            micBtnView?.background = roundRect(Color.parseColor("#EDF4F2"), dp(99))
            speechRecognizer?.stopListening()
            speechRecognizer?.destroy()
        } catch (_: Throwable) {
        }
        speechRecognizer = null
        val isActiveTask = currentStatus == "running" || currentStatus == "paused" || currentStatus == "confirm"
        inputField?.hint = if (isActiveTask) "Steer Luna..." else "Ask Luna..."
    }

    private fun submitInputText() {
        val edit = inputField ?: return
        val txt = edit.text.toString().trim()
        if (txt.isEmpty()) return
        edit.setText("")
        currentResult = ""
        hideKeyboard()
        setWindowFocusable(false)
        val evType = if (currentStatus == "idle" || currentStatus == "done" || currentStatus == "stopped" || currentStatus == "error") "new_task" else "steer"
        emitEvent(mapOf("type" to evType, "text" to txt))
    }

    private fun safeUpdateLayout() {
        val lp = params ?: return
        val rv = rootView ?: return
        if (!rv.isAttachedToWindow) return
        try {
            windowManager.updateViewLayout(rv, lp)
        } catch (_: Throwable) {
        }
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
        if (newFlags != lp.flags) {
            lp.flags = newFlags
            safeUpdateLayout()
        }
    }

    private fun setBoxExpanded(expand: Boolean) {
        expanded = expand
        val lp = params ?: return
        if (expand) {
            rootView?.visibility = View.VISIBLE
            lp.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            lp.x = 0
            lp.y = dp(4)
            // Make window focusable immediately on open so 1 tap on "Ask Luna..." opens keyboard
            lp.flags = (lp.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()) or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_DIM_BEHIND
            lp.dimAmount = 0.22f
            safeUpdateLayout()
            refreshUi()
            sheetContainer?.let { sc ->
                sc.animate().cancel()
                sc.alpha = 0f
                sc.translationY = dp(18).toFloat()
                sc.scaleX = 0.96f
                sc.scaleY = 0.96f
                sc.animate()
                    .alpha(1f)
                    .translationY(0f)
                    .scaleX(1f)
                    .scaleY(1f)
                    .setDuration(220)
                    .setInterpolator(DecelerateInterpolator(2.2f))
                    .start()
            }
        } else {
            stopVoiceInput()
            hideKeyboard()
            lp.flags = (lp.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE) and
                WindowManager.LayoutParams.FLAG_DIM_BEHIND.inv()
            lp.dimAmount = 0f
            lp.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            lp.x = 0
            lp.y = dp(44)
            refreshUi()
            val isActiveTask = currentStatus == "running" || currentStatus == "paused" || currentStatus == "confirm"
            if (!isActiveTask) {
                rootView?.visibility = View.GONE
            }
            safeUpdateLayout()
        }
    }

    private fun buildAndAttachDynamicIsland() {
        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        // Read real front camera DisplayCutout bounds (API 30+) so the OLED black pill wraps the lens
        var cutoutTopY = dp(6)
        var cutoutCenterOffsetX = 0
        var cutoutWidthPx = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val metrics = windowManager.currentWindowMetrics
                val cutout = metrics.windowInsets.displayCutout
                val topRect = cutout?.boundingRectTop
                if (topRect != null && !topRect.isEmpty) {
                    cutoutTopY = (topRect.top - dp(2)).coerceAtLeast(dp(4))
                    val screenCenterX = metrics.bounds.width() / 2
                    cutoutCenterOffsetX = topRect.centerX() - screenCenterX
                    cutoutWidthPx = topRect.width().coerceIn(dp(22), dp(64))
                }
            } catch (_: Throwable) {
            }
        }

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            x = cutoutCenterOffsetX
            y = cutoutTopY
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        islandParams = lp

        val container = FrameLayout(this).apply {
            visibility = View.GONE
            clipChildren = false
            clipToPadding = false
            // Extra transparent hit-slop below the pill so taps never get swallowed by the status bar
            setPadding(dp(8), 0, dp(8), dp(10))
        }

        // Compact Dynamic Island pill: slim ~28dp height wrapping the camera punch-hole
        val compact = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(3), dp(9), dp(3))
            background = roundRect(
                Color.BLACK,
                dp(99),
                Color.parseColor("#1E2423"),
                dp(1),
            )
            elevation = dp(8).toFloat()
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, (view.height / 2f).coerceAtLeast(1f))
                }
            }
            var downX = 0f
            var downY = 0f
            setOnTouchListener { v, ev ->
                when (ev.action) {
                    MotionEvent.ACTION_DOWN -> {
                        downX = ev.rawX
                        downY = ev.rawY
                        v.animate().scaleX(0.94f).scaleY(0.94f).setDuration(80).start()
                        true
                    }
                    MotionEvent.ACTION_UP -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(150)
                            .setInterpolator(OvershootInterpolator(1.3f)).start()
                        val moved = kotlin.math.hypot((ev.rawX - downX).toDouble(), (ev.rawY - downY).toDouble())
                        if (moved < dp(24)) {
                            setIslandExpanded(true)
                        }
                        true
                    }
                    MotionEvent.ACTION_CANCEL -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(140).start()
                        true
                    }
                    else -> true
                }
            }
        }

        val thumbFrame = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(14), dp(20)).apply {
                marginEnd = if (cutoutWidthPx > 0) dp(4) else dp(6)
            }
            background = roundRect(Color.parseColor("#151918"), dp(4))
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, dp(4).toFloat())
                }
            }
        }
        val thumbImg = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        thumbFrame.addView(thumbImg)

        val statusTxt = TextView(this).apply {
            text = "Live"
            setTextColor(Color.WHITE)
            textSize = 10.5f
            maxLines = 1
            maxWidth = dp(82)
            ellipsize = TextUtils.TruncateAt.END
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }

        compact.addView(thumbFrame)
        if (cutoutWidthPx > 0) {
            compact.addView(
                View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(cutoutWidthPx + dp(4), dp(20))
                },
            )
        }
        compact.addView(statusTxt)
        islandCompactView = compact
        islandThumbImage = thumbImg
        islandStatusText = statusTxt

        // Expanded Dynamic Island: pure OLED black shell morphing out of the camera cutout
        val expandedShell = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(208), dp(364))
            setPadding(dp(6), dp(6), dp(6), dp(6))
            background = roundRect(
                Color.BLACK,
                dp(26),
                Color.parseColor("#1A1F1E"),
                dp(1),
            )
            elevation = dp(16).toFloat()
            visibility = View.GONE
        }

        val screenFrame = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
            background = roundRect(Color.parseColor("#0B0F0E"), dp(20))
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, dp(20).toFloat())
                }
            }
        }

        val screenImg = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        islandScreenImage = screenImg

        var downX = 0f
        var downY = 0f
        var downAt = 0L
        screenFrame.setOnTouchListener { v, ev ->
            if (currentDisplayId <= 0) return@setOnTouchListener false
            when (ev.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.x
                    downY = ev.y
                    downAt = System.currentTimeMillis()
                    true
                }
                MotionEvent.ACTION_UP -> {
                    val ms = mapPreviewPoint(v, downX, downY)
                    val me = mapPreviewPoint(v, ev.x, ev.y)
                    val dt = System.currentTimeMillis() - downAt
                    val dist = abs(ev.x - downX) + abs(ev.y - downY)
                    bgExecutor.execute {
                        if (dist > dp(14)) {
                            LunaDaemonManager.call(
                                "swipe",
                                JSONObject()
                                    .put("displayId", currentDisplayId)
                                    .put("x1", ms.first)
                                    .put("y1", ms.second)
                                    .put("x2", me.first)
                                    .put("y2", me.second)
                                    .put("durationMs", dt.coerceIn(120, 800)),
                            )
                        } else {
                            LunaDaemonManager.call(
                                "tap",
                                JSONObject()
                                    .put("displayId", currentDisplayId)
                                    .put("x", me.first)
                                    .put("y", me.second),
                            )
                        }
                    }
                    true
                }
                else -> true
            }
        }

        val collapseBtn = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(28), dp(28), Gravity.TOP or Gravity.START).apply {
                topMargin = dp(8)
                marginStart = dp(8)
            }
            background = roundRect(Color.parseColor("#B30E1312"), dp(99))
            setOnClickListener { setIslandExpanded(false) }
        }
        collapseBtn.addView(
            LucideIconView(this, "x", Color.WHITE, 2.0f).apply {
                layoutParams = FrameLayout.LayoutParams(dp(15), dp(15), Gravity.CENTER)
            },
        )

        val openAppBtn = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(28), dp(28), Gravity.TOP or Gravity.END).apply {
                topMargin = dp(8)
                marginEnd = dp(8)
            }
            background = roundRect(Color.parseColor("#B30E1312"), dp(99))
            setOnClickListener {
                emitEvent(mapOf("type" to "open_foreground", "app" to currentApp))
            }
        }
        openAppBtn.addView(
            LucideIconView(this, "arrow-up-right", Color.WHITE, 2.0f).apply {
                layoutParams = FrameLayout.LayoutParams(dp(15), dp(15), Gravity.CENTER)
            },
        )

        screenFrame.addView(screenImg)
        screenFrame.addView(collapseBtn)
        screenFrame.addView(openAppBtn)
        expandedShell.addView(screenFrame)
        islandExpandedView = expandedShell

        container.addView(compact)
        container.addView(expandedShell)
        islandRoot = container
        applyIslandPosition()
        try {
            windowManager.addView(container, lp)
        } catch (_: Throwable) {
        }
    }

    private fun applyIslandPosition() {
        val lp = islandParams ?: return
        var cutoutTopY = dp(6)
        var cutoutCenterOffsetX = 0
        var statusBarH = dp(28)
        val resId = resources.getIdentifier("status_bar_height", "dimen", "android")
        if (resId > 0) {
            statusBarH = resources.getDimensionPixelSize(resId)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val metrics = windowManager.currentWindowMetrics
                val cutout = metrics.windowInsets.displayCutout
                val topRect = cutout?.boundingRectTop
                if (topRect != null && !topRect.isEmpty) {
                    cutoutTopY = (topRect.top - dp(2)).coerceAtLeast(dp(4))
                    cutoutCenterOffsetX = topRect.centerX() - metrics.bounds.width() / 2
                }
            } catch (_: Throwable) {
            }
        }
        if (islandBehindCamera) {
            lp.x = cutoutCenterOffsetX
            lp.y = cutoutTopY
            lp.flags = lp.flags or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        } else {
            lp.x = 0
            lp.y = statusBarH + dp(6)
            lp.flags = lp.flags and WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS.inv()
        }
        val r = islandRoot
        if (r != null && r.isAttachedToWindow) {
            try {
                windowManager.updateViewLayout(r, lp)
            } catch (_: Throwable) {
            }
        }
    }

    private var islandMorphAnim: ValueAnimator? = null

    private fun setIslandExpanded(expand: Boolean) {
        islandExpanded = expand
        islandMorphAnim?.cancel()
        val compact = islandCompactView
        val exp = islandExpandedView
        if (expand && exp != null) {
            compact?.visibility = View.GONE
            exp.visibility = View.VISIBLE
            exp.pivotX = dp(104).toFloat()
            exp.pivotY = 0f
            exp.alpha = 0.72f
            val startW = dp(156)
            val endW = dp(208)
            val startH = dp(46)
            val endH = dp(364)
            islandMorphAnim = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 280L
                interpolator = OvershootInterpolator(0.9f)
                addUpdateListener { anim ->
                    val f = anim.animatedValue as Float
                    val cf = f.coerceIn(0f, 1.06f)
                    val lp = exp.layoutParams
                    lp.width = (startW + (endW - startW) * cf).toInt().coerceAtLeast(startW)
                    lp.height = (startH + (endH - startH) * cf).toInt().coerceAtLeast(startH)
                    exp.layoutParams = lp
                    exp.alpha = (0.72f + 0.28f * f.coerceIn(0f, 1f))
                }
                start()
            }
        } else if (compact != null) {
            exp?.visibility = View.GONE
            compact.visibility = View.VISIBLE
            compact.pivotX = compact.width.coerceAtLeast(dp(80)) * 0.5f
            compact.pivotY = 0f
            compact.scaleX = 1.12f
            compact.scaleY = 1.24f
            compact.alpha = 0.75f
            compact.animate()
                .scaleX(1f)
                .scaleY(1f)
                .alpha(1f)
                .setDuration(240)
                .setInterpolator(DecelerateInterpolator(2.3f))
                .start()
        }
        val r = islandRoot
        val lp = islandParams
        if (r != null && lp != null && r.isAttachedToWindow) {
            try {
                windowManager.updateViewLayout(r, lp)
            } catch (_: Throwable) {
            }
        }
    }

    private fun refreshUi() {
        val isActiveTask = currentStatus == "running" || currentStatus == "paused" || currentStatus == "confirm"
        val cleanResult = currentResult.trim()
        val hasResult = cleanResult.isNotEmpty() && !isActiveTask
        val showPreview = hasPreviewFrame && currentDisplayId > 0 && !hasResult
        val cleanStep = currentStep.trim()
        val showSubtitle = cleanStep.isNotEmpty() && !cleanStep.equals("Ready", ignoreCase = true)

        // No top pill — live background screen lives cleanly inside the floating box
        islandRoot?.visibility = View.GONE

        if (expanded) {
            rootView?.visibility = View.VISIBLE
            capsuleContainer?.visibility = View.GONE
            sheetContainer?.visibility = View.VISIBLE
        } else {
            sheetContainer?.visibility = View.GONE
            capsuleContainer?.visibility = View.GONE
            rootView?.visibility = View.GONE
        }

        previewWrapper?.visibility = if (showPreview) View.VISIBLE else View.GONE

        val showHeader = isActiveTask || showSubtitle || showPreview || hasResult
        headerRow?.visibility = if (showHeader) View.VISIBLE else View.GONE
        inlineCloseBtn?.visibility = if (showHeader) View.GONE else View.VISIBLE
        headerTitle?.text = if ((isActiveTask || hasResult) && currentTitle.isNotBlank()) currentTitle else "Luna"

        statusBadgeContainer?.visibility = if (showSubtitle) View.VISIBLE else View.GONE
        if (showSubtitle) {
            val formattedStep = when {
                currentStatus == "done" -> "Done"
                cleanStep.equals("stopped", ignoreCase = true) -> "Stopped"
                cleanStep.equals("done", ignoreCase = true) -> "Done"
                cleanStep.equals("paused", ignoreCase = true) -> "Paused"
                else -> cleanStep.replaceFirstChar { it.uppercase() }
            }
            val isErrOrStop = currentStatus == "error" ||
                currentStatus == "stopped" ||
                cleanStep.equals("stopped", ignoreCase = true) ||
                cleanStep.contains("error", ignoreCase = true) ||
                cleanStep.contains("failed", ignoreCase = true)
            val (bgHex, dotHex, textHex) = when {
                isErrOrStop -> Triple("#FEE2E2", "#DC2626", "#991B1B")
                currentStatus == "paused" || currentStatus == "confirm" -> Triple("#FEF3C7", "#D97706", "#92400E")
                currentStatus == "done" -> Triple("#DCFCE7", "#15803D", "#14532D")
                else -> Triple("#E6F4F1", "#0F766E", "#0B3D38")
            }
            statusBadgeContainer?.background = roundRect(Color.parseColor(bgHex), dp(12))
            statusBadgeDot?.background = roundRect(Color.parseColor(dotHex), dp(99))
            statusSubtitle?.setTextColor(Color.parseColor(textHex))
            statusSubtitle?.text = formattedStep
        }

        resultCardContainer?.visibility = if (hasResult) View.VISIBLE else View.GONE
        if (hasResult) {
            resultTextView?.text = renderMarkdown(cleanResult)
        }

        activeActionsRow?.visibility = if (isActiveTask) View.VISIBLE else View.GONE
        pauseBtn?.visibility = if (isActiveTask) View.VISIBLE else View.GONE
        stopBtn?.visibility = if (isActiveTask) View.VISIBLE else View.GONE
        takeOverBtn?.visibility = View.GONE
        pauseBtn?.text = if (currentStatus == "paused") "Resume" else "Pause"

        if (currentStatus == "confirm" && currentConfirmPrompt.isNotBlank()) {
            confirmCard?.visibility = View.VISIBLE
            confirmText?.text = currentConfirmPrompt
        } else {
            confirmCard?.visibility = View.GONE
        }

        inputField?.hint = if (isActiveTask) "Steer Luna..." else "Ask Luna..."
    }

    private fun fetchPreviewFrame(displayId: Int) {
        bgExecutor.execute {
            val res = LunaDaemonManager.call(
                "capture_frame",
                JSONObject()
                    .put("displayId", displayId)
                    .put("quality", 66)
                    .put("maxWidth", 420),
            )
            if (!res.optBoolean("ok", false)) return@execute
            val b64 = res.optString("jpegBase64", "").ifEmpty { res.optString("base64", "") }
            if (b64.isEmpty()) return@execute
            lastSourceW = res.optInt("sourceWidth", 720)
            lastSourceH = res.optInt("sourceHeight", 1280)
            val bytes = Base64.decode(b64, Base64.DEFAULT)
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@execute
            mainHandler.post {
                val firstFrame = !hasPreviewFrame
                hasPreviewFrame = true
                previewImage?.setImageBitmap(bmp)
                if (firstFrame) refreshUi()
            }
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
                try {
                    val intent = Intent(this, com.luna.luna.MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    }
                    startActivity(intent)
                } catch (_: Throwable) {
                }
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
                    android.text.style.BackgroundColorSpan(Color.parseColor("#E8EEEC")),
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
                        android.text.style.BackgroundColorSpan(Color.parseColor("#E8EEEC")),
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
                        android.text.style.ForegroundColorSpan(Color.parseColor("#0F766E")),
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
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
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
