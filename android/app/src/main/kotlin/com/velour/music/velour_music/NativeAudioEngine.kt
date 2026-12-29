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

    fun openAndPlay(uriOrPath: String, autoPlay: Boolean): Boolean {
        if (nativeHandle == 0L || uriOrPath.isBlank()) return false
        if (autoPlay && !requestAudioFocus()) {
            return false
        }

        var pfd: ParcelFileDescriptor? = null
        return try {
            pfd = if (uriOrPath.startsWith("content://")) {
                context.contentResolver.openFileDescriptor(Uri.parse(uriOrPath), "r")
            } else {
                val cleanPath = if (uriOrPath.startsWith("file://")) {
                    Uri.parse(uriOrPath).path ?: uriOrPath
                } else {
                    uriOrPath
                }
                ParcelFileDescriptor.open(File(cleanPath), ParcelFileDescriptor.MODE_READ_ONLY)
            }

            if (pfd == null) {
                false
            } else {
                completionNotified = false
                pausedByTransientFocus = false
                val ok = nativeOpenFd(nativeHandle, pfd.fd, pfd.statSize, autoPlay)
                if (ok && autoPlay) {
                    startTicker()
                }
                ok
            }
        } catch (_: Throwable) {
            false
        } finally {
            try {
                pfd?.close()
            } catch (_: Throwable) {
            }
        }
    }

    fun play() {
        if (nativeHandle == 0L) return
        if (!requestAudioFocus()) return
        completionNotified = false
        pausedByTransientFocus = false
        nativePlay(nativeHandle)
        startTicker()
        emitStateSnapshot("state")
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
    private external fun nativePlay(handle: Long)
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
}
