package com.sadafm.mobile

/** One transient display name and bounded portrait; no room titles, user IDs, chats or credentials. */
data class RoomActivityState(
    val token: String,
    val startedAt: Long,
    val phase: String,
    val microphoneOn: Boolean,
    val deadline: Long?,
    val language: String?,
    val participantCount: Int?,
    val roleBadge: String?,
    val speakerName: String? = null,
    val speakerExpiresAt: Long? = null,
    val speakerPortrait: ByteArray? = null,
    val speakerEnergy: Int? = null,
    val activityKind: String? = null,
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

    val gameLabel: Int? get() = when (activityKind) {
        "quiz" -> R.string.room_activity_game_quiz
        "wordClue" -> R.string.room_activity_game_wordclue
        "hotSeat" -> R.string.room_activity_game_hotseat
        "twoTruths" -> R.string.room_activity_game_twotruths
        "storyChain" -> R.string.room_activity_game_storychain
        "poll" -> R.string.room_activity_game_poll
        else -> null
    }

    val accent: Int get() = when (phase) {
        "stageInvite", "microMic" -> R.color.room_activity_coral
        "yourTurn" -> R.color.room_activity_iris
        "reconnecting", "refresh" -> R.color.room_activity_neutral
        else -> R.color.room_activity_ocean
    }

    val primaryAction: Int get() = when (phase) {
        "stageInvite" -> R.string.room_activity_view_invite
        "microMic" -> R.string.room_activity_return_stage
        "yourTurn" -> R.string.room_activity_play
        else -> R.string.room_activity_open
    }

    // Only concise, meaningful status-chip text. Native countdowns take
    // priority when a confirmed deadline exists.
    val criticalLabel: Int? get() = when (phase) {
        "reconnecting" -> R.string.room_activity_chip_reconnecting
        "stageInvite" -> R.string.room_activity_chip_invite
        "yourTurn" -> R.string.room_activity_chip_turn
        "speaking" -> if (microphoneOn) R.string.room_activity_chip_mic else null
        else -> null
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
            val language = (values["language"] as? String)
                ?.takeIf { it.matches(Regex("[a-z]{2,3}")) }
            val count = (values["participantCount"] as? Number)?.toInt()
                ?.takeIf { it in 1..10_000 }
            val role = (values["roleBadge"] as? String)
                ?.takeIf { it == "host" || it == "moderator" }
            val speakerExpiry = (values["speakerExpiresAt"] as? Number)?.toLong()
                ?.takeIf { it > now && it <= now + 60_000 }
            val speaker = (values["speakerName"] as? String)
                ?.takeIf { phase != "reconnecting" && speakerExpiry != null &&
                    it.isNotBlank() && it.codePointCount(0, it.length) <= 48 &&
                    it.none { c -> c.isISOControl() || c in '\u202a'..'\u202e' ||
                        c in '\u2066'..'\u2069' } }
            return RoomActivityState(token, startedAt, phase, microphoneOn, deadline, language, count, role,
                speaker, speakerExpiry.takeIf { speaker != null },
                (values["speakerPortrait"] as? ByteArray)?.takeIf { speaker != null && it.size <= 40 * 1024 },
                (values["speakerEnergy"] as? Int)?.takeIf { speaker != null && it in 1..4 },
                (values["activityKind"] as? String)?.takeIf {
                    it in setOf("quiz", "wordClue", "hotSeat", "twoTruths", "storyChain", "poll") &&
                        (phase == "yourTurn" || (speaker != null &&
                            phase in setOf("listening", "muted", "speaking")))
                })
        }
    }
}
