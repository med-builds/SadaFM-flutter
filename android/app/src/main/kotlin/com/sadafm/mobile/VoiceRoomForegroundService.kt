package com.sadafm.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import androidx.core.content.ContextCompat

/**
 * Keeps LiveKit audio alive in background on Android 12-16 with proper
 * foregroundServiceType (mediaPlayback for listeners, microphone for speakers).
 */
class VoiceRoomForegroundService : Service() {
  companion object {
    const val CHANNEL_ID = "sadafm_live_room"
    const val NOTIFICATION_ID = 4102
    const val ACTION_START = "com.sadafm.mobile.action.START_ROOM"
    const val ACTION_UPDATE = "com.sadafm.mobile.action.UPDATE_ROOM"
    const val ACTION_STOP = "com.sadafm.mobile.action.STOP_ROOM"
    const val ACTION_TOGGLE_MUTE = "com.sadafm.mobile.action.TOGGLE_MUTE"
    const val ACTION_LEAVE = "com.sadafm.mobile.action.LEAVE_ROOM"

    const val EXTRA_TITLE = "room_title"
    const val EXTRA_ON_STAGE = "is_on_stage"
    const val EXTRA_MUTED = "is_muted"

    @Volatile
    var flutterCallback: RoomAudioFlutterApi? = null

    private val mainHandler = Handler(Looper.getMainLooper())
  }

  private var audioManager: AudioManager? = null
  private var focusRequest: AudioFocusRequest? = null
  private var currentTitle: String = "Live room"
  private var isOnStage: Boolean = false
  private var isMuted: Boolean = true

  override fun onCreate() {
    super.onCreate()
    audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    ensureChannel()
  }

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    when (intent?.action) {
      ACTION_START, ACTION_UPDATE -> {
        currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
        isOnStage = intent.getBooleanExtra(EXTRA_ON_STAGE, isOnStage)
        isMuted = intent.getBooleanExtra(EXTRA_MUTED, isMuted)
        requestAudioFocus()
        promoteForeground()
      }
      ACTION_TOGGLE_MUTE -> {
        isMuted = !isMuted
        val mutedNow = isMuted
        apiScope.launch { flutterCallback?.onOsMuteToggled(mutedNow) }
        promoteForeground()
      }
      ACTION_LEAVE -> {
        apiScope.launch { flutterCallback?.onOsLeaveRequested() }
        stopSelfCleanly()
      }
      ACTION_STOP -> stopSelfCleanly()
    }
    return START_NOT_STICKY
  }

  private val apiScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

  override fun onDestroy() {
    apiScope.cancel()
    abandonAudioFocus()
    super.onDestroy()
  }

  private fun promoteForeground() {
    val notification = buildNotification()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
      val type = if (isOnStage) {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
          ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
      } else {
        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
      }
      startForeground(NOTIFICATION_ID, notification, type)
    } else {
      startForeground(NOTIFICATION_ID, notification)
    }
  }

  private fun buildNotification(): Notification {
    val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
      flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
    }
    val contentPending = launchIntent?.let {
      PendingIntent.getActivity(
        this,
        0,
        it,
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
      )
    }
    val leavePending = PendingIntent.getService(
      this,
      1,
      Intent(this, VoiceRoomForegroundService::class.java).setAction(ACTION_LEAVE),
      PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
    val builder = NotificationCompat.Builder(this, CHANNEL_ID)
      .setContentTitle(currentTitle)
      .setContentText(
        if (isOnStage) {
          if (isMuted) "On stage · Muted" else "On stage · Speaking"
        } else {
          "Listening live"
        },
      )
      .setSmallIcon(android.R.drawable.ic_btn_speak_now)
      .setOngoing(true)
      .setCategory(NotificationCompat.CATEGORY_CALL)
      .setContentIntent(contentPending)
      .addAction(0, "Leave", leavePending)

    if (isOnStage) {
      val mutePending = PendingIntent.getService(
        this,
        2,
        Intent(this, VoiceRoomForegroundService::class.java).setAction(ACTION_TOGGLE_MUTE),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
      )
      builder.addAction(0, if (isMuted) "Unmute" else "Mute", mutePending)
    }

    return builder.build()
  }

  private fun requestAudioFocus() {
    val manager = audioManager ?: return
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && focusRequest == null) {
      val attrs = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
      val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
        .setAudioAttributes(attrs)
        .setOnAudioFocusChangeListener { change ->
          val interrupted = change == AudioManager.AUDIOFOCUS_LOSS ||
            change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
          mainHandler.post { apiScope.launch { flutterCallback?.onAudioInterruptionChanged(interrupted) } }
        }
        .build()
      focusRequest = req
      manager.requestAudioFocus(req)
    }
  }

  private fun abandonAudioFocus() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      focusRequest?.let { audioManager?.abandonAudioFocusRequest(it) }
      focusRequest = null
    }
  }

  private fun stopSelfCleanly() {
    abandonAudioFocus()
    stopForeground(STOP_FOREGROUND_REMOVE)
    stopSelf()
  }

  private fun ensureChannel() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val channel = NotificationChannel(
        CHANNEL_ID,
        "Live Voice Rooms",
        NotificationManager.IMPORTANCE_LOW,
      )
      val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
      nm.createNotificationChannel(channel)
    }
  }

  override fun onBind(intent: Intent?): IBinder? = null
}

