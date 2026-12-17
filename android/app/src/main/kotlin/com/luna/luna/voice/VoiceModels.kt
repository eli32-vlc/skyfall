package com.luna.luna.voice

import android.content.Context

object VoiceModels {
    const val KEY = "local_models"

    fun enabled(context: Context) =
        context.getSharedPreferences("voice", Context.MODE_PRIVATE).getBoolean(KEY, true)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences("voice", Context.MODE_PRIVATE).edit()
            .putBoolean(KEY, enabled).apply()
        if (!enabled) SpeechPlayer.stopAndUnload()
    }
}
