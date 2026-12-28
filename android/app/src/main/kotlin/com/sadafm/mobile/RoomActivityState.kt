package com.sadafm.mobile

/** The channel carries no room title, identity, chat content or credentials. */
data class RoomActivityState(
    val token: String,
    val startedAt: Long,
    val phase: String,
    val microphoneOn: Boolean,
    val deadline: Long?,
) {
    val label: Int get() = when (phase) {
        "listening" -> R.string.room_activity_listening
        "muted" -> R.string.room_activity_mic_off
        "speaking" -> R.string.room_activity_mic_on
        "reconnecting" -> R.string.room_activity_reconnecting
        "stageInvite" -> R.string.room_activity_invite
        "microMic" -> R.string.room_activity_micro_mic
        "yourTurn" -> R.string.room_activity_your_turn
        else -> R.string.room_audio_open
    }

    companion object {
        fun parse(arguments: Any?): RoomActivityState? {
            val values = arguments as? Map<*, *> ?: return null
            val token = values["token"] as? String ?: return null
            if (!token.matches(Regex("[0-9a-f]{32}"))) return null
            val startedAt = (values["startedAt"] as? Number)?.toLong() ?: return null
            val phase = values["phase"] as? String ?: return null
            if (phase !in setOf("listening", "muted", "speaking", "reconnecting",
                    "stageInvite", "microMic", "yourTurn")) return null
            val microphoneOn = values["microphoneOn"] as? Boolean ?: return null
            val deadline = (values["deadline"] as? Number)?.toLong()
            val now = System.currentTimeMillis()
            if (startedAt <= 0 || startedAt > now + 60_000L ||
                (deadline != null && (deadline <= 0 || deadline > now + 86_400_000L))) return null
            return RoomActivityState(token, startedAt, phase, microphoneOn, deadline)
        }
    }
}