class RoomAudioServiceImpl(
  private val context: Context,
  flutterApi: RoomAudioFlutterApi,
) : RoomAudioHostApi {
  init {
    VoiceRoomForegroundService.flutterCallback = flutterApi
  }

  override fun startRoomAudio(
    roomId: String,
    roomTitle: String,
    isOnStage: Boolean,
    isMuted: Boolean,
    callback: (Result<Unit>) -> Unit,
  ) {
    runCatching {
      val intent = Intent(context, VoiceRoomForegroundService::class.java).apply {
        action = VoiceRoomForegroundService.ACTION_START
        putExtra(VoiceRoomForegroundService.EXTRA_TITLE, roomTitle)
        putExtra(VoiceRoomForegroundService.EXTRA_ON_STAGE, isOnStage)
        putExtra(VoiceRoomForegroundService.EXTRA_MUTED, isMuted)
      }
      ContextCompat.startForegroundService(context, intent)
    }.also(callback)
  }

  override fun updateRoomAudio(
    roomTitle: String,
    isOnStage: Boolean,
    isMuted: Boolean,
    callback: (Result<Unit>) -> Unit,
  ) {
    runCatching {
      val intent = Intent(context, VoiceRoomForegroundService::class.java).apply {
        action = VoiceRoomForegroundService.ACTION_UPDATE
        putExtra(VoiceRoomForegroundService.EXTRA_TITLE, roomTitle)
        putExtra(VoiceRoomForegroundService.EXTRA_ON_STAGE, isOnStage)
        putExtra(VoiceRoomForegroundService.EXTRA_MUTED, isMuted)
      }
      ContextCompat.startForegroundService(context, intent)
    }.also(callback)
  }

  override fun stopRoomAudio(callback: (Result<Unit>) -> Unit) {
    runCatching {
      // stopService() is always safe from background on Android 12-16 and triggers onDestroy().
      context.stopService(Intent(context, VoiceRoomForegroundService::class.java))
      Unit
    }.also(callback)
  }

  override fun setSpeakerphone(enabled: Boolean, callback: (Result<Unit>) -> Unit) {
    runCatching {
      val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (enabled) {
          val speaker = am.availableCommunicationDevices.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
          }
          if (speaker != null) {
            am.setCommunicationDevice(speaker)
          }
        } else {
          am.clearCommunicationDevice()
        }
      } else {
        @Suppress("DEPRECATION")
        am.isSpeakerphoneOn = enabled
      }
    }.also(callback)
  }
}
