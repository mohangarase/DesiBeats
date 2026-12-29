package com.velour.music.velour_music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.concurrent.ConcurrentHashMap

data class GlobalEqParameters(
    val globalBypass: Boolean = false,
    val inputGainDb: Float = 0f,
    val preampDb: Float = 0f,
    val iso31CompositeGainsDb: FloatArray = FloatArray(31) { 0f },
    val bassEnabled: Boolean = false,
    val bassStrength01: Float = 0f,
    val vocalTrebleBoostDb: Float = 0f,
    val multibandEnabled: Boolean = false,
    val mbLowMidHz: Float = 220f,
    val mbMidHighHz: Float = 3200f,
    val mbLowThresholdDb: Float = -16f,
    val mbLowRatio: Float = 3.0f,
    val mbLowAttackMs: Float = 15f,
    val mbLowReleaseMs: Float = 140f,
    val mbLowKneeDb: Float = 4f,
    val mbLowMakeupDb: Float = 0f,
    val mbMidThresholdDb: Float = -18f,
    val mbMidRatio: Float = 2.5f,
    val mbMidAttackMs: Float = 10f,
    val mbMidReleaseMs: Float = 120f,
    val mbMidKneeDb: Float = 4f,
    val mbMidMakeupDb: Float = 0f,
    val mbHighThresholdDb: Float = -20f,
    val mbHighRatio: Float = 2.5f,
    val mbHighAttackMs: Float = 6f,
    val mbHighReleaseMs: Float = 90f,
    val mbHighKneeDb: Float = 4f,
    val mbHighMakeupDb: Float = 0f,
    val limiterEnabled: Boolean = true,
    val limiterCeilingDb: Float = -0.3f,
    val limiterAttackMs: Float = 0.8f,
    val limiterReleaseMs: Float = 80f,
    val loudnessEnabled: Boolean = false,
    val stereoEnabled: Boolean = false,
    val stereoWidth: Float = 1.0f,
) {
    companion object {
        fun fromMap(map: Map<String, Any?>): GlobalEqParameters {
            val raw31 = (map["iso31CompositeGainsDb"] as? List<*>)
            val gains = FloatArray(31) { idx ->
                val v = (raw31?.getOrNull(idx) as? Number)?.toFloat() ?: 0f
                v.coerceIn(-24f, 24f)
            }
            return GlobalEqParameters(
                globalBypass = map["globalBypass"] as? Boolean ?: false,
                inputGainDb = (map["inputGainDb"] as? Number)?.toFloat() ?: 0f,
                preampDb = (map["preampDb"] as? Number)?.toFloat() ?: 0f,
                iso31CompositeGainsDb = gains,
                bassEnabled = map["bassEnabled"] as? Boolean ?: false,
                bassStrength01 = ((map["bassStrength01"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f),
                vocalTrebleBoostDb = (map["vocalTrebleBoostDb"] as? Number)?.toFloat() ?: 0f,
                multibandEnabled = map["multibandEnabled"] as? Boolean ?: false,
                mbLowMidHz = (map["mbLowMidHz"] as? Number)?.toFloat() ?: 220f,
                mbMidHighHz = (map["mbMidHighHz"] as? Number)?.toFloat() ?: 3200f,
                mbLowThresholdDb = (map["mbLowThresholdDb"] as? Number)?.toFloat() ?: -16f,
                mbLowRatio = (map["mbLowRatio"] as? Number)?.toFloat() ?: 3.0f,
                mbLowAttackMs = (map["mbLowAttackMs"] as? Number)?.toFloat() ?: 15f,
                mbLowReleaseMs = (map["mbLowReleaseMs"] as? Number)?.toFloat() ?: 140f,
                mbLowKneeDb = (map["mbLowKneeDb"] as? Number)?.toFloat() ?: 4f,
                mbLowMakeupDb = (map["mbLowMakeupDb"] as? Number)?.toFloat() ?: 0f,
                mbMidThresholdDb = (map["mbMidThresholdDb"] as? Number)?.toFloat() ?: -18f,
                mbMidRatio = (map["mbMidRatio"] as? Number)?.toFloat() ?: 2.5f,
                mbMidAttackMs = (map["mbMidAttackMs"] as? Number)?.toFloat() ?: 10f,
                mbMidReleaseMs = (map["mbMidReleaseMs"] as? Number)?.toFloat() ?: 120f,
                mbMidKneeDb = (map["mbMidKneeDb"] as? Number)?.toFloat() ?: 4f,
                mbMidMakeupDb = (map["mbMidMakeupDb"] as? Number)?.toFloat() ?: 0f,
                mbHighThresholdDb = (map["mbHighThresholdDb"] as? Number)?.toFloat() ?: -20f,
                mbHighRatio = (map["mbHighRatio"] as? Number)?.toFloat() ?: 2.5f,
                mbHighAttackMs = (map["mbHighAttackMs"] as? Number)?.toFloat() ?: 6f,
                mbHighReleaseMs = (map["mbHighReleaseMs"] as? Number)?.toFloat() ?: 90f,
                mbHighKneeDb = (map["mbHighKneeDb"] as? Number)?.toFloat() ?: 4f,
                mbHighMakeupDb = (map["mbHighMakeupDb"] as? Number)?.toFloat() ?: 0f,
                limiterEnabled = map["limiterEnabled"] as? Boolean ?: true,
                limiterCeilingDb = (map["limiterCeilingDb"] as? Number)?.toFloat() ?: -0.3f,
                limiterAttackMs = (map["limiterAttackMs"] as? Number)?.toFloat() ?: 0.8f,
                limiterReleaseMs = (map["limiterReleaseMs"] as? Number)?.toFloat() ?: 80f,
                loudnessEnabled = map["loudnessEnabled"] as? Boolean ?: false,
                stereoEnabled = map["stereoEnabled"] as? Boolean ?: false,
                stereoWidth = (map["stereoWidth"] as? Number)?.toFloat() ?: 1.0f,
            )
        }
    }
}

object GlobalEqualizerCoordinator {
    private const val TAG = "DesiBeatsGlobalEQ"
    private val ISO_31_FREQS = floatArrayOf(
        20f, 25f, 31.5f, 40f, 50f, 63f, 80f, 100f,
        125f, 160f, 200f, 250f, 315f, 400f, 500f, 630f,
        800f, 1000f, 1250f, 1600f, 2000f, 2500f, 3150f, 4000f,
        5000f, 6300f, 8000f, 10000f, 12500f, 16000f, 20000f
    )

    private data class SessionFxHolder(
        val sessionId: Int,
        val packageName: String,
        val appLabel: String,
        var backendName: String,
        var dynamicsProcessing: DynamicsProcessing? = null,
        var legacyEqualizer: Equalizer? = null,
        var bassBoost: BassBoost? = null,
        var virtualizer: Virtualizer? = null,
        var loudnessEnhancer: LoudnessEnhancer? = null,
        var active: Boolean = true,
        var errorNote: String? = null,
    ) {
        fun release() {
            try { dynamicsProcessing?.release() } catch (_: Throwable) {}
            try { legacyEqualizer?.release() } catch (_: Throwable) {}
            try { bassBoost?.release() } catch (_: Throwable) {}
            try { virtualizer?.release() } catch (_: Throwable) {}
            try { loudnessEnhancer?.release() } catch (_: Throwable) {}
            dynamicsProcessing = null
            legacyEqualizer = null
            bassBoost = null
            virtualizer = null
            loudnessEnhancer = null
        }
    }

    private val sessions = ConcurrentHashMap<Int, SessionFxHolder>()

    @Volatile
    var isEnabled: Boolean = false
        private set

    @Volatile
    var globalMixFallbackEnabled: Boolean = false
        private set

    @Volatile
    var currentParams: GlobalEqParameters = GlobalEqParameters()
        private set

    @Volatile
    var lastStatusMessage: String = "System-wide equalizer is OFF"
        private set

    @Volatile
    var stateListener: ((Map<String, Any?>) -> Unit)? = null

    fun start(context: Context, enableMixFallback: Boolean) {
        isEnabled = true
        globalMixFallbackEnabled = enableMixFallback
        val intent = Intent(context, GlobalEqualizerService::class.java).apply {
            action = GlobalEqualizerService.ACTION_START
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
        if (enableMixFallback) {
            attachSession(context, 0, "android.media.global_mix")
        }
        lastStatusMessage = if (sessions.isEmpty()) {
            "Listening for external audio apps (Spotify, YouTube, etc.)"
        } else {
            "Processing ${sessions.size} external audio session(s)"
        }
        emitState()
    }

    fun stop(context: Context) {
        isEnabled = false
        releaseAllSessions()
        val intent = Intent(context, GlobalEqualizerService::class.java).apply {
            action = GlobalEqualizerService.ACTION_STOP
        }
        context.startService(intent)
        lastStatusMessage = "System-wide equalizer is OFF"
        emitState()
    }

    fun markStoppedByUserAction() {
        isEnabled = false
        releaseAllSessions()
        lastStatusMessage = "System-wide equalizer is OFF"
        emitState()
    }

    fun setGlobalMixFallback(context: Context, enabled: Boolean) {
        globalMixFallbackEnabled = enabled
        if (!isEnabled) {
            emitState()
            return
        }
        if (enabled) {
            attachSession(context, 0, "android.media.global_mix")
        } else {
            detachSession(0)
        }
        emitState()
    }

    fun updateParameters(params: GlobalEqParameters) {
        currentParams = params
        if (!isEnabled) return
        for (holder in sessions.values) {
            applyParamsToHolder(holder, params)
        }
    }

    fun attachSession(context: Context, sessionId: Int, packageName: String) {
        if (!isEnabled || sessionId < 0) return
        // Never double-process our own internal C++17 AAudio player!
        if (sessionId != 0 && packageName == context.packageName) {
            return
        }

        sessions[sessionId]?.let { existing ->
            applyParamsToHolder(existing, currentParams)
            emitState()
            return
        }

        val label = resolveAppLabel(context, packageName, sessionId)
        val holder = SessionFxHolder(
            sessionId = sessionId,
            packageName = packageName,
            appLabel = label,
            backendName = "Initializing...",
        )

        var attached = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val cfg = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    true, 31,
                    true, 3,
                    false, 0,
                    true
                ).build()
                val dp = DynamicsProcessing(100, sessionId, cfg)
                dp.enabled = !currentParams.globalBypass
                holder.dynamicsProcessing = dp
                holder.backendName = "DynamicsProcessing (31-Band + MBC + Limiter)"
                holder.active = true
                attached = true
            } catch (t: Throwable) {
                Log.w(TAG, "DynamicsProcessing failed on session $sessionId ($packageName): ${t.message}")
                holder.errorNote = "DP unavailable (${t.javaClass.simpleName}), using legacy AudioEffect"
            }
        }

        if (!attached) {
            try {
                val eq = Equalizer(100, sessionId).apply { enabled = !currentParams.globalBypass }
                holder.legacyEqualizer = eq
                holder.backendName = "System Equalizer (${eq.numberOfBands}-Band)"
                holder.active = true
                try {
                    holder.bassBoost = BassBoost(100, sessionId).apply {
                        enabled = !currentParams.globalBypass && currentParams.bassEnabled
                    }
                } catch (_: Throwable) {}
                try {
                    holder.virtualizer = Virtualizer(100, sessionId).apply {
                        enabled = !currentParams.globalBypass && currentParams.stereoEnabled
                    }
                } catch (_: Throwable) {}
                try {
                    holder.loudnessEnhancer = LoudnessEnhancer(sessionId).apply {
                        enabled = !currentParams.globalBypass && currentParams.loudnessEnabled
                    }
                } catch (_: Throwable) {}
                attached = true
            } catch (t: Throwable) {
                Log.w(TAG, "Legacy Equalizer attach failed on session $sessionId: ${t.message}")
                holder.backendName = "Rejected by device AudioFlinger"
                holder.active = false
                holder.errorNote = t.message ?: "Unsupported session"
                holder.release()
            }
        }

        if (attached) {
            sessions[sessionId] = holder
            applyParamsToHolder(holder, currentParams)
            lastStatusMessage = "Active on ${sessions.size} external app session(s)"
        } else if (sessionId == 0) {
            lastStatusMessage = "Global Mix (Session 0) blocked on this OS build; listening for app sessions"
        }
        emitState()
    }

    fun detachSession(sessionId: Int) {
        val removed = sessions.remove(sessionId) ?: return
        removed.release()
        if (isEnabled) {
            lastStatusMessage = if (sessions.isEmpty()) {
                "Listening for external audio apps (Spotify, YouTube, etc.)"
            } else {
                "Active on ${sessions.size} external app session(s)"
            }
        }
        emitState()
    }

    fun releaseAllSessions() {
        for (holder in sessions.values) {
            holder.release()
        }
        sessions.clear()
    }

    fun statusMap(): Map<String, Any?> {
        val sessionList = sessions.values.map { h ->
            mapOf(
                "sessionId" to h.sessionId,
                "packageName" to h.packageName,
                "appLabel" to h.appLabel,
                "backendName" to h.backendName,
                "active" to h.active,
                "errorNote" to h.errorNote,
            )
        }
        val backend = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            "Android DynamicsProcessing (31-Band + MBC + Limiter)"
        } else {
            "Android AudioEffect (Equalizer + BassBoost + Virtualizer)"
        }
        return mapOf(
            "supported" to true,
            "enabled" to isEnabled,
            "globalMixFallback" to globalMixFallbackEnabled,
            "backendName" to backend,
            "statusMessage" to lastStatusMessage,
            "sessions" to sessionList,
        )
    }

    fun emitState() {
        stateListener?.invoke(statusMap())
    }

    private fun applyParamsToHolder(holder: SessionFxHolder, p: GlobalEqParameters) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            holder.dynamicsProcessing?.let { dp ->
                try {
                    dp.enabled = !p.globalBypass
                    if (p.globalBypass) return

                    dp.setInputGainAllChannelsTo((p.inputGainDb + p.preampDb).coerceIn(-24f, 18f))

                    // Apply 31-band composite curve derived from DesiBeats C++ engine + bass/vocal extensions
                    val preEq = DynamicsProcessing.Eq(true, true, 31)
                    for (i in 0 until 31) {
                        val f = ISO_31_FREQS[i]
                        var gain = p.iso31CompositeGainsDb[i]
                        if (p.bassEnabled && f <= 125f) {
                            val weight = 1f - (f / 140f).coerceIn(0f, 1f)
                            gain += p.bassStrength01 * 7.5f * weight
                        }
                        if (p.vocalTrebleBoostDb != 0f && f in 1800f..14000f) {
                            gain += p.vocalTrebleBoostDb
                        }
                        val band = DynamicsProcessing.EqBand(true, f, gain.coerceIn(-24f, 24f))
                        preEq.setBand(i, band)
                    }
                    dp.setPreEqAllChannelsTo(preEq)

                    val mbc = DynamicsProcessing.Mbc(true, p.multibandEnabled, 3)
                    if (p.multibandEnabled) {
                        mbc.setBand(
                            0,
                            DynamicsProcessing.MbcBand(
                                true,
                                p.mbLowMidHz,
                                p.mbLowAttackMs.coerceAtLeast(1f),
                                p.mbLowReleaseMs.coerceAtLeast(5f),
                                p.mbLowRatio.coerceAtLeast(1f),
                                p.mbLowThresholdDb,
                                p.mbLowKneeDb,
                                0f,
                                1f,
                                0f,
                                p.mbLowMakeupDb
                            )
                        )
                        mbc.setBand(
                            1,
                            DynamicsProcessing.MbcBand(
                                true,
                                p.mbMidHighHz,
                                p.mbMidAttackMs.coerceAtLeast(1f),
                                p.mbMidReleaseMs.coerceAtLeast(5f),
                                p.mbMidRatio.coerceAtLeast(1f),
                                p.mbMidThresholdDb,
                                p.mbMidKneeDb,
                                0f,
                                1f,
                                0f,
                                p.mbMidMakeupDb
                            )
                        )
                        mbc.setBand(
                            2,
                            DynamicsProcessing.MbcBand(
                                true,
                                20000f,
                                p.mbHighAttackMs.coerceAtLeast(1f),
                                p.mbHighReleaseMs.coerceAtLeast(5f),
                                p.mbHighRatio.coerceAtLeast(1f),
                                p.mbHighThresholdDb,
                                p.mbHighKneeDb,
                                0f,
                                1f,
                                0f,
                                p.mbHighMakeupDb
                            )
                        )
                    }
                    dp.setMbcAllChannelsTo(mbc)

                    val limiter = DynamicsProcessing.Limiter(
                        true,
                        p.limiterEnabled,
                        0,
                        p.limiterAttackMs.coerceAtLeast(0.1f),
                        p.limiterReleaseMs.coerceAtLeast(5f),
                        10f,
                        p.limiterCeilingDb.coerceIn(-12f, -0.05f),
                        0f
                    )
                    dp.setLimiterAllChannelsTo(limiter)
                    return
                } catch (t: Throwable) {
                    Log.w(TAG, "Failed updating DynamicsProcessing on session ${holder.sessionId}: ${t.message}")
                }
            }
        }

        // Legacy Equalizer / BassBoost / Virtualizer / LoudnessEnhancer fallback (API 24-27)
        holder.legacyEqualizer?.let { eq ->
            try {
                eq.enabled = !p.globalBypass
                if (!p.globalBypass) {
                    val bands = eq.numberOfBands.toInt()
                    val range = eq.bandLevelRange
                    val minMb = range[0].toFloat()
                    val maxMb = range[1].toFloat()
                    for (b in 0 until bands) {
                        val centerHz = eq.getCenterFreq(b.toShort()) / 1000f
                        val nearestIdx = findNearestIsoIndex(centerHz)
                        val targetMb = ((p.iso31CompositeGainsDb[nearestIdx] + p.preampDb) * 100f)
                            .coerceIn(minMb, maxMb)
                        eq.setBandLevel(b.toShort(), targetMb.toInt().toShort())
                    }
                }
            } catch (_: Throwable) {}
        }

        holder.bassBoost?.let { bb ->
            try {
                bb.enabled = !p.globalBypass && p.bassEnabled
                if (bb.strengthSupported && p.bassEnabled) {
                    bb.setStrength((p.bassStrength01 * 1000f).toInt().coerceIn(0, 1000).toShort())
                }
            } catch (_: Throwable) {}
        }

        holder.virtualizer?.let { v ->
            try {
                v.enabled = !p.globalBypass && p.stereoEnabled
                if (v.strengthSupported && p.stereoEnabled) {
                    val strength = ((p.stereoWidth - 1f).coerceIn(0f, 1f) * 1000f).toInt().toShort()
                    v.setStrength(strength)
                }
            } catch (_: Throwable) {}
        }

        holder.loudnessEnhancer?.let { le ->
            try {
                le.enabled = !p.globalBypass && p.loudnessEnabled
                if (p.loudnessEnabled) {
                    le.setTargetGain(((p.inputGainDb + p.preampDb) * 100f).toInt().coerceIn(0, 1200))
                }
            } catch (_: Throwable) {}
        }
    }

    private fun findNearestIsoIndex(hz: Float): Int {
        var best = 0
        var bestDiff = Float.MAX_VALUE
        for (i in ISO_31_FREQS.indices) {
            val d = kotlin.math.abs(ISO_31_FREQS[i] - hz)
            if (d < bestDiff) {
                bestDiff = d
                best = i
            }
        }
        return best
    }

    private fun resolveAppLabel(context: Context, packageName: String, sessionId: Int): String {
        if (sessionId == 0) return "Device Global Mix (Session 0)"
        if (packageName.isBlank()) return "External Audio App"
        return try {
            val pm = context.packageManager
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(packageName, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(packageName, 0)
            }
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: Throwable) {
            packageName
        }
    }
}

