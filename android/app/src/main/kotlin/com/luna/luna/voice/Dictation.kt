package com.luna.luna.voice

import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.speech.SpeechRecognizer
import ai.moonshine.voice.JNI
import ai.moonshine.voice.TranscriberOption
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.sqrt

@androidx.annotation.Keep
class EnglishDecoder(context: Context) {
    private val model: Int
    private val stream: Int
    private var pending = 0
    private var received = 0
    private var text = ""
    var endpoint = false
        private set

    init {
        JNI.ensureLibraryLoaded()
        // The file loader avoids holding a second copy of the model on the Java heap.
        val dir = File(context.noBackupFilesDir, "small-streaming-en-26-11-02")
        check(dir.isDirectory || dir.mkdirs())
        for (name in requireNotNull(context.assets.list("moonshine"))) {
            val file = File(dir, name)
            if (file.isFile) continue
            val part = File(dir, "$name.part")
            context.assets.open("moonshine/$name").use { input ->
                part.outputStream().use { input.copyTo(it, 65536) }
            }
            check(part.renameTo(file))
        }
        model = JNI.moonshineLoadTranscriberFromFiles(
            dir.absolutePath, JNI.MOONSHINE_MODEL_ARCH_SMALL_STREAMING,
            arrayOf(TranscriberOption("transcription_interval", "0.32")),
        )
        check(model >= 0)
        stream = JNI.moonshineCreateStream(model, 0)
        if (stream < 0 || JNI.moonshineStartStream(model, stream) != 0) {
            close()
            error("Unable to start Moonshine")
        }
    }

    fun accept(samples: FloatArray): String {
        check(JNI.moonshineAddAudioToStream(model, stream, samples, 16000, 0) == 0)
        received += samples.size
        pending += samples.size
        if (pending >= 5120) {
            pending = 0
            update(0)
        }
        return text
    }

    private fun update(flags: Int) {
        val transcript = checkNotNull(JNI.moonshineTranscribeStream(model, stream, flags))
        val lines = transcript.lines.orEmpty()
        text = lines.joinToString(" ") { it.text.orEmpty().trim() }.trim()
        endpoint = if (text.isEmpty()) received >= 16000 * 8 else lines.last().isComplete
    }

    fun finish(): String {
        check(JNI.moonshineStopStream(model, stream) == 0)
        update(JNI.MOONSHINE_FLAG_FORCE_UPDATE)
        return text
    }

    fun close() {
        if (stream >= 0) JNI.moonshineFreeStream(model, stream)
        JNI.moonshineFreeTranscriber(model)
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
    private val prefs = app.getSharedPreferences("voice", Context.MODE_PRIVATE)
    private val modelSwitch = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == VoiceModels.KEY && !VoiceModels.enabled(app) && !cancelled) {
            cancel()
            error(SpeechRecognizer.ERROR_CLIENT)
        }
    }
    @Volatile private var cancelled = false
    @Volatile private var finishing = false
    fun cancel() { cancelled = true }
    fun finish() { finishing = true }
    private fun deliver(action: () -> Unit) {
        main.post { if (!cancelled) action() }
    }

    @SuppressLint("MissingPermission")
    fun start() {
        if (!VoiceModels.enabled(app)) {
            main.post { if (!cancelled) error(SpeechRecognizer.ERROR_CLIENT) }
            return
        }
        prefs.registerOnSharedPreferenceChangeListener(modelSwitch)
        SpeechPlayer.stop()
        executor.execute {
            var recorder: AudioRecord? = null
            var decoder: EnglishDecoder? = null
            try {
                if (cancelled || !VoiceModels.enabled(app)) return@execute
                val english = EnglishDecoder(app)
                decoder = english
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
                val code = if (decoder == null) SpeechRecognizer.ERROR_RECOGNIZER_BUSY
                    else SpeechRecognizer.ERROR_AUDIO
                deliver { error(code) }
            } catch (_: LinkageError) {
                deliver { error(SpeechRecognizer.ERROR_RECOGNIZER_BUSY) }
            } finally {
                prefs.unregisterOnSharedPreferenceChangeListener(modelSwitch)
                recorder?.release()
                decoder?.close()
            }
        }
    }

    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }
}
