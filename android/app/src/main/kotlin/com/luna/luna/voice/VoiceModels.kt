package com.luna.luna.voice

import android.content.Context
import java.io.File
import java.io.InputStream

object VoiceModels {
    const val KEY = "voice_pack_enabled"
    private var pack: VoicePack? = null
    @Volatile private var ready: Boolean? = null

    @Synchronized
    private fun pack(context: Context): VoicePack = pack ?: VoicePack(
        context.noBackupFilesDir,
        context.assets.open("voice-pack.txt").bufferedReader().use { it.readText() },
    ).also { pack = it }

    @Synchronized
    fun installed(context: Context): Boolean = ready ?: runCatching {
        pack(context).installed()
    }.getOrDefault(false).also { ready = it }

    fun directory(context: Context) = pack(context).directory

    fun install(context: Context, input: InputStream, progress: (Int) -> Unit) {
        pack(context).install(input, progress)
        ready = true
        File(context.noBackupFilesDir, "small-streaming-en-26-11-02").deleteRecursively()
    }

    fun enabled(context: Context) =
        installed(context) && context.getSharedPreferences("voice", Context.MODE_PRIVATE).getBoolean(KEY, true)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences("voice", Context.MODE_PRIVATE).edit()
            .putBoolean(KEY, enabled).apply()
        if (!enabled) SpeechPlayer.stopAndUnload()
    }
}
