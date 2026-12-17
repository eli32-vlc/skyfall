package com.luna.luna.voice

import android.content.Context
import java.io.File
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import com.k2fsa.sherpa.onnx.GenerationConfig
import com.k2fsa.sherpa.onnx.OfflineTts
import com.k2fsa.sherpa.onnx.OfflineTtsConfig
import com.k2fsa.sherpa.onnx.OfflineTtsModelConfig
import com.k2fsa.sherpa.onnx.OfflineTtsPocketModelConfig
import com.k2fsa.sherpa.onnx.WaveReader
import java.util.concurrent.Executors

// Sherpa JNI resolves invoke(float[]): Integer, not a lambda's erased invoke(Object).
@androidx.annotation.Keep
class AudioCallback(
    private val cancelled: () -> Boolean,
    private val output: (FloatArray) -> Unit,
) : (FloatArray) -> Int {
    override fun invoke(samples: FloatArray): Int {
        if (!cancelled()) output(samples)
        return if (cancelled()) 0 else 1
    }
}

class PocketVoice(private val directory: File) {
    private fun path(name: String) = File(directory, "pocket/$name").absolutePath
    private val voice = WaveReader.readWave(path("bria.wav"))
    private val engine = OfflineTts(null, OfflineTtsConfig(
        model = OfflineTtsModelConfig(
            numThreads = 2,
            pocket = OfflineTtsPocketModelConfig(
                lmFlow = path("lm_flow.int8.onnx"),
                lmMain = path("lm_main.int8.onnx"),
                encoder = path("encoder.onnx"),
                decoder = path("decoder.int8.onnx"),
                textConditioner = path("text_conditioner.onnx"),
                vocabJson = path("vocab.json"),
                tokenScoresJson = path("token_scores.json"),
                voiceEmbeddingCacheCapacity = 1,
            ),
        ),
    ))
    val rate = engine.sampleRate()

    fun synthesize(text: String, cancelled: () -> Boolean, output: (FloatArray) -> Unit) {
        val config = GenerationConfig(
            referenceAudio = voice.samples,
            referenceSampleRate = voice.sampleRate,
            numSteps = 3,
            extra = mapOf("temperature" to "0.5", "chunk_size" to "8"),
        )
        // Limit the amount of work retained by native generation after Stop.
        var rest = text.trim()
        while (rest.isNotEmpty() && !cancelled()) {
            val end = if (rest.length <= 160) rest.length else {
                rest.lastIndexOfAny(charArrayOf('.', '!', '?', '\n'), 159)
                    .takeIf { it >= 50 }?.plus(1)
                    ?: rest.lastIndexOf(' ', 160).takeIf { it > 0 } ?: 160
            }
            val chunk = rest.take(end)
            rest = rest.drop(end).trimStart()
            if (!chunk.any { it.isLetterOrDigit() }) continue
            engine.generateWithConfigAndCallback(chunk, config, AudioCallback(cancelled, output))
        }
    }

    fun release() = engine.release()
}

object SpeechPlayer {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var model: PocketVoice? = null
    @Volatile private var session = 0L
    private var completion: ((String?) -> Unit)? = null
    private val unload = Runnable {
        worker.execute {
            model?.release()
            model = null
        }
    }

    fun stop() {
        session++
        val callback = completion
        completion = null
        callback?.invoke(null)
    }

    fun stopAndUnload() {
        stop()
        main.removeCallbacks(unload)
        unload.run()
    }

    fun speak(context: Context, text: String, started: () -> Unit, finished: (String?) -> Unit) {
        if (!VoiceModels.enabled(context)) return finished("On-device models are off.")
        stop()
        val id = session
        val app = context.applicationContext
        completion = finished
        main.removeCallbacks(unload)
        worker.execute {
            val manager = app.getSystemService(AudioManager::class.java)
            val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
            val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener({ change ->
                    if (change < 0 && id == session) stop()
                }, main).build()
            var track: AudioTrack? = null
            var error: String? = null
            try {
                if (id != session || !VoiceModels.enabled(app)) return@execute
                val voice = model ?: PocketVoice(VoiceModels.directory(app)).also { model = it }
                if (id != session) return@execute
                val format = AudioFormat.ENCODING_PCM_FLOAT
                val mono = AudioFormat.CHANNEL_OUT_MONO
                val buffer = AudioTrack.getMinBufferSize(voice.rate, mono, format)
                check(buffer > 0)
                val player = AudioTrack.Builder().setAudioAttributes(attributes)
                    .setAudioFormat(AudioFormat.Builder().setSampleRate(voice.rate)
                        .setChannelMask(mono).setEncoding(format).build())
                    .setBufferSizeInBytes(maxOf(buffer, voice.rate / 2)).build()
                track = player
                var frames = 0L
                var failed = false
                voice.synthesize(text, { id != session || failed }) { samples ->
                    if (frames == 0L) {
                        if (manager.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                            failed = true
                            return@synthesize
                        }
                        player.play()
                        main.post { if (id == session) started() }
                    }
                    var offset = 0
                    while (offset < samples.size && id == session) {
                        val n = player.write(samples, offset, minOf(1200, samples.size - offset), AudioTrack.WRITE_BLOCKING)
                        if (n <= 0) {
                            failed = true
                            break
                        }
                        offset += n
                        frames += n
                    }
                }
                check(!failed && frames > 0)
                val deadline = android.os.SystemClock.elapsedRealtime() + 3000
                while (id == session && player.playbackHeadPosition < frames &&
                    android.os.SystemClock.elapsedRealtime() < deadline) Thread.sleep(20)
            } catch (e: Exception) {
                error = "Couldn’t play audio. Check your output and try again."
            } catch (e: LinkageError) {
                error = "Voice playback isn’t available on this device."
            } finally {
                track?.release()
                manager.abandonAudioFocusRequest(focus)
                main.post {
                    if (id == session) {
                        val callback = completion
                        completion = null
                        callback?.invoke(error)
                    }
                    if (completion == null) {
                        main.removeCallbacks(unload)
                        main.postDelayed(unload, 60000)
                    }
                }
            }
        }
    }
}
