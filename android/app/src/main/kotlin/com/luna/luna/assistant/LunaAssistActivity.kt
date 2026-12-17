package com.luna.luna.assistant

import android.app.Activity
import android.os.Bundle
import android.os.Handler
import android.os.Looper

class LunaAssistActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        LunaVoiceInteractionSession.triggerLunaOverlay(this)
        // Keep foreground activity exemption alive briefly while LunaOverlayService attaches
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                finish()
                @Suppress("DEPRECATION")
                overridePendingTransition(0, 0)
            } catch (_: Throwable) {
            }
        }, 160)
    }
}
