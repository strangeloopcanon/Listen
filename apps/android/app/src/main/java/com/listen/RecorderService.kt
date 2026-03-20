package com.listen.local

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import kotlin.concurrent.thread

class RecorderService : Service() {
    private var audioRecord: AudioRecord? = null
    private var writer: WavFileWriter? = null
    private var worker: Thread? = null
    @Volatile private var running: Boolean = false
    private var sessionId: String? = null
    private var lastError: String? = null
    private val stateLock = Any()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> startRecording()
            ACTION_STOP -> stopRecording()
        }
        return START_NOT_STICKY
    }

    private fun startRecording() {
        if (running) return

        createChannelIfNeeded()
        startForeground(NOTIFICATION_ID, buildNotification("Recording microphone"))

        val bufferSize = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(SAMPLE_RATE)

        val audioRecord = AudioRecord(
            MediaRecorder.AudioSource.MIC,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            bufferSize
        )

        if (audioRecord.state != AudioRecord.STATE_INITIALIZED) {
            audioRecord.release()
            lastError = "AudioRecord failed to initialize"
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return
        }

        val id = UUID.randomUUID().toString()
        val sessionDir = File(filesDir, "sessions/$id").apply { mkdirs() }
        val rawFile = File(sessionDir, "mic.wav")
        val writer = WavFileWriter(rawFile, SAMPLE_RATE, 1)

        this.audioRecord = audioRecord
        this.writer = writer
        this.sessionId = id
        this.lastError = null
        this.running = true

        worker = thread(name = "listen-recorder") {
            val buffer = ByteArray(bufferSize)
            try {
                audioRecord.startRecording()
                while (running) {
                    val read = audioRecord.read(buffer, 0, buffer.size)
                    if (read > 0) {
                        writer.write(buffer, read)
                    } else if (read < 0 && running) {
                        handleWorkerFailure("AudioRecord read failed: $read")
                        return@thread
                    }
                }
            } catch (error: Exception) {
                handleWorkerFailure(error.message ?: "Unexpected recorder failure")
            }
        }
    }

    private fun stopRecording() {
        val activeSession = drainActiveSession()
        val activeRecorder = activeSession.recorder
        if (activeRecorder?.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
            try {
                activeRecorder.stop()
            } catch (_: IllegalStateException) {
                // Ignore stop races while the recorder is already unwinding.
            }
        }
        if (activeSession.worker != null && activeSession.worker !== Thread.currentThread()) {
            activeSession.worker.join(1_000)
        }
        activeRecorder?.release()
        activeSession.writer?.close()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun handleWorkerFailure(message: String) {
        lastError = message

        val activeSession = drainActiveSession()
        val activeRecorder = activeSession.recorder
        if (activeRecorder?.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
            try {
                activeRecorder.stop()
            } catch (_: IllegalStateException) {
                // Ignore stop races while the recorder is already unwinding.
            }
        }
        activeRecorder?.release()
        activeSession.writer?.close()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun drainActiveSession(): ActiveSession {
        synchronized(stateLock) {
            running = false
            val activeSession = ActiveSession(
                recorder = audioRecord,
                writer = writer,
                worker = worker
            )
            audioRecord = null
            writer = null
            worker = null
            sessionId = null
            return activeSession
        }
    }

    private fun buildNotification(status: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Listen")
            .setContentText(status)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .build()
    }

    private fun createChannelIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(CHANNEL_ID, "Listen Recorder", NotificationManager.IMPORTANCE_LOW)
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val ACTION_START = "com.listen.action.START"
        const val ACTION_STOP = "com.listen.action.STOP"
        private const val CHANNEL_ID = "listen-recorder"
        private const val NOTIFICATION_ID = 4242
        private const val SAMPLE_RATE = 16_000
    }
}

private data class ActiveSession(
    val recorder: AudioRecord?,
    val writer: WavFileWriter?,
    val worker: Thread?
)

private class WavFileWriter(
    private val file: File,
    private val sampleRate: Int,
    private val channels: Int
) {
    private val output = FileOutputStream(file)
    private var pcmBytesWritten: Int = 0

    init {
        repeat(44) { output.write(0) }
    }

    fun write(buffer: ByteArray, count: Int) {
        output.write(buffer, 0, count)
        pcmBytesWritten += count
    }

    fun close() {
        output.fd.sync()
        output.close()
        RandomAccessFileWriter.writeWavHeader(file, sampleRate, channels, pcmBytesWritten)
    }
}

private object RandomAccessFileWriter {
    fun writeWavHeader(file: File, sampleRate: Int, channels: Int, pcmBytesWritten: Int) {
        java.io.RandomAccessFile(file, "rw").use { raf ->
            raf.seek(0)
            val byteRate = sampleRate * channels * 2
            val blockAlign = channels * 2
            raf.writeBytes("RIFF")
            raf.writeIntLE(36 + pcmBytesWritten)
            raf.writeBytes("WAVE")
            raf.writeBytes("fmt ")
            raf.writeIntLE(16)
            raf.writeShortLE(1)
            raf.writeShortLE(channels)
            raf.writeIntLE(sampleRate)
            raf.writeIntLE(byteRate)
            raf.writeShortLE(blockAlign)
            raf.writeShortLE(16)
            raf.writeBytes("data")
            raf.writeIntLE(pcmBytesWritten)
        }
    }

    private fun java.io.RandomAccessFile.writeIntLE(value: Int) {
        write(byteArrayOf(
            (value and 0xff).toByte(),
            ((value shr 8) and 0xff).toByte(),
            ((value shr 16) and 0xff).toByte(),
            ((value shr 24) and 0xff).toByte()
        ))
    }

    private fun java.io.RandomAccessFile.writeShortLE(value: Int) {
        write(byteArrayOf(
            (value and 0xff).toByte(),
            ((value shr 8) and 0xff).toByte()
        ))
    }
}
