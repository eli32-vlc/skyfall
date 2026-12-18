package com.luna.luna.assistant

import android.content.Context
import android.app.KeyguardManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import com.luna.luna.voice.Dictation
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import com.luna.luna.MainActivity
import com.luna.luna.overlay.LunaOverlayService

class LunaRecognitionService : RecognitionService() {
    private var session: Dictation? = null

    override fun onStartListening(recognizerIntent: Intent, listener: Callback) {
        fun words(text: String) = Bundle().apply {
            putStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION, arrayListOf(text))
        }
        session?.cancel()
        var heard = false
        session = Dictation(this, {
            runCatching { listener.readyForSpeech(Bundle()) }
        }, { text, rms ->
            runCatching {
                listener.rmsChanged(20f * kotlin.math.log10(rms.coerceAtLeast(0.0001f)))
                if (text.isNotBlank()) {
                    if (!heard) listener.beginningOfSpeech()
                    heard = true
                    if (recognizerIntent.getBooleanExtra(android.speech.RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)) {
                        listener.partialResults(words(text))
                    }
                }
            }
        }, { text ->
            runCatching {
                listener.endOfSpeech()
                listener.results(words(text))
            }
        }, { code -> runCatching { listener.error(code) } }).also { it.start() }
    }

    override fun onCancel(listener: Callback) { session?.cancel() }
    override fun onStopListening(listener: Callback) { session?.finish() }
    override fun onDestroy() {
        session?.cancel()
        super.onDestroy()
    }
}

class LunaVoiceInteractionService : VoiceInteractionService() {
    override fun onLaunchVoiceAssistFromKeyguard() {
        LunaVoiceInteractionSession.triggerLunaOverlay(this)
    }

    override fun onShowSessionFailed(args: Bundle) {
        LunaVoiceInteractionSession.triggerLunaOverlay(this)
    }
}

class LunaVoiceInteractionSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession {
        return LunaVoiceInteractionSession(this)
    }
}

class LunaVoiceInteractionSession(context: Context) : VoiceInteractionSession(context) {
    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        triggerLunaOverlay(context)
        // Delay hide slightly so Android keeps the assistant FGS exemption alive while LunaOverlayService starts
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            try {
                hide()
            } catch (_: Throwable) {
            }
        }, 250)
    }

    companion object {
        fun triggerLunaOverlay(context: Context) {
            val locked = context.getSystemService(KeyguardManager::class.java).isKeyguardLocked
            if (!locked && Settings.canDrawOverlays(context)) {
                try {
                    val startIntent = Intent(context, LunaOverlayService::class.java).apply {
                        action = LunaOverlayService.ACTION_START
                        putExtra("expand", true)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(startIntent)
                    } else {
                        context.startService(startIntent)
                    }
                    return
                } catch (_: Throwable) {
                    // Fallback through translucent LunaAssistActivity if OEM blocked direct background FGS start
                }
            }
            val target = if (context is LunaAssistActivity || (!locked && !Settings.canDrawOverlays(context)))
                MainActivity::class.java else LunaAssistActivity::class.java
            val intent = Intent(context, target).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            try {
                context.startActivity(intent)
            } catch (_: Throwable) {
                val main = Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                }
                if (!locked) runCatching { context.startActivity(main) }
            }
        }
    }
}
