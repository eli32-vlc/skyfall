package com.luna.luna.voice

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import java.util.Random
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * A short, warm "wonnnn" swell played when the assistant card is summoned.
 *
 * The sound is synthesized here instead of shipping an audio asset: two detuned
 * tones glide upward, a breath-like onset gives the "w", and a soft decay ends
 * it. It lives in the same preferences as the voice pack.
 */
object ActivationChime {
    const val KEY = "chime"

    private const val SAMPLE_RATE = 44100
    private const val DURATION = 0.72
    private const val TARGET_PEAK = 0.42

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
        val random = Random(7L)
        var phaseA = 0.0
        var phaseB = 0.0
        var phaseC = 0.0
        var peak = 0.0

        for (i in 0 until count) {
            val t = i.toDouble() / SAMPLE_RATE
            val progress = (t / DURATION).coerceIn(0.0, 1.0)

            // Both tones glide up and settle, which reads as "wonnnn".
            val glide = 1.0 - exp(-3.4 * progress)
            val toneA = 232.0 + 118.0 * glide
            val toneB = 348.0 + 172.0 * glide
            val vibrato = 1.0 + 0.004 * sin(2 * PI * 5.5 * t)
            phaseA += 2 * PI * toneA * vibrato / SAMPLE_RATE
            phaseB += 2 * PI * toneB * vibrato / SAMPLE_RATE
            phaseC += 2 * PI * (toneA * 0.5) / SAMPLE_RATE

            val attack = (t / 0.035).coerceAtMost(1.0)
            val release = ((1.0 - progress) / 0.35).coerceAtMost(1.0)
            val envelope = attack * sin(PI / 2 * release)
            val tremolo = 1.0 - 0.08 * sin(2 * PI * 3.2 * t) * (1.0 - progress)

            val body = sin(phaseA) * 0.55 + sin(phaseB) * 0.22 + sin(phaseC) * 0.30
            val breath = if (progress < 0.14) {
                (1.0 - progress / 0.14) * (random.nextDouble() * 2 - 1) * 0.18
            } else {
                0.0
            }

            val sample = (body * tremolo + breath) * envelope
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

        // Guarantee a silent tail so the track never clicks.
        val fade = min((SAMPLE_RATE * 0.04).toInt(), count)
        for (i in 0 until fade) {
            val gain = i.toDouble() / fade
            val index = count - 1 - i
            data[index] = (data[index] * gain).toInt().toShort()
        }
        return data
    }
}
