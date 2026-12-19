package com.luna.luna.voice

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/// A 90 ms tone played when the assistant card is summoned.
object ActivationChime {
    const val KEY = "chime"

    private const val SAMPLE_RATE = 44100
    private const val DURATION = 0.09
    private const val TARGET_PEAK = 0.45

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    fun enabled(context: Context): Boolean =
        context.getSharedPreferences("voice", Context.MODE_PRIVATE).getBoolean(KEY, true)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences("voice", Context.MODE_PRIVATE).edit()
            .putBoolean(KEY, enabled).apply()
    }

    fun play(context: Context) {
        if (!enabled(context)) return
        worker.execute {
            runCatching { playNow() }
        }
    }

    private fun playNow() {
        val samples = render()
        val bytes = ByteArray(samples.size * 2)
        for (i in samples.indices) {
            val value = samples[i].toInt()
            bytes[i * 2] = (value and 0xFF).toByte()
            bytes[i * 2 + 1] = ((value shr 8) and 0xFF).toByte()
        }
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val track = AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(SAMPLE_RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(bytes.size)
            .build()
        track.write(bytes, 0, bytes.size)
        track.setVolume(0.9f)
        track.play()
        // Static tracks stay allocated until released; free it after playback.
        main.postDelayed({
            runCatching {
                track.stop()
                track.release()
            }
        }, ((DURATION * 1000).toLong()) + 250)
    }

    private fun render(): ShortArray {
        val count = (SAMPLE_RATE * DURATION).toInt()
        val data = ShortArray(count)
        var phase = 0.0
        var peak = 0.0

        for (i in 0 until count) {
            val t = i.toDouble() / SAMPLE_RATE
            // One short tone with a fast attack and a quick decay.
            phase += 2 * PI * 1244.0 / SAMPLE_RATE
            val attack = (t / 0.004).coerceAtMost(1.0)
            val decay = exp(-34.0 * t)
            val sample = (sin(phase) * 0.8 + sin(phase * 2) * 0.2) * attack * decay
            peak = max(peak, abs(sample))
            data[i] = (sample * Short.MAX_VALUE).toInt()
                .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                .toShort()
        }

        if (peak > 0.0) {
            val gain = TARGET_PEAK / peak
            for (i in data.indices) {
                data[i] = (data[i] * gain).toInt()
                    .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                    .toShort()
            }
        }

        val fade = min((SAMPLE_RATE * 0.008).toInt(), count)
        for (i in 0 until fade) {
            val gain = i.toDouble() / fade
            val index = count - 1 - i
            data[index] = (data[index] * gain).toInt().toShort()
        }
        return data
    }

}
