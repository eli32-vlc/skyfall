package com.luna.luna.overlay

import android.app.Activity
import android.os.Bundle
import android.view.WindowManager

/** A normal app window for explicit summons while Android suppresses overlays. */
class TaskCardActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (LunaOverlayService.running?.attachCard(this) != true) finish()
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations && LunaOverlayService.running?.dictating != true) finish()
    }

    override fun onDestroy() {
        LunaOverlayService.running?.detachCard(this)
        super.onDestroy()
    }
}
