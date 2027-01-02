package com.sadafm.mobile

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Android 14+/15+ compliant Foreground Service for SadaFM live voice rooms.
 * Uses `mediaPlayback` when listening and upgrades to `mediaPlayback | microphone`
 * only when on stage with RECORD_AUDIO granted.
 */
class RoomAudioForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "sadafm_live_room_audio"
        const val NOTIFICATION_ID = 4102
        const val ACTION_START_OR_UPDATE = "com.sadafm.mobile.ACTION_START_OR_UPDATE"
        const val ACTION_TOGGLE_MUTE = "com.sadafm.mobile.ACTION_TOGGLE_MUTE"
        const val ACTION_LEAVE = "com.sadafm.mobile.ACTION_LEAVE"
        const val EXTRA_TITLE = "roomTitle"
        const val EXTRA_ON_STAGE = "isOnStage"
        const val EXTRA_MUTED = "isMuted"

        var flutterApi: RoomAudioFlutterApi? = null
        private var currentMuted: Boolean = true
    }

    private val apiScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK,
            -> apiScope.launch { flutterApi?.onAudioInterruptionChanged(true) }
            AudioManager.AUDIOFOCUS_GAIN ->
                apiScope.launch { flutterApi?.onAudioInterruptionChanged(false) }
        }
    }

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        requestFocus()
    }

    override fun onDestroy() {
        apiScope.cancel()
        abandonFocus()
        super.onDestroy()
    }

    private fun requestFocus() {
        val mgr = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setOnAudioFocusChangeListener(focusChangeListener)
                .build()
            focusRequest = req
            mgr.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            mgr.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_VOICE_CALL,
                AudioManager.AUDIOFOCUS_GAIN,
            )
        }
    }

    private fun abandonFocus() {
        val mgr = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { mgr.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            mgr.abandonAudioFocus(focusChangeListener)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_TOGGLE_MUTE -> {
                currentMuted = !currentMuted
                val muted = currentMuted
                apiScope.launch { flutterApi?.onOsMuteToggled(muted) }
                return START_NOT_STICKY
            }
            ACTION_LEAVE -> {
                abandonFocus()
                apiScope.launch { flutterApi?.onOsLeaveRequested() }
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
        }

        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Live room"
        val isOnStage = intent?.getBooleanExtra(EXTRA_ON_STAGE, false) ?: false
        val isMuted = intent?.getBooleanExtra(EXTRA_MUTED, true) ?: true
        currentMuted = isMuted

        ensureChannel()
        val notification = buildNotification(title, isOnStage, isMuted)

        val hasMic = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED

        val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            if (isOnStage && !isMuted && hasMic) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            }
        } else {
            0
        }

        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, serviceType)
        return START_NOT_STICKY
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(NotificationManager::class.java)
            if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Live Voice Rooms",
                    NotificationManager.IMPORTANCE_LOW,
                )
                mgr.createNotificationChannel(channel)
            }
        }
    }

    private fun buildNotification(title: String, isOnStage: Boolean, isMuted: Boolean) =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(title)
            .setContentText(
                when {
                    !isOnStage -> "Listening in SadaFM"
                    isMuted -> "On stage · Muted"
                    else -> "On stage · Speaking"
                },
            )
            .setOngoing(true)
            .setSilent(true)
            .apply {
                if (isOnStage) {
                    val muteIntent = PendingIntent.getService(
                        this@RoomAudioForegroundService,
                        1,
                        Intent(this@RoomAudioForegroundService, RoomAudioForegroundService::class.java)
                            .setAction(ACTION_TOGGLE_MUTE),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    addAction(0, if (isMuted) "Unmute" else "Mute", muteIntent)
                }
                val leaveIntent = PendingIntent.getService(
                    this@RoomAudioForegroundService,
                    2,
                    Intent(this@RoomAudioForegroundService, RoomAudioForegroundService::class.java)
                        .setAction(ACTION_LEAVE),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                addAction(0, "Leave", leaveIntent)
            }
            .build()
}

class AndroidRoomAudioController(private val context: Context) : RoomAudioHostApi {
    override fun startRoomAudio(
        roomId: String,
        roomTitle: String,
        isOnStage: Boolean,
        isMuted: Boolean,
        callback: (Result<Unit>) -> Unit,
    ) {
        updateService(roomTitle, isOnStage, isMuted, callback)
    }

    override fun updateRoomAudio(
        roomTitle: String,
        isOnStage: Boolean,
        isMuted: Boolean,
        callback: (Result<Unit>) -> Unit,
    ) {
        updateService(roomTitle, isOnStage, isMuted, callback)
    }

    override fun stopRoomAudio(callback: (Result<Unit>) -> Unit) {
        try {
            context.stopService(Intent(context, RoomAudioForegroundService::class.java))
            callback(Result.success(Unit))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }

    override fun setSpeakerphone(enabled: Boolean, callback: (Result<Unit>) -> Unit) {
        try {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            @Suppress("DEPRECATION")
            audio.isSpeakerphoneOn = enabled
            callback(Result.success(Unit))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }

    private fun updateService(
        roomTitle: String,
        isOnStage: Boolean,
        isMuted: Boolean,
        callback: (Result<Unit>) -> Unit,
    ) {
        try {
            val intent = Intent(context, RoomAudioForegroundService::class.java).apply {
                action = RoomAudioForegroundService.ACTION_START_OR_UPDATE
                putExtra(RoomAudioForegroundService.EXTRA_TITLE, roomTitle)
                putExtra(RoomAudioForegroundService.EXTRA_ON_STAGE, isOnStage)
                putExtra(RoomAudioForegroundService.EXTRA_MUTED, isMuted)
            }
            ContextCompat.startForegroundService(context, intent)
            callback(Result.success(Unit))
        } catch (e: Exception) {
            callback(Result.failure(e))
        }
    }
}
