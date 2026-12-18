package com.luna.luna.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.luna.luna.overlay.LunaOverlayService

class LunaAssistActivity : Activity() {
    companion object {
        const val SHOW_TASK = "com.luna.luna.assistant.SHOW_TASK"
    }

    private val handler = Handler(Looper.getMainLooper())
    private val keyguard by lazy { getSystemService(KeyguardManager::class.java) }
    private var opened = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // System UI dismisses keyguard for notification taps. Don't compete with it.
        if (intent.action == SHOW_TASK) return
        if (keyguard.isKeyguardLocked) {
            if (Build.VERSION.SDK_INT >= 27) setShowWhenLocked(true)
            keyguard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = openCard()
                override fun onDismissCancelled() = finish()
                override fun onDismissError() = finish()
            })
            return
        }
        openCard()
    }

    override fun onResume() {
        super.onResume()
        if (intent.action == SHOW_TASK) openCard()
    }

    private fun openCard(retries: Int = 30) {
        if (isFinishing || isDestroyed || opened) return
        if (keyguard.isKeyguardLocked || !getSystemService(android.os.PowerManager::class.java).isInteractive) {
            if (retries > 0) handler.postDelayed({ openCard(retries - 1) }, 100)
            else finish()
            return
        }
        opened = true
        if (LunaOverlayService.isRunning) {
            LunaOverlayService.setExpanded(this, true)
        } else {
            LunaVoiceInteractionSession.triggerLunaOverlay(this)
        }
        // Keep foreground activity exemption alive briefly while LunaOverlayService attaches
        handler.postDelayed({
            try {
                finish()
                @Suppress("DEPRECATION")
                overridePendingTransition(0, 0)
            } catch (_: Throwable) {
            }
        }, 160)
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
