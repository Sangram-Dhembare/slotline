package com.example.slotline_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CONTROL_CHANNEL = "slotline/audio_control"
    private val CAPTURE_CHANNEL = "slotline/audio_capture"
    private val RECORD_AUDIO_REQUEST_CODE = 2001

    private val sampleRate = 16000
    private val channelInConfig = AudioFormat.CHANNEL_IN_MONO
    private val channelOutConfig = AudioFormat.CHANNEL_OUT_MONO
    private val audioEncoding = AudioFormat.ENCODING_PCM_16BIT
    private val frameSamples = 320 // 20 ms at 16 kHz
    private val frameBytes = frameSamples * 2 // 16-bit PCM = 640 bytes

    private var audioRecord: AudioRecord? = null
    @Volatile
    private var audioTrack: AudioTrack? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    @Volatile
    private var isRecording = false
    private var recordingThread: Thread? = null
    private val playbackExecutor = Executors.newSingleThreadExecutor()
    private var bufferedPlaybackBytes = 0

    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CONTROL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isHardwareAvailable" -> {
                    result.success(true)
                }
                "hasPermission" -> {
                    result.success(checkPermission())
                }
                "requestPermission" -> {
                    if (checkPermission()) {
                        result.success(true)
                    } else if (pendingPermissionResult != null) {
                        result.error(
                            "permission_request_in_progress",
                            "A microphone permission request is already in progress",
                            null
                        )
                    } else {
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            RECORD_AUDIO_REQUEST_CODE
                        )
                    }
                }
                "startAudio" -> {
                    val started = startAudioSubsystems()
                    result.success(started)
                }
                "playFrame" -> {
                    val bytes = call.argument<ByteArray>("data")
                    val track = audioTrack
                    if (bytes != null && track != null && isRecording) {
                        playbackExecutor.execute {
                            try {
                                if (!isRecording || audioTrack !== track) return@execute
                                track.write(bytes, 0, bytes.size)
                                bufferedPlaybackBytes += bytes.size
                                if (track.playState != AudioTrack.PLAYSTATE_PLAYING && bufferedPlaybackBytes >= frameBytes * 3) {
                                    track.play()
                                }
                            } catch (_: Exception) {}
                        }
                    }
                    result.success(true)
                }
                "stopAudio" -> {
                    stopAudioSubsystems()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CAPTURE_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )
    }

    private fun checkPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == RECORD_AUDIO_REQUEST_CODE) {
            pendingPermissionResult?.success(checkPermission())
            pendingPermissionResult = null
        }
    }

    private fun startAudioSubsystems(): Boolean {
        if (!checkPermission()) {
            return false
        }

        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = true

            // 1. Initialize low-latency voice AudioTrack for playback
            if (audioTrack == null) {
                val minTrackBuf = AudioTrack.getMinBufferSize(sampleRate, channelOutConfig, audioEncoding)
                val trackBufSize = maxOf(minTrackBuf, frameBytes * 12)

                val audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()

                val audioFormat = AudioFormat.Builder()
                    .setSampleRate(sampleRate)
                    .setChannelMask(channelOutConfig)
                    .setEncoding(audioEncoding)
                    .build()

                audioTrack = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    AudioTrack.Builder()
                        .setAudioAttributes(audioAttributes)
                        .setAudioFormat(audioFormat)
                        .setBufferSizeInBytes(trackBufSize)
                        .setTransferMode(AudioTrack.MODE_STREAM)
                        .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                        .build()
                } else {
                    @Suppress("DEPRECATION")
                    AudioTrack(
                        audioAttributes,
                        audioFormat,
                        trackBufSize,
                        AudioTrack.MODE_STREAM,
                        AudioManager.AUDIO_SESSION_ID_GENERATE
                    )
                }
            }

            if (audioTrack?.state != AudioTrack.STATE_INITIALIZED) {
                stopAudioSubsystems()
                return false
            }

            // 2. Initialize voice-communication AudioRecord (enables hardware AGC/AEC)
            if (audioRecord == null) {
                val minRecordBuf = AudioRecord.getMinBufferSize(sampleRate, channelInConfig, audioEncoding)
                val recordBufSize = maxOf(minRecordBuf, frameBytes * 8)

                val record = AudioRecord(
                    MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                    sampleRate,
                    channelInConfig,
                    audioEncoding,
                    recordBufSize
                )
                audioRecord = record

                if (AcousticEchoCanceler.isAvailable()) {
                    try {
                        aec = AcousticEchoCanceler.create(record.audioSessionId)?.apply {
                            enabled = true
                        }
                    } catch (_: Exception) {}
                }

                if (NoiseSuppressor.isAvailable()) {
                    try {
                        ns = NoiseSuppressor.create(record.audioSessionId)?.apply {
                            enabled = true
                        }
                    } catch (_: Exception) {}
                }
            }

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                stopAudioSubsystems()
                return false
            }

            audioRecord?.startRecording()
            if (audioRecord?.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                stopAudioSubsystems()
                return false
            }
            isRecording = true

            // 3. Start background capture thread
            recordingThread = Thread {
                val buffer = ByteArray(frameBytes)
                while (isRecording && audioRecord != null) {
                    var offset = 0
                    while (offset < frameBytes && isRecording && audioRecord != null) {
                        val read = audioRecord?.read(buffer, offset, frameBytes - offset) ?: -1
                        if (read <= 0) break
                        offset += read
                    }
                    if (offset == frameBytes) {
                        val frameCopy = buffer.copyOf()
                        mainHandler.post {
                            eventSink?.success(frameCopy)
                        }
                    }
                }
            }.apply {
                priority = Thread.MAX_PRIORITY
                start()
            }

            return true
        } catch (_: Exception) {
            stopAudioSubsystems()
            return false
        }
    }

    private fun stopAudioSubsystems() {
        isRecording = false
        bufferedPlaybackBytes = 0
        recordingThread?.interrupt()
        recordingThread = null

        try {
            aec?.release()
        } catch (_: Exception) {}
        aec = null

        try {
            ns?.release()
        } catch (_: Exception) {}
        ns = null

        try {
            audioRecord?.stop()
            audioRecord?.release()
        } catch (_: Exception) {}
        audioRecord = null

        try {
            audioTrack?.stop()
            audioTrack?.release()
        } catch (_: Exception) {}
        audioTrack = null

        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = false
            audioManager.mode = AudioManager.MODE_NORMAL
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        pendingPermissionResult?.success(false)
        pendingPermissionResult = null
        stopAudioSubsystems()
        super.onDestroy()
    }
}
