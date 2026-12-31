package com.velour.music.velour_music

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val PLAYBACK_CHANNEL = "com.velour.music/background_playback"
        private const val LOCAL_AUDIO_CHANNEL = "com.velour.music/local_audio"
        private const val DSP_PLAYER_CHANNEL = "com.velour.music/dsp_player"
        private const val GLOBAL_EQ_CHANNEL = "com.velour.music/global_eq"
        private const val AUDIO_SYNC_CHANNEL = "com.velour.music/audio_sync"
        private const val REQ_POST_NOTIFICATIONS = 9001
        private const val REQ_AUDIO_PERMISSION = 9002
        private const val REQ_SYNC_PERMISSIONS = 9003
    }

    private var playbackChannel: MethodChannel? = null
    private var dspPlayerChannel: MethodChannel? = null
    private var globalEqChannel: MethodChannel? = null
    private var audioSyncChannel: MethodChannel? = null
    private var nativeAudioEngine: NativeAudioEngine? = null
    private var multiDeviceSyncManager: MultiDeviceSyncManager? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingSyncPermissionResult: MethodChannel.Result? = null
    private var notificationRequested = false
    private val scannerExecutor = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(MusicForegroundService.EXTRA_OPEN_NOW_PLAYING, false)) {
            playbackChannel?.invokeMethod("onMediaCommand", "open_now_playing")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Foreground media notification & lock-screen controls channel
        val bgChannel = MethodChannel(messenger, PLAYBACK_CHANNEL)
        playbackChannel = bgChannel

        MusicForegroundService.commandListener = { command ->
            runOnUiThread {
                bgChannel.invokeMethod("onMediaCommand", command)
            }
        }

        bgChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updatePlaybackState" -> {
                    requestNotificationPermissionIfNeeded()
                    val title = call.argument<String>("title") ?: "DesiBeats"
                    val artist = call.argument<String>("artist") ?: "Local Music"
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val durationMs = (call.argument<Number>("durationMs") ?: 0).toLong()
                    val positionMs = (call.argument<Number>("positionMs") ?: 0).toLong()

                    val intent = Intent(this, MusicForegroundService::class.java).apply {
                        action = MusicForegroundService.ACTION_UPDATE
                        putExtra(MusicForegroundService.EXTRA_TITLE, title)
                        putExtra(MusicForegroundService.EXTRA_ARTIST, artist)
                        putExtra(MusicForegroundService.EXTRA_IS_PLAYING, isPlaying)
                        putExtra(MusicForegroundService.EXTRA_DURATION_MS, durationMs)
                        putExtra(MusicForegroundService.EXTRA_POSITION_MS, positionMs)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "stopService" -> {
                    val intent = Intent(this, MusicForegroundService::class.java).apply {
                        action = MusicForegroundService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Local device MediaStore audio scanner & permission channel
        val audioChannel = MethodChannel(messenger, LOCAL_AUDIO_CHANNEL)
        audioChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasAudioPermission())
                "requestPermission" -> {
                    if (hasAudioPermission()) {
                        result.success(true)
                    } else {
                        pendingPermissionResult?.error("CANCELLED", "Superseded", null)
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(requiredAudioPermission()),
                            REQ_AUDIO_PERMISSION
                        )
                    }
                }
                "openAppSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)
                    )
                    startActivity(intent)
                    result.success(null)
                }
                "scanAudioFiles" -> {
                    val minDurationMs = (call.argument<Number>("minDurationMs") ?: 5000).toLong()
                    scannerExecutor.execute {
                        try {
                            val tracks = LocalAudioScanner.scan(applicationContext, minDurationMs)
                            runOnUiThread { result.success(tracks) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("SCAN_ERROR", e.message ?: "Failed to scan local audio", null)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Native C++ DSP Audio Engine & Low-Latency AAudio Playback Channel
        val dspChannel = MethodChannel(messenger, DSP_PLAYER_CHANNEL)
        dspPlayerChannel = dspChannel
        nativeAudioEngine?.destroy()
        val engine = NativeAudioEngine(applicationContext) { event, payload ->
            runOnUiThread {
                dspPlayerChannel?.invokeMethod(
                    "onNativeEvent",
                    mapOf("event" to event, "data" to payload)
                )
            }
        }
        nativeAudioEngine = engine

        dspChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getDspEngineHandle" -> result.success(engine.getDspHandleAddress())
                "openAndPlay" -> {
                    val uri = call.argument<String>("uri") ?: ""
                    val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                    result.success(engine.openAndPlay(uri, autoPlay))
                }
                "play" -> {
                    engine.play()
                    result.success(null)
                }
                "pause" -> {
                    engine.pause()
                    result.success(null)
                }
                "seekTo" -> {
                    val posMs = (call.argument<Number>("positionMs") ?: 0).toLong()
                    engine.seekTo(posMs)
                    result.success(null)
                }
                "setPlaybackSpeed" -> {
                    val speed = (call.argument<Number>("speed") ?: 1.0).toFloat()
                    engine.setPlaybackSpeed(speed)
                    result.success(null)
                }
                "setGaplessEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    engine.setGaplessEnabled(enabled)
                    result.success(null)
                }
                "setSleepFadeGain" -> {
                    val gain = (call.argument<Number>("gain") ?: 1.0).toFloat()
                    engine.setSleepFadeGain(gain)
                    result.success(null)
                }
                "preloadNext" -> {
                    val uri = call.argument<String>("uri") ?: ""
                    result.success(engine.preloadNext(uri))
                }
                "crossfadeTo" -> {
                    val uri = call.argument<String>("uri") ?: ""
                    val crossfadeMs = (call.argument<Number>("crossfadeMs") ?: 0).toInt()
                    result.success(engine.crossfadeTo(uri, crossfadeMs))
                }
                "stop" -> {
                    engine.stop()
                    result.success(null)
                }
                "getPositionMs" -> result.success(engine.getPositionMs())
                "getDurationMs" -> result.success(engine.getDurationMs())
                "isPlaying" -> result.success(engine.isPlaying())
                "getAudioRouteInfo" -> result.success(engine.currentAudioRouteInfo())
                "getEngineDiagnostics" -> result.success(engine.getEngineDiagnostics())
                else -> result.notImplemented()
            }
        }

        // System-Wide Global Equalizer (External Application Audio Session Control)
        val globalChannel = MethodChannel(messenger, GLOBAL_EQ_CHANNEL)
        globalEqChannel = globalChannel
        GlobalEqualizerCoordinator.stateListener = { stateMap ->
            runOnUiThread {
                globalEqChannel?.invokeMethod("onGlobalEqStateChanged", stateMap)
            }
        }
        globalChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val mixFallback = call.argument<Boolean>("globalMixFallback") ?: false
                    if (enabled) {
                        requestNotificationPermissionIfNeeded()
                        GlobalEqualizerCoordinator.start(applicationContext, mixFallback)
                    } else {
                        GlobalEqualizerCoordinator.stop(applicationContext)
                    }
                    result.success(GlobalEqualizerCoordinator.statusMap())
                }
                "setGlobalMixFallback" -> {
                    val mixFallback = call.argument<Boolean>("enabled") ?: false
                    GlobalEqualizerCoordinator.setGlobalMixFallback(applicationContext, mixFallback)
                    result.success(GlobalEqualizerCoordinator.statusMap())
                }
                "updateParameters" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args != null) {
                        @Suppress("UNCHECKED_CAST")
                        val params = GlobalEqParameters.fromMap(args as Map<String, Any?>)
                        GlobalEqualizerCoordinator.updateParameters(params)
                    }
                    result.success(null)
                }
                "getStatus" -> result.success(GlobalEqualizerCoordinator.statusMap())
                else -> result.notImplemented()
            }
        }

        // Local Multi-Device Audio Sync Channel (Wi-Fi Direct + UDP Audio + TCP Control)
        val syncChannel = MethodChannel(messenger, AUDIO_SYNC_CHANNEL)
        audioSyncChannel = syncChannel
        multiDeviceSyncManager?.destroy()
        val syncMgr = MultiDeviceSyncManager(applicationContext, engine) { event, payload ->
            runOnUiThread {
                audioSyncChannel?.invokeMethod(
                    "onSyncEvent",
                    mapOf("event" to event, "data" to payload)
                )
            }
        }
        multiDeviceSyncManager = syncMgr

        syncChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermissions" -> result.success(syncMgr.hasSyncPermissions())
                "isWifiEnabled" -> result.success(syncMgr.isWifiEnabled())
                "ensureSyncEnvironment" -> {
                    val forHost = call.argument<Boolean>("forHost") ?: false
                    result.success(syncMgr.ensureWifiAndLocationReady(this, forHost))
                }
                "openWifiSettings" -> result.success(syncMgr.openWifiSettings(this))
                "requestPermissions" -> {
                    if (syncMgr.hasSyncPermissions()) {
                        result.success(true)
                    } else {
                        pendingSyncPermissionResult?.error("CANCELLED", "Superseded", null)
                        pendingSyncPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            syncMgr.requiredPermissions(),
                            REQ_SYNC_PERMISSIONS
                        )
                    }
                }
                "startHostSession" -> {
                    val sessionId = call.argument<String>("sessionId") ?: ""
                    val deviceName = call.argument<String>("deviceName") ?: (Build.MODEL ?: "Host")
                    result.success(syncMgr.startHostSession(sessionId, deviceName))
                }
                "startHotspotHostSession" -> {
                    val sessionId = call.argument<String>("sessionId") ?: ""
                    val deviceName = call.argument<String>("deviceName") ?: (Build.MODEL ?: "Host")
                    result.success(syncMgr.startHotspotHostSession(this, sessionId, deviceName))
                }
                "startReceiverStandby" -> {
                    val deviceName = call.argument<String>("deviceName") ?: (Build.MODEL ?: "Receiver")
                    result.success(syncMgr.startReceiverStandby(deviceName))
                }
                "discoverPeers" -> {
                    result.success(syncMgr.discoverPeersAndServices())
                }
                "sendConnectionRequest" -> {
                    val deviceId = call.argument<String>("deviceId") ?: ""
                    val asHostInvite = call.argument<Boolean>("asHostInvite") ?: true
                    result.success(syncMgr.sendConnectionRequestToPeer(deviceId, asHostInvite))
                }
                "respondToRequest" -> {
                    val reqId = call.argument<String>("requestId") ?: ""
                    val accept = call.argument<Boolean>("accept") ?: false
                    syncMgr.respondToConnectionRequest(reqId, accept)
                    result.success(null)
                }
                "removeReceiver" -> {
                    val deviceId = call.argument<String>("deviceId") ?: ""
                    syncMgr.removeReceiver(deviceId)
                    result.success(null)
                }
                "broadcastCommand" -> {
                    @Suppress("UNCHECKED_CAST")
                    val cmd = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    syncMgr.broadcastHostPlaybackCommand(cmd)
                    result.success(null)
                }
                "stopSession" -> {
                    val notifyRemote = call.argument<Boolean>("notifyRemote") ?: true
                    syncMgr.stopAllSessions(notifyRemote)
                    result.success(null)
                }
                "setReceiverVolume" -> {
                    val gain = (call.argument<Number>("gain") ?: 1.0).toFloat()
                    syncMgr.setLocalReceiverVolume(gain)
                    result.success(null)
                }
                "setSpeakerChannelMode" -> {
                    val mode = (call.argument<Number>("mode") ?: 0).toInt()
                    syncMgr.setSpeakerChannelMode(mode)
                    result.success(null)
                }
                "setSyncOffsetMs" -> {
                    val offsetMs = (call.argument<Number>("offsetMs") ?: 0).toInt()
                    syncMgr.setSyncOffsetMs(offsetMs)
                    result.success(null)
                }
                "sendPartyMessage" -> {
                    @Suppress("UNCHECKED_CAST")
                    val msg = (call.argument<Map<String, Any?>>("message")) ?: emptyMap()
                    val targetDeviceId = call.argument<String>("targetDeviceId")
                    syncMgr.sendPartyMessage(msg, targetDeviceId)
                    result.success(null)
                }
                "setPendingJoinCredentials" -> {
                    val pinHash = call.argument<String>("pinHash")
                    val qrToken = call.argument<String>("qrToken")
                    syncMgr.setPendingJoinCredentials(pinHash, qrToken)
                    result.success(null)
                }
                "triggerResync" -> {
                    syncMgr.triggerResyncSnapshot()
                    result.success(null)
                }
                "setAppBackgrounded" -> {
                    val inBg = call.argument<Boolean>("inBackground") ?: false
                    syncMgr.setAppInBackground(inBg)
                    result.success(null)
                }
                "startPcmDiagnostics" -> {
                    val sec = (call.argument<Number>("durationSeconds") ?: 8).toInt()
                    result.success(syncMgr.startPcmDiagnostics(sec))
                }
                "stopPcmDiagnostics" -> {
                    result.success(syncMgr.stopPcmDiagnostics())
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requiredAudioPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    private fun hasAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            requiredAudioPermission()
        ) == PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_AUDIO_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        } else if (requestCode == REQ_SYNC_PERMISSIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingSyncPermissionResult?.success(granted)
            pendingSyncPermissionResult = null
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (notificationRequested) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                notificationRequested = true
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_POST_NOTIFICATIONS
                )
            }
        }
    }

    override fun onDestroy() {
        MusicForegroundService.commandListener = null
        GlobalEqualizerCoordinator.stateListener = null
        multiDeviceSyncManager?.destroy()
        multiDeviceSyncManager = null
        nativeAudioEngine?.destroy()
        nativeAudioEngine = null
        scannerExecutor.shutdownNow()
        super.onDestroy()
    }
}
