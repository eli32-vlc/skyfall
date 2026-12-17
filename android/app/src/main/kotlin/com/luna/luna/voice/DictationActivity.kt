package com.luna.luna.voice

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.ResultReceiver
import android.provider.Settings
import android.speech.SpeechRecognizer
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView

// Microphone capture belongs to a visible activity, not a background overlay service.
class DictationActivity : Activity() {
    private var session: Dictation? = null
    private var completed = false
    private lateinit var title: TextView
    private lateinit var transcript: TextView
    private lateinit var action: Button
    private lateinit var waveform: View
    private val samples = FloatArray(31)
    private fun dp(n: Int) = (resources.displayMetrics.density * n).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!VoiceModels.enabled(this)) return complete("")
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        window.setDimAmount(0.22f)
        val root = FrameLayout(this)
        root.setOnClickListener { complete("") }
        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            isClickable = true
            setPadding(dp(20), dp(20), dp(20), dp(14))
            background = GradientDrawable().apply {
                cornerRadius = dp(24).toFloat()
                setColor(Color.WHITE)
            }
        }
        title = TextView(this).apply { textSize = 18f; setTextColor(Color.BLACK) }
        sheet.addView(title)
        waveform = object : View(this) {
            val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#225DD9")
                strokeWidth = dp(4).toFloat()
                strokeCap = Paint.Cap.ROUND
            }
            override fun onDraw(canvas: Canvas) {
                samples.forEachIndexed { i, level ->
                    val x = width * (i + 0.5f) / samples.size
                    val h = dp(1) + dp(18) * level
                    canvas.drawLine(x, height / 2f - h, x, height / 2f + h, pen)
                }
            }
        }
        sheet.addView(waveform, dp(224), dp(64))
        transcript = TextView(this).apply {
            gravity = Gravity.CENTER
            maxLines = 4
            textSize = 16f
            setTextColor(Color.parseColor("#374151"))
            setPadding(0, 0, 0, dp(14))
        }
        sheet.addView(transcript)
        val controls = LinearLayout(this)
        fun button(label: String, primary: Boolean, click: () -> Unit): Button {
            val button = Button(this).apply {
                text = label
                isAllCaps = false
                setTextColor(if (primary) Color.WHITE else Color.BLACK)
                background = GradientDrawable().apply {
                    cornerRadius = dp(24).toFloat()
                    setColor(Color.parseColor(if (primary) "#225DD9" else "#F1F3F6"))
                }
                setOnClickListener { click() }
            }
            controls.addView(button, LinearLayout.LayoutParams(0, dp(48), 1f).apply {
                if (primary) marginStart = dp(10)
            })
            return button
        }
        button("Cancel", false) { complete("") }
        action = button("Send now", true) { session?.finish() }
        sheet.addView(controls)
        root.addView(sheet, FrameLayout.LayoutParams(minOf(dp(480), resources.displayMetrics.widthPixels - dp(24)), -2,
            Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = dp(20) })
        setContentView(root)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) listen()
        else requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) listen()
        else fail(SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS)
    }

    private fun listen() {
        if (completed || !VoiceModels.enabled(this)) return complete("")
        title.text = "Starting microphone…"
        transcript.text = "Speak in English. Pausing sends your request."
        waveform.visibility = View.VISIBLE
        samples.fill(0f)
        action.text = "Send now"
        action.isEnabled = false
        action.alpha = 0.45f
        action.setOnClickListener {
            title.text = "Finishing…"
            session?.finish()
        }
        session = Dictation(this, { title.text = "Listening" }, { text, rms ->
            samples.copyInto(samples, 0, 1)
            samples[samples.lastIndex] = (rms * 14).coerceAtMost(1f)
            waveform.invalidate()
            if (text.isNotEmpty()) {
                transcript.text = text
                action.isEnabled = true
                action.alpha = 1f
            }
        }, ::complete, ::fail).also { it.start() }
    }

    private fun fail(code: Int) {
        if (!VoiceModels.enabled(this)) return complete("")
        val permission = code == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS
        val unavailable = code == SpeechRecognizer.ERROR_RECOGNIZER_BUSY
        title.text = when {
            permission -> "Microphone access is off"
            unavailable -> "Couldn’t start Moonshine"
            code == SpeechRecognizer.ERROR_NO_MATCH -> "I didn’t catch that"
            else -> "Microphone unavailable"
        }
        waveform.visibility = View.GONE
        transcript.text = when {
            permission -> "Allow microphone access in Permissions."
            unavailable -> "Check available storage and try again."
            code == SpeechRecognizer.ERROR_NO_MATCH -> "Try speaking closer to your phone."
            else -> "Check microphone access or close other recording apps."
        }
        action.isEnabled = true
        action.alpha = 1f
        action.text = if (permission) "Settings" else "Try again"
        action.setOnClickListener {
            if (permission) {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                complete("")
            } else listen()
        }
    }

    private fun complete(text: String) {
        if (completed) return
        completed = true
        session?.cancel()
        @Suppress("DEPRECATION")
        intent.getParcelableExtra<ResultReceiver>("receiver")?.send(0, Bundle().apply { putString("text", text) })
        finish()
    }

    override fun onStop() {
        complete("")
        super.onStop()
    }
}
