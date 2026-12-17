package com.luna.luna.assistant

import android.app.Activity
import android.os.Bundle

class LunaAssistActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        LunaVoiceInteractionSession.triggerLunaOverlay(this)
        finish()
    }
}
