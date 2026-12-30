package com.velour.music.velour_music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class MusicForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "nocturne_playback_channel"
        const val NOTIFICATION_ID = 4101

        const val ACTION_UPDATE = "com.velour.music.ACTION_UPDATE"
        const val ACTION_STOP = "com.velour.music.ACTION_STOP"
        const val ACTION_PLAY_PAUSE = "com.velour.music.ACTION_PLAY_PAUSE"
        const val ACTION_NEXT = "com.velour.music.ACTION_NEXT"
        const val ACTION_PREVIOUS = "com.velour.music.ACTION_PREVIOUS"
        const val ACTION_REWIND_10 = "com.velour.music.ACTION_REWIND_10"
        const val ACTION_FORWARD_10 = "com.velour.music.ACTION_FORWARD_10"

        const val EXTRA_TITLE = "title"
        const val EXTRA_ARTIST = "artist"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val EXTRA_DURATION_MS = "durationMs"
        const val EXTRA_POSITION_MS = "positionMs"
        const val EXTRA_OPEN_NOW_PLAYING = "open_now_playing"

        @Volatile
        var commandListener: ((String) -> Unit)? = null
    }

    private var mediaSession: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    private var currentTitle: String = "DesiBeats"
    private var currentArtist: String = "Private Stream"
    private var isPlaying: Boolean = false
    private var durationMs: Long = 0L
    private var positionMs: Long = 0L

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        initMediaSession()
        acquireLocks()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                releaseLocks()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_PLAY_PAUSE -> {
                commandListener?.invoke(if (isPlaying) "pause" else "play")
                return START_STICKY
            }
            ACTION_NEXT -> {
                commandListener?.invoke("next")
                return START_STICKY
            }
            ACTION_PREVIOUS -> {
                commandListener?.invoke("previous")
                return START_STICKY
            }
            ACTION_REWIND_10 -> {
                commandListener?.invoke("rewind_10")
                return START_STICKY
            }
            ACTION_FORWARD_10 -> {
                commandListener?.invoke("forward_10")
                return START_STICKY
            }
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                currentArtist = intent.getStringExtra(EXTRA_ARTIST) ?: currentArtist
                isPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, false)
                durationMs = intent.getLongExtra(EXTRA_DURATION_MS, 0L)
                positionMs = intent.getLongExtra(EXTRA_POSITION_MS, 0L)

                updateMediaSessionState()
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
                if (isPlaying) {
                    acquireLocks()
                }
            }
        }
        return START_STICKY
    }

    private fun initMediaSession() {
        mediaSession = MediaSession(this, "NocturneMusicSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    commandListener?.invoke("play")
                }

                override fun onPause() {
                    commandListener?.invoke("pause")
                }

                override fun onSkipToNext() {
                    commandListener?.invoke("next")
                }

                override fun onSkipToPrevious() {
                    commandListener?.invoke("previous")
                }

                override fun onSeekTo(pos: Long) {
                    val safePos = if (durationMs > 0L) {
                        pos.coerceIn(0L, durationMs)
                    } else {
                        pos.coerceAtLeast(0L)
                    }
                    positionMs = safePos
                    updateMediaSessionState()
                    commandListener?.invoke("seek:$safePos")
                }

                override fun onFastForward() {
                    commandListener?.invoke("forward_10")
                }

                override fun onRewind() {
                    commandListener?.invoke("rewind_10")
                }

                override fun onStop() {
                    commandListener?.invoke("pause")
                }
            })
            isActive = true
        }
    }

    private fun updateMediaSessionState() {
        val session = mediaSession ?: return
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
            .build()
        session.setMetadata(metadata)

        val stateCode = if (isPlaying) {
            PlaybackState.STATE_PLAYING
        } else {
            PlaybackState.STATE_PAUSED
        }
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_FAST_FORWARD or
            PlaybackState.ACTION_REWIND or
            PlaybackState.ACTION_STOP

        val safePos = if (durationMs > 0L) positionMs.coerceIn(0L, durationMs) else positionMs.coerceAtLeast(0L)
        val playbackState = PlaybackState.Builder()
            .setActions(actions)
            .setState(stateCode, safePos, if (isPlaying) 1.0f else 0f)
            .build()
        session.setPlaybackState(playbackState)
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_NOW_PLAYING, true)
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val prevPending = servicePendingIntent(ACTION_PREVIOUS, 101)
        val rewPending = servicePendingIntent(ACTION_REWIND_10, 104)
        val playPausePending = servicePendingIntent(ACTION_PLAY_PAUSE, 102)
        val ffPending = servicePendingIntent(ACTION_FORWARD_10, 105)
        val nextPending = servicePendingIntent(ACTION_NEXT, 103)

        val prevAction = Notification.Action.Builder(
            android.R.drawable.ic_media_previous,
            "Previous",
            prevPending
        ).build()

        val rewAction = Notification.Action.Builder(
            android.R.drawable.ic_media_rew,
            "Rewind 10s",
            rewPending
        ).build()

        val playPauseAction = Notification.Action.Builder(
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying) "Pause" else "Play",
            playPausePending
        ).build()

        val ffAction = Notification.Action.Builder(
            android.R.drawable.ic_media_ff,
            "Forward 10s",
            ffPending
        ).build()

        val nextAction = Notification.Action.Builder(
            android.R.drawable.ic_media_next,
            "Next",
            nextPending
        ).build()

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle(currentTitle)
            .setContentText(currentArtist)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(contentPendingIntent)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(prevAction)
            .addAction(rewAction)
            .addAction(playPauseAction)
            .addAction(ffAction)
            .addAction(nextAction)
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(mediaSession?.sessionToken)
                    .setShowActionsInCompactView(0, 2, 4)
            )
            .build()
    }

    private fun servicePendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MusicForegroundService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Music Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Lock-screen and background playback controls"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun acquireLocks() {
        if (wakeLock == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "NocturneMusic::PlaybackWakeLock"
            ).apply {
                setReferenceCounted(false)
            }
        }
        if (wakeLock?.isHeld == false) {
            wakeLock?.acquire(4 * 60 * 60 * 1000L)
        }

        if (wifiLock == null) {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wm.createWifiLock(lockMode, "NocturneMusic::WifiLock").apply {
                setReferenceCounted(false)
            }
        }
        if (wifiLock?.isHeld == false) {
            wifiLock?.acquire()
        }
    }

    private fun releaseLocks() {
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
        if (wifiLock?.isHeld == true) {
            wifiLock?.release()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        releaseLocks()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        releaseLocks()
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
