package com.velour.music.velour_music

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.io.File

class NativeAudioEngine(
    private val context: Context,
    private val onStateEvent: (event: String, payload: Map<String, Any?>) -> Unit
) {
    companion object {
        init {
            System.loadLibrary("desibeats_dsp")
        }
    }

    private val audioManager =
        context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private var nativeHandle: Long = nativeCreate()
    private var focusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false
    private var pausedByTransientFocus = false
    private var completionNotified = false
    private var tickerRunning = false
    private var lastGaplessCount = 0

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                hasAudioFocus = false
                pausedByTransientFocus = false
                if (nativeHandle != 0L) {
                    nativeSetDucking(nativeHandle, false)
                    nativePause(nativeHandle)
                }
                emitStateSnapshot("focus_lost")
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (nativeHandle != 0L && nativeIsPlaying(nativeHandle)) {
                    pausedByTransientFocus = true
                    nativePause(nativeHandle)
                    emitStateSnapshot("focus_paused")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                if (nativeHandle != 0L) {
                    nativeSetDucking(nativeHandle, true)
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasAudioFocus = true
                if (nativeHandle != 0L) {
                    nativeSetDucking(nativeHandle, false)
                    if (pausedByTransientFocus) {
                        pausedByTransientFocus = false
                        nativePlay(nativeHandle)
                        startTicker()
                        emitStateSnapshot("focus_resumed")
                    }
                }
            }
        }
    }

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
            if (nativeHandle != 0L && nativeIsPlaying(nativeHandle)) {
                nativeRequestStreamRestart(nativeHandle)
            }
            onRouteUpdated()
        }

        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
            // Pause on headphone/Bluetooth disconnect when currently playing (standard safety UX)
            val route = currentAudioRouteInfo()["routeType"] as? String
            val disconnectedExternal = removedDevices?.any { dev ->
                dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    dev.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    dev.type == AudioDeviceInfo.TYPE_USB_HEADSET
            } == true
            if (disconnectedExternal && route == "mobile_speaker" &&
                nativeHandle != 0L && nativeIsPlaying(nativeHandle)
            ) {
                nativePause(nativeHandle)
                emitStateSnapshot("becoming_noisy")
            }
            if (nativeHandle != 0L) {
                nativeRequestStreamRestart(nativeHandle)
            }
            onRouteUpdated()
        }
    }

    private val tickerRunnable = object : Runnable {
        override fun run() {
            if (nativeHandle == 0L) {
                tickerRunning = false
                return
            }
            val playing = nativeIsPlaying(nativeHandle)
            val completed = nativeIsCompleted(nativeHandle)
            val posMs = nativeGetPositionMs(nativeHandle)
            val durMs = nativeGetDurationMs(nativeHandle)
            val gapCount = nativeGetGaplessAdvancedCount(nativeHandle)

            if (gapCount != lastGaplessCount) {
                lastGaplessCount = gapCount
                onStateEvent(
                    "gapless_advanced",
                    mapOf(
                        "positionMs" to posMs,
                        "durationMs" to durMs,
                        "isPlaying" to playing
                    )
                )
            }

            if (completed && !completionNotified) {
                completionNotified = true
                tickerRunning = false
                onStateEvent(
                    "completed",
                    mapOf(
                        "positionMs" to durMs,
                        "durationMs" to durMs,
                        "isPlaying" to false
                    )
                )
                return
            }

            if (playing) {
                onStateEvent(
                    "tick",
                    mapOf(
                        "positionMs" to posMs,
                        "durationMs" to durMs,
                        "isPlaying" to true
                    )
                )
                mainHandler.postDelayed(this, 250L)
            } else {
                tickerRunning = false
            }
        }
    }

    init {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            audioManager.registerAudioDeviceCallback(deviceCallback, mainHandler)
        }
    }

    fun getDspHandleAddress(): Long {
        if (nativeHandle == 0L) return 0L
        return nativeGetDspHandle(nativeHandle)
    }

    private fun openParcelFd(uriOrPath: String): ParcelFileDescriptor? {
        return try {
            if (uriOrPath.startsWith("content://")) {
                context.contentResolver.openFileDescriptor(Uri.parse(uriOrPath), "r")
            } else {
                val cleanPath = if (uriOrPath.startsWith("file://")) {
                    Uri.parse(uriOrPath).path ?: uriOrPath
                } else {
                    uriOrPath
                }
                ParcelFileDescriptor.open(File(cleanPath), ParcelFileDescriptor.MODE_READ_ONLY)
            }
        } catch (_: Throwable) {
            null
        }
    }

    fun openAndPlay(uriOrPath: String, autoPlay: Boolean): Boolean {
        if (nativeHandle == 0L || uriOrPath.isBlank()) return false
        if (autoPlay && !requestAudioFocus()) {
            return false
        }

        val pfd = openParcelFd(uriOrPath) ?: return false
        return try {
            completionNotified = false
            pausedByTransientFocus = false
            val ok = nativeOpenFd(nativeHandle, pfd.fd, pfd.statSize, autoPlay)
            if (ok && autoPlay) {
                startTicker()
            }
            ok
        } catch (_: Throwable) {
            false
        } finally {
            try {
                pfd.close()
            } catch (_: Throwable) {
            }
        }
    }

    fun preloadNext(uriOrPath: String): Boolean {
        if (nativeHandle == 0L) return false
        if (uriOrPath.isBlank()) {
            return nativeQueueNextFd(nativeHandle, -1, 0L)
        }
        val pfd = openParcelFd(uriOrPath) ?: return false
        return try {
            nativeQueueNextFd(nativeHandle, pfd.fd, pfd.statSize)
        } catch (_: Throwable) {
            false
        } finally {
            try {
                pfd.close()
            } catch (_: Throwable) {
            }
        }
    }

    fun crossfadeTo(uriOrPath: String, crossfadeMs: Int): Boolean {
        if (nativeHandle == 0L || uriOrPath.isBlank()) return false
        if (!requestAudioFocus()) return false
        val pfd = openParcelFd(uriOrPath) ?: return false
        return try {
            completionNotified = false
            pausedByTransientFocus = false
            val ok = nativeCrossfadeToFd(nativeHandle, pfd.fd, pfd.statSize, crossfadeMs)
            if (ok) {
                startTicker()
            }
            ok
        } catch (_: Throwable) {
            false
        } finally {
            try {
                pfd.close()
            } catch (_: Throwable) {
            }
        }
    }

    fun setGaplessEnabled(enabled: Boolean) {
        if (nativeHandle != 0L) {
            nativeSetGaplessEnabled(nativeHandle, enabled)
        }
    }

    fun setSleepFadeGain(gain: Float) {
        if (nativeHandle != 0L) {
            nativeSetSleepFadeGain(nativeHandle, gain.coerceIn(0.0f, 1.0f))
        }
    }

    fun play(): Boolean {
        if (nativeHandle == 0L) return false
        if (!requestAudioFocus()) {
            emitStateSnapshot("state")
            return false
        }
        completionNotified = false
        pausedByTransientFocus = false
        val started = nativePlay(nativeHandle)
        if (!started) {
            emitStateSnapshot("state")
            return false
        }
        startTicker()
        emitStateSnapshot("state")
        return true
    }

    fun pause() {
        if (nativeHandle == 0L) return
        pausedByTransientFocus = false
        nativePause(nativeHandle)
        stopTicker()
        emitStateSnapshot("state")
    }

    fun seekTo(positionMs: Long) {
        if (nativeHandle == 0L) return
        completionNotified = false
        nativeSeekTo(nativeHandle, positionMs)
        if (tickerRunning) {
            mainHandler.removeCallbacks(tickerRunnable)
            mainHandler.postDelayed(tickerRunnable, 250L)
        }
        emitStateSnapshot("state")
    }

    fun stop() {
        if (nativeHandle == 0L) return
        pausedByTransientFocus = false
        nativeStop(nativeHandle)
        stopTicker()
        abandonAudioFocus()
        emitStateSnapshot("state")
    }

    fun getPositionMs(): Long =
        if (nativeHandle == 0L) 0L else nativeGetPositionMs(nativeHandle)

    fun getDurationMs(): Long =
        if (nativeHandle == 0L) 0L else nativeGetDurationMs(nativeHandle)

    fun isPlaying(): Boolean =
        nativeHandle != 0L && nativeIsPlaying(nativeHandle)

    fun setPlaybackSpeed(speed: Float) {
        if (nativeHandle != 0L) {
            nativeSetPlaybackSpeed(nativeHandle, speed.coerceIn(0.5f, 2.0f))
        }
    }

    fun setDriftCorrectionRatio(ratio: Float) {
        if (nativeHandle != 0L) {
            nativeSetDriftRatio(nativeHandle, ratio.coerceIn(0.96f, 1.04f))
        }
    }

    fun setHostTapEnabled(enabled: Boolean) {
        if (nativeHandle != 0L) {
            nativeSetHostTapEnabled(nativeHandle, enabled)
        }
    }

    fun setHostSyncDelayMs(delayMs: Int) {
        if (nativeHandle != 0L) {
            nativeSetHostSyncDelayMs(nativeHandle, delayMs.coerceIn(0, 120))
        }
    }

    fun readHostTapPcm16(outPcm: ShortArray, maxFrames: Int, outPosMs: LongArray): Int {
        if (nativeHandle == 0L) return 0
        return nativeReadHostTapPcm16(nativeHandle, outPcm, maxFrames, outPosMs)
    }

    fun enterReceiverMode(autoPlay: Boolean): Boolean {
        if (nativeHandle == 0L) return false
        if (autoPlay) {
            requestAudioFocus()
        }
        stopTicker()
        completionNotified = false
        pausedByTransientFocus = false
        nativeEnterReceiverMode(nativeHandle, autoPlay)
        return true
    }

    fun setReceiverPlaying(playing: Boolean) {
        if (nativeHandle == 0L) return
        if (playing) {
            requestAudioFocus()
            nativePlay(nativeHandle)
        } else {
            nativePause(nativeHandle)
        }
    }

    fun resetReceiverBuffer(positionMs: Long) {
        if (nativeHandle != 0L) {
            nativeResetReceiverBuffer(nativeHandle, positionMs)
        }
    }

    fun pushReceiverPcm16(
        pcm: ShortArray,
        frameCount: Int,
        srcSampleRate: Int,
        positionMs: Long
    ): Int {
        if (nativeHandle == 0L) return 0
        return nativePushReceiverPcm16(nativeHandle, pcm, frameCount, srcSampleRate, positionMs)
    }

    fun exitReceiverMode() {
        if (nativeHandle != 0L) {
            nativeExitReceiverMode(nativeHandle)
        }
    }

    fun getReceiverBufferedMs(): Int =
        if (nativeHandle == 0L) 0 else nativeGetReceiverBufferedMs(nativeHandle)

    fun getStreamOutputBufferMs(): Int =
        if (nativeHandle == 0L) 40 else nativeGetStreamOutputBufferMs(nativeHandle)

    fun setReceiverVolume(gain: Float) {
        if (nativeHandle != 0L) {
            nativeSetReceiverVolume(nativeHandle, gain.coerceIn(0.0f, 1.0f))
        }
    }

    fun setSpeakerChannelMode(mode: Int) {
        if (nativeHandle != 0L) {
            nativeSetSpeakerChannelMode(nativeHandle, mode.coerceIn(0, 2))
        }
    }

    fun setPcmDiagnosticsEnabled(enabled: Boolean) {
        if (nativeHandle != 0L) {
            nativeSetPcmDiagnosticsEnabled(nativeHandle, enabled)
        }
    }

    fun readDiagStage3Pcm16(outPcm: ShortArray, maxFrames: Int): Int {
        if (nativeHandle == 0L) return 0
        return nativeReadDiagStage3Pcm16(nativeHandle, outPcm, maxFrames)
    }

    fun getPipelineTelemetry(): Map<String, Long> {
        if (nativeHandle == 0L) return emptyMap()
        val arr = LongArray(12)
        nativeReadPipelineTelemetry(nativeHandle, arr)
        return mapOf(
            "xruns" to arr[0],
            "hostTapDrops" to arr[1],
            "recvUnderruns" to arr[2],
            "callbackCount" to arr[3],
            "avgCallbackUs" to arr[4],
            "maxCallbackUs" to arr[5],
            "deadlineMisses" to arr[6],
            "recvRingMinMs" to arr[7],
            "recvRingMaxMs" to arr[8],
            "sampleRate" to arr[9],
            "framesPerBurst" to arr[10],
            "bufferSizeFrames" to arr[11]
        )
    }

    fun getSampleRate(): Int =
        if (nativeHandle == 0L) 48000 else nativeGetSampleRate(nativeHandle)

    fun getEngineDiagnostics(): Map<String, Any?> {
        val sr = if (nativeHandle == 0L) 48000 else nativeGetSampleRate(nativeHandle)
        val burst = if (nativeHandle == 0L) 192 else nativeGetFramesPerBurst(nativeHandle)
        val xruns = if (nativeHandle == 0L) 0 else nativeGetXRunCount(nativeHandle)
        return mapOf(
            "sampleRate" to sr,
            "framesPerBurst" to burst,
            "xrunCount" to xruns,
            "estimatedLatencyMs" to (burst * 2.0 * 1000.0 / sr.coerceAtLeast(8000)),
            "route" to currentAudioRouteInfo()
        )
    }

    fun currentAudioRouteInfo(): Map<String, Any?> {
        val devices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        var routeType = "mobile_speaker"
        var deviceName = "Mobile Speaker"
        var sampleRates = listOf(48000)

        val priority = listOf(
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
            AudioDeviceInfo.TYPE_AUX_LINE,
            AudioDeviceInfo.TYPE_HDMI,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_LINE_DIGITAL,
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        )

        var bestDevice: AudioDeviceInfo? = null
        for (pType in priority) {
            bestDevice = devices.firstOrNull { it.type == pType }
            if (bestDevice != null) break
        }

        if (bestDevice != null) {
            deviceName = bestDevice.productName?.toString()?.takeIf { it.isNotBlank() }
                ?: "Audio Output"
            sampleRates = bestDevice.sampleRates.takeIf { it.isNotEmpty() }?.toList()
                ?: listOf(48000)
            routeType = when (bestDevice.type) {
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_BLE_SPEAKER -> "bluetooth"
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_USB_HEADSET,
                AudioDeviceInfo.TYPE_USB_DEVICE -> "wired_headphones"
                AudioDeviceInfo.TYPE_AUX_LINE,
                AudioDeviceInfo.TYPE_HDMI,
                AudioDeviceInfo.TYPE_LINE_ANALOG,
                AudioDeviceInfo.TYPE_LINE_DIGITAL -> "external_speaker"
                else -> "mobile_speaker"
            }
        }

        return mapOf(
            "routeType" to routeType,
            "deviceName" to deviceName,
            "supportedSampleRates" to sampleRates
        )
    }

    private fun onRouteUpdated() {
        onStateEvent("route_changed", currentAudioRouteInfo())
    }

    private fun emitStateSnapshot(event: String) {
        if (nativeHandle == 0L) return
        onStateEvent(
            event,
            mapOf(
                "positionMs" to nativeGetPositionMs(nativeHandle),
                "durationMs" to nativeGetDurationMs(nativeHandle),
                "isPlaying" to nativeIsPlaying(nativeHandle)
            )
        )
    }

    private fun startTicker() {
        if (!tickerRunning) {
            tickerRunning = true
            mainHandler.removeCallbacks(tickerRunnable)
            mainHandler.postDelayed(tickerRunnable, 120L)
        }
    }

    private fun stopTicker() {
        tickerRunning = false
        mainHandler.removeCallbacks(tickerRunnable)
    }

    private fun requestAudioFocus(): Boolean {
        if (hasAudioFocus) return true
        val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(focusChangeListener, mainHandler)
                .build()
            focusRequest = req
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
        hasAudioFocus = (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        return hasAudioFocus
    }

    private fun abandonAudioFocus() {
        hasAudioFocus = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusChangeListener)
        }
    }

    fun destroy() {
        stopTicker()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            audioManager.unregisterAudioDeviceCallback(deviceCallback)
        }
        abandonAudioFocus()
        if (nativeHandle != 0L) {
            nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
    }

    private external fun nativeCreate(): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativeGetDspHandle(handle: Long): Long
    private external fun nativeOpenFd(handle: Long, fd: Int, lengthBytes: Long, autoPlay: Boolean): Boolean
    private external fun nativePlay(handle: Long): Boolean
    private external fun nativePause(handle: Long)
    private external fun nativeSeekTo(handle: Long, positionMs: Long)
    private external fun nativeStop(handle: Long)
    private external fun nativeSetDucking(handle: Long, ducked: Boolean)
    private external fun nativeRequestStreamRestart(handle: Long)
    private external fun nativeGetPositionMs(handle: Long): Long
    private external fun nativeGetDurationMs(handle: Long): Long
    private external fun nativeIsPlaying(handle: Long): Boolean
    private external fun nativeIsCompleted(handle: Long): Boolean
    private external fun nativeGetSampleRate(handle: Long): Int
    private external fun nativeGetFramesPerBurst(handle: Long): Int
    private external fun nativeGetXRunCount(handle: Long): Int
    private external fun nativeSetPlaybackSpeed(handle: Long, speed: Float)
    private external fun nativeSetDriftRatio(handle: Long, ratio: Float)
    private external fun nativeSetHostTapEnabled(handle: Long, enabled: Boolean)
    private external fun nativeSetHostSyncDelayMs(handle: Long, delayMs: Int)
    private external fun nativeReadHostTapPcm16(
        handle: Long,
        outPcm: ShortArray,
        maxFrames: Int,
        outPosMs: LongArray
    ): Int
    private external fun nativeEnterReceiverMode(handle: Long, autoPlay: Boolean)
    private external fun nativeResetReceiverBuffer(handle: Long, positionMs: Long)
    private external fun nativePushReceiverPcm16(
        handle: Long,
        pcm: ShortArray,
        frameCount: Int,
        srcSampleRate: Int,
        positionMs: Long
    ): Int
    private external fun nativeExitReceiverMode(handle: Long)
    private external fun nativeGetReceiverBufferedMs(handle: Long): Int
    private external fun nativeGetStreamOutputBufferMs(handle: Long): Int
    private external fun nativeSetReceiverVolume(handle: Long, gain: Float)
    private external fun nativeSetSpeakerChannelMode(handle: Long, mode: Int)
    private external fun nativeSetGaplessEnabled(handle: Long, enabled: Boolean)
    private external fun nativeSetSleepFadeGain(handle: Long, gain: Float)
    private external fun nativeQueueNextFd(handle: Long, fd: Int, lengthBytes: Long): Boolean
    private external fun nativeCrossfadeToFd(
        handle: Long,
        fd: Int,
        lengthBytes: Long,
        crossfadeMs: Int
    ): Boolean
    private external fun nativeGetGaplessAdvancedCount(handle: Long): Int
    private external fun nativeSetPcmDiagnosticsEnabled(handle: Long, enabled: Boolean)
    private external fun nativeReadDiagStage3Pcm16(
        handle: Long,
        outPcm: ShortArray,
        maxFrames: Int
    ): Int
    private external fun nativeReadPipelineTelemetry(handle: Long, out12: LongArray)
}
