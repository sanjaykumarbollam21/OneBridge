package com.onebridge.assistant

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native 16 kHz mono PCM AudioRecord capture, Android TextToSpeech synthesis,
 * and AudioTrack PCM playback for OneBridge Mobile.
 */
class OneBridgeAudioEngine(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val capturing = AtomicBoolean(false)
    private var audioSink: EventChannel.EventSink? = null
    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var audioTrack: AudioTrack? = null

    init {
        tts = TextToSpeech(context.applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                tts?.language = Locale.getDefault()
            }
        }
    }

    fun attachAudioSink(sink: EventChannel.EventSink?) {
        audioSink = sink
    }

    fun startCapture(): Boolean {
        if (capturing.get()) return true
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            android.util.Log.w("OneBridgeAudioEngine", "RECORD_AUDIO permission not granted")
            return false
        }
        val sampleRate = 16000
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(1280)

        var rec = createAudioRecord(MediaRecorder.AudioSource.MIC, sampleRate, minBuf)
        if (rec == null) {
            rec = createAudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, sampleRate, minBuf)
        }
        if (rec == null) {
            android.util.Log.w("OneBridgeAudioEngine", "AudioRecord initialization failed")
            return false
        }

        try {
            rec.startRecording()
            if (rec.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                rec.release()
                android.util.Log.w("OneBridgeAudioEngine", "AudioRecord did not enter recording state")
                return false
            }
        } catch (t: Throwable) {
            try {
                rec.release()
            } catch (_: Throwable) {}
            android.util.Log.w("OneBridgeAudioEngine", "AudioRecord startRecording failed: ${t.message}")
            return false
        }

        audioRecord = rec
        capturing.set(true)

        captureThread = Thread {
            val buf = ByteArray(1280) // 40ms @ 16kHz 16-bit mono
            while (capturing.get()) {
                val read = rec.read(buf, 0, buf.size)
                if (read > 0) {
                    val copy = buf.copyOf(read)
                    mainHandler.post { audioSink?.success(copy) }
                }
            }
        }.apply { start() }
        return true
    }

    private fun createAudioRecord(source: Int, sampleRate: Int, minBuf: Int): AudioRecord? {
        return try {
            val rec = AudioRecord(
                source,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf * 2
            )
            if (rec.state == AudioRecord.STATE_INITIALIZED) {
                rec
            } else {
                rec.release()
                null
            }
        } catch (_: Throwable) {
            null
        }
    }

    fun stopCapture() {
        capturing.set(false)
        try {
            captureThread?.join(300)
        } catch (_: InterruptedException) {}
        captureThread = null
        try {
            audioRecord?.stop()
        } catch (_: Throwable) {}
        try {
            audioRecord?.release()
        } catch (_: Throwable) {}
        audioRecord = null
    }

    fun speak(text: String): Boolean {
        val engine = tts ?: return false
        if (!ttsReady) return false
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "beru-${System.currentTimeMillis()}")
        return true
    }

    fun stopTts() {
        try {
            tts?.stop()
        } catch (_: Throwable) {}
        try {
            audioTrack?.pause()
            audioTrack?.flush()
        } catch (_: Throwable) {}
    }

    fun playPcmChunk(chunk: ByteArray): Boolean {
        if (chunk.isEmpty()) return false
        if (audioTrack == null) {
            val sampleRate = 16000
            val minBuf = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            ).coerceAtLeast(4096)
            audioTrack = AudioTrack(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
                minBuf,
                AudioTrack.MODE_STREAM,
                AudioManager.AUDIO_SESSION_ID_GENERATE
            ).also { it.play() }
        }
        audioTrack?.write(chunk, 0, chunk.size)
        return true
    }

    fun dispose() {
        stopCapture()
        stopTts()
        try {
            tts?.shutdown()
        } catch (_: Throwable) {}
        try {
            audioTrack?.release()
        } catch (_: Throwable) {}
        audioTrack = null
    }
}