class GlobalEqualizerService : Service() {
    companion object {
        const val CHANNEL_ID = "desibeats_global_eq_channel"
        const val NOTIFICATION_ID = 4102
        const val ACTION_START = "com.velour.music.GLOBAL_EQ_START"
        const val ACTION_STOP = "com.velour.music.GLOBAL_EQ_STOP"
    }

    private var receiverRegistered = false

    private val audioSessionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent?) {
            val action = intent?.action ?: return
            val sessionId = intent.getIntExtra(AudioEffect.EXTRA_AUDIO_SESSION, -1)
            val pkg = intent.getStringExtra(AudioEffect.EXTRA_PACKAGE_NAME) ?: ""
            if (sessionId < 0) return

            if (action == AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION) {
                GlobalEqualizerCoordinator.attachSession(context, sessionId, pkg)
                updateNotification()
            } else if (action == AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION) {
                GlobalEqualizerCoordinator.detachSession(sessionId)
                updateNotification()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        registerSessionReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            unregisterSessionReceiver()
            GlobalEqualizerCoordinator.markStoppedByUserAction()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_STICKY
    }

    private fun registerSessionReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION)
            addAction(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION)
        }
        ContextCompat.registerReceiver(
            this,
            audioSessionReceiver,
            filter,
            ContextCompat.RECEIVER_EXPORTED
        )
        receiverRegistered = true
    }

    private fun unregisterSessionReceiver() {
        if (!receiverRegistered) return
        try {
            unregisterReceiver(audioSessionReceiver)
        } catch (_: Throwable) {}
        receiverRegistered = false
    }

    private fun updateNotification() {
        if (!GlobalEqualizerCoordinator.isEnabled) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            201,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, GlobalEqualizerService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            202,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("DesiBeats System-Wide Equalizer")
            .setContentText(GlobalEqualizerCoordinator.lastStatusMessage)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Turn Off",
                    stopPending
                ).build()
            )
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "System-Wide Global Equalizer",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Applies DesiBeats DSP profile to external music & media apps"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    override fun onDestroy() {
        unregisterSessionReceiver()
        GlobalEqualizerCoordinator.releaseAllSessions()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
