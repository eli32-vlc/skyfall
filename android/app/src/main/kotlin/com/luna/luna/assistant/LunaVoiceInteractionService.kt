package com.luna.luna.assistant

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.speech.RecognitionService
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import com.luna.luna.MainActivity
import com.luna.luna.overlay.LunaOverlayService

class LunaRecognitionService : RecognitionService() {
    override fun onStartListening(recognizerIntent: Intent?, listener: Callback?) {}
    override fun onCancel(listener: Callback?) {}
    override fun onStopListening(listener: Callback?) {}
}

class LunaVoiceInteractionService : VoiceInteractionService() {
    override fun onReady() {
        super.onReady()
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
            if (Settings.canDrawOverlays(context)) {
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
                    LunaOverlayService.setExpanded(context, true)
                    return
                } catch (_: Throwable) {
                    // Fallback through translucent LunaAssistActivity if OEM blocked direct background FGS start
                }
            }
            val intent = Intent(context, LunaAssistActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            try {
                context.startActivity(intent)
            } catch (_: Throwable) {
                val main = Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                }
                context.startActivity(main)
            }
        }
    }
}
