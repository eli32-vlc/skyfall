package com.luna.luna.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper

class LunaAssistActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (keyguard.isKeyguardLocked) {
            if (Build.VERSION.SDK_INT >= 27) setShowWhenLocked(true)
            keyguard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() {
                    if (!isFinishing && !isDestroyed && !keyguard.isKeyguardLocked) openCard()
                    else finish()
                }
                override fun onDismissCancelled() = finish()
                override fun onDismissError() = finish()
            })
            return
        }
        openCard()
    }

    private fun openCard() {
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
