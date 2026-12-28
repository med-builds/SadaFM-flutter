package com.sadafm.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import java.util.Locale
import android.text.BidiFormatter
import io.flutter.plugin.common.MethodChannel

/**
 * A user-initiated, listening-only foreground service. LiveKit still owns
 * playback and focus; this service never creates an audio track or microphone.
 * It does not restore a room after process death.
 */
class RoomPlaybackService : Service() {
    companion object {
        private const val CHANNEL = "sadafm.live_audio"
        private const val NOTIFICATION_ID = 42001
        private var pending: MethodChannel.Result? = null
        private var pendingStop: MethodChannel.Result? = null
        private var running = false
        private var stopAfterStart = false
        private var instance: RoomPlaybackService? = null

        fun updateActivity(state: RoomActivityState?) {
            // Never start a service or audio from a Live Update.
            instance?.updateNotification(state)
        }

        fun start(context: Context, result: MethodChannel.Result) {
            if (pending != null || running || pendingStop != null) {
                result.error("room_audio_busy", null, null)
                return
            }
            pending = result
            try {
                context.startForegroundService(Intent(context, RoomPlaybackService::class.java))
            } catch (_: Exception) {
                pending = null
                result.error("room_audio_unavailable", null, null)
            }
        }

        fun stop(context: Context, result: MethodChannel.Result? = null) {
            if (pendingStop != null) {
                result?.error("room_audio_busy", null, null)
                return
            }
            if (pending != null) {
                // A startForegroundService call must be promoted before stop.
                stopAfterStart = true
                pendingStop = result
                return
            }
            if (!running) {
                result?.success(null)
                return
            }
            pendingStop = result
            try {
                if (!context.stopService(Intent(context, RoomPlaybackService::class.java))) {
                    running = false
                    pendingStop = null
                    result?.success(null)
                }
            } catch (_: Exception) {
                pendingStop = null
                result?.error("room_audio_unavailable", null, null)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val result = pending
        pending = null
        if (result == null) {
            // Never resurrect a session without a current, explicit Dart owner.
            stopSelf(startId)
            return START_NOT_STICKY
        }
        running = true
        try {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL,
                getString(R.string.room_audio_channel),
                NotificationManager.IMPORTANCE_LOW,
            ))
            val notification = buildNotification(null)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            running = true
            instance = this
            result.success(null)
            if (stopAfterStart) stopSelf(startId)
        } catch (_: Exception) {
            result.error("room_audio_unavailable", null, null)
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private val handler = Handler(Looper.getMainLooper())
    private var expiry: Runnable? = null
    private var speakerExpiry: Runnable? = null

    private fun openIntent(state: RoomActivityState?, leave: Boolean = false,
                           turn: Boolean = false): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            if (state != null) {
                action = Intent.ACTION_VIEW
                data = Uri.Builder().scheme("sadafm-live").authority("room")
                    .appendPath("active-room").appendQueryParameter("session", state.token)
                    .apply {
                        if (leave) appendQueryParameter("action", "leave")
                        else if (turn) appendQueryParameter("action", "turn")
                    }.build()
            }
        }
        return PendingIntent.getActivity(this, if (leave) 2 else if (turn) 3 else 1, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun buildNotification(state: RoomActivityState?): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        val generic = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_room_audio_notification)
            .setContentTitle(getString(R.string.room_audio_title))
            .setContentText(getString(R.string.room_audio_open))
            .setContentIntent(openIntent(state))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
        val publicVersion = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_room_audio_notification)
            .setContentTitle(getString(R.string.room_audio_title))
            .setContentText(getString(R.string.room_audio_open))
            .setVisibility(Notification.VISIBILITY_PUBLIC).setShowWhen(false).build()
        generic.setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion).setCategory(Notification.CATEGORY_SERVICE)
        if (state != null) {
            val label = getString(state.label)
            val mic = getString(if (state.microphoneOn) R.string.room_activity_mic_on
                else R.string.room_activity_mic_off)
            val speaker = state.speakerName?.takeIf {
                (state.speakerExpiresAt ?: 0) > System.currentTimeMillis() &&
                    state.phase !in setOf("refresh", "reconnecting")
            }?.let {
                getString(R.string.room_activity_now_speaking, BidiFormatter.getInstance().unicodeWrap(it))
            }
            val voice = state.phase in setOf("listening", "muted", "speaking")
            val context = buildList {
                if (speaker != null) add(if (voice) label else speaker)
                if (state.phase in setOf("stageInvite", "microMic", "yourTurn", "reconnecting") ||
                    (state.phase == "listening" && state.microphoneOn)) add(mic)
                if (state.phase !in setOf("reconnecting", "refresh")) {
                    when (state.roleBadge) {
                        "host" -> add(getString(R.string.room_activity_host))
                        "moderator" -> add(getString(R.string.room_activity_moderator))
                    }
                    state.language?.let {
                        val locale = Locale.forLanguageTag(it)
                        add(locale.getDisplayLanguage(resources.configuration.locales[0]))
                    }
                    state.participantCount?.let {
                        add(resources.getQuantityString(R.plurals.room_activity_participants, it, it))
                    }
                }
            }
            generic.setContentTitle(if (state.phase == "refresh") getString(R.string.room_audio_title)
                else if (voice && speaker != null) speaker else label)
            generic.setContentText(context.joinToString(" · ").ifEmpty { getString(R.string.room_audio_open) })
            // The OS owns the shape and hierarchy. A semantic accent is
            // allowed; a colorized/custom RemoteViews card is not promoted.
            generic.setColor(getColor(state.accent))
            generic.addAction(Notification.Action.Builder(null, getString(state.primaryAction),
                openIntent(state, turn = state.phase == "yourTurn")).build())
            generic.addAction(Notification.Action.Builder(null, getString(R.string.room_activity_leave),
                openIntent(state, true)).build())
            val deadline = state.deadline
            if (deadline != null && deadline > System.currentTimeMillis()) {
                generic.setWhen(deadline).setShowWhen(true)
                    .setUsesChronometer(true).setChronometerCountDown(true)
            } else if (state.phase !in setOf("reconnecting", "refresh")) {
                generic.setWhen(state.startedAt).setShowWhen(true).setUsesChronometer(true)
            }
            // Only a user-initiated ongoing voice session is eligible, never
            // a standalone invitation, chat or game notification. Android 16
            // uses the documented extra; the OS/OEM/user controls promotion.
            if (state.phase != "refresh" && Build.VERSION.SDK_INT >= 36 && manager.canPostPromotedNotifications()) {
                if (deadline == null) {
                    state.criticalLabel?.let { generic.setShortCriticalText(getString(it)) }
                }
                generic.addExtras(Bundle().apply {
                    putBoolean(Notification.EXTRA_REQUEST_PROMOTED_ONGOING, true)
                })
            }
        }
        return generic.build()
    }

    private fun updateNotification(state: RoomActivityState?) {
        expiry?.let(handler::removeCallbacks)
        expiry = null
        speakerExpiry?.let(handler::removeCallbacks)
        speakerExpiry = null
        if (!running) return
        val manager = getSystemService(NotificationManager::class.java)
        // Android may allow dismissing the foreground notification. Do not
        // recreate a dismissed card merely because a room event arrives.
        if (manager.activeNotifications.none { it.id == NOTIFICATION_ID }) return
        try {
            manager.notify(NOTIFICATION_ID, buildNotification(state))
        } catch (_: SecurityException) {
            // Foreground audio remains available even when notifications are denied.
            return
        }
        if (state?.speakerName != null) {
            val task = Runnable {
                updateNotification(state.copy(speakerName = null, speakerExpiresAt = null))
            }
            speakerExpiry = task
            handler.postDelayed(task, ((state.speakerExpiresAt ?: 0) - System.currentTimeMillis()).coerceAtLeast(0))
        }
        state?.deadline?.let { deadline ->
            val task = Runnable {
                // A suspended Flutter process cannot keep an expired invite
                // actionable. Downgrade to a neutral return-to-room surface.
                updateNotification(state.copy(phase = "refresh", deadline = null, language = null, participantCount = null, roleBadge = null, speakerName = null, speakerExpiresAt = null))
            }
            expiry = task
            handler.postDelayed(task, (deadline - System.currentTimeMillis()).coerceAtLeast(0))
        }
    }

    override fun onDestroy() {
        expiry?.let(handler::removeCallbacks)
        expiry = null
        speakerExpiry?.let(handler::removeCallbacks)
        speakerExpiry = null
        if (instance === this) instance = null
        pending?.error("room_audio_unavailable", null, null)
        pending = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        running = false
        stopAfterStart = false
        pendingStop?.success(null)
        pendingStop = null
        super.onDestroy()
    }
}
