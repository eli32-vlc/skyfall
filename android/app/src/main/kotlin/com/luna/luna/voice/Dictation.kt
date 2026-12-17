package com.luna.luna.voice

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.AssetManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.speech.SpeechRecognizer
import com.k2fsa.sherpa.onnx.EndpointConfig
import com.k2fsa.sherpa.onnx.EndpointRule
import com.k2fsa.sherpa.onnx.OnlineModelConfig
import com.k2fsa.sherpa.onnx.OnlineRecognizer
import com.k2fsa.sherpa.onnx.OnlineRecognizerConfig
import com.k2fsa.sherpa.onnx.OnlineTransducerModelConfig
import java.util.concurrent.Executors
import kotlin.math.sqrt

@androidx.annotation.Keep
class EnglishDecoder(assets: AssetManager) {
    private val model = OnlineRecognizer(assets, OnlineRecognizerConfig(
        modelConfig = OnlineModelConfig(
            transducer = OnlineTransducerModelConfig(
                encoder = "asr/encoder-epoch-99-avg-1.int8.onnx",
                decoder = "asr/decoder-epoch-99-avg-1.int8.onnx",
                joiner = "asr/joiner-epoch-99-avg-1.int8.onnx",
            ),
            tokens = "asr/tokens.txt", numThreads = 2,
        ),
        endpointConfig = EndpointConfig(
            rule1 = EndpointRule(false, 8f, 0f),
            rule2 = EndpointRule(true, 1.1f, 0f),
            rule3 = EndpointRule(false, 45f, 0f),
        ),
    ))
    private val stream = model.createStream()
    val endpoint get() = model.isEndpoint(stream)

    fun accept(samples: FloatArray): String {
        stream.acceptWaveform(samples, 16000)
        while (model.isReady(stream)) model.decode(stream)
        return model.getResult(stream).text.trim().lowercase()
    }

    fun finish(): String {
        accept(FloatArray(8000))
        stream.inputFinished()
        while (model.isReady(stream)) model.decode(stream)
        return model.getResult(stream).text.trim().lowercase()
    }

    fun close() {
        stream.release()
        model.release()
    }
}

class Dictation(
    context: Context,
    private val ready: () -> Unit,
    private val partial: (String, Float) -> Unit,
    private val result: (String) -> Unit,
    private val error: (Int) -> Unit,
) {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var cancelled = false
    @Volatile private var finishing = false
    fun cancel() { cancelled = true }
    fun finish() { finishing = true }
    private fun deliver(action: () -> Unit) {
        main.post { if (!cancelled) action() }
    }

    @SuppressLint("MissingPermission")
    fun start() {
        SpeechPlayer.stop()
        executor.execute {
            var recorder: AudioRecord? = null
            var decoder: EnglishDecoder? = null
            try {
                if (cancelled) return@execute
                val mono = AudioFormat.CHANNEL_IN_MONO
                val pcm = AudioFormat.ENCODING_PCM_16BIT
                val audio = AudioRecord.Builder()
                    .setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
                    .setAudioFormat(AudioFormat.Builder().setSampleRate(16000)
                        .setChannelMask(mono).setEncoding(pcm).build())
                    .setBufferSizeInBytes(maxOf(64000, AudioRecord.getMinBufferSize(16000, mono, pcm)))
                    .build()
                recorder = audio
                audio.startRecording()
                check(audio.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                deliver(ready)
                val english = EnglishDecoder(app.assets)
                decoder = english
                val buffer = ShortArray(1280)
                var received = 0
                while (!cancelled && !finishing && received < 16000 * 45) {
                    val count = audio.read(buffer, 0, buffer.size)
                    check(count > 0)
                    received += count
                    val samples = FloatArray(count) { buffer[it] / 32768f }
                    val rms = sqrt(samples.fold(0f) { sum, v -> sum + v * v } / count)
                    val words = english.accept(samples)
                    deliver { partial(words, rms) }
                    if (english.endpoint) break
                }
                audio.stop()
                if (cancelled) return@execute
                val text = english.finish()
                deliver {
                    if (text.isEmpty()) error(SpeechRecognizer.ERROR_NO_MATCH) else result(text)
                }
            } catch (_: SecurityException) {
                deliver { error(SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS) }
            } catch (_: Exception) {
                deliver { error(SpeechRecognizer.ERROR_AUDIO) }
            } catch (_: LinkageError) {
                deliver { error(SpeechRecognizer.ERROR_RECOGNIZER_BUSY) }
            } finally {
                recorder?.release()
                decoder?.close()
            }
        }
    }

    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }
}
