package com.sadafm.mobile

/** Existing SadaFM accent/action roles, kept in one typed native table. */
private enum class RoomActivityGame(val wire: String, val label: Int, val accent: Int,
                                    val response: Int? = null) {
    QUIZ("quiz", R.string.room_activity_game_quiz, R.color.room_activity_iris, R.string.room_activity_answer),
    WORD("wordClue", R.string.room_activity_game_wordclue, R.color.room_activity_ocean, R.string.room_activity_guess),
    HOT("hotSeat", R.string.room_activity_game_hotseat, R.color.room_activity_coral),
    TRUTHS("twoTruths", R.string.room_activity_game_twotruths, R.color.room_activity_rose, R.string.room_activity_answer),
    STORY("storyChain", R.string.room_activity_game_storychain, R.color.room_activity_periwinkle),
    POLL("poll", R.string.room_activity_game_poll, R.color.room_activity_amber, R.string.room_activity_vote);

    companion object {
        fun fromWire(value: String?) = entries.firstOrNull { it.wire == value }
    }
}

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
    val actionExpiresAt: Long? = null,
) {
    val actionable: Boolean get() = phase == "yourTurn" || phase == "activityResponse"
    private val game: RoomActivityGame? get() = RoomActivityGame.fromWire(activityKind)
    val label: Int get() = when (phase) {
        "listening" -> R.string.room_activity_listening
        "muted" -> R.string.room_activity_mic_off
        "speaking" -> R.string.room_activity_mic_on
        "reconnecting" -> R.string.room_activity_reconnecting
        "stageInvite" -> R.string.room_activity_invite
        "microMic" -> R.string.room_activity_micro_mic
        "yourTurn" -> R.string.room_activity_your_turn
        "activityResponse" -> responseAction
        else -> R.string.room_audio_open
    }

    val gameLabel: Int? get() = game?.label

    val accent: Int get() = when (phase) {
        "stageInvite", "microMic" -> R.color.room_activity_coral
        "yourTurn", "activityResponse" -> game?.accent ?: R.color.room_activity_iris
        "reconnecting", "refresh" -> R.color.room_activity_neutral
        else -> R.color.room_activity_ocean
    }

    val responseAction: Int get() = game?.response ?: R.string.room_activity_open

    val primaryAction: Int get() = when (phase) {
        "stageInvite" -> R.string.room_activity_view_invite
        "microMic" -> R.string.room_activity_return_stage
        "yourTurn" -> R.string.room_activity_play
        "activityResponse" -> responseAction
        else -> R.string.room_activity_open
    }

    // Only concise, meaningful status-chip text. Native countdowns take
    // priority when a confirmed deadline exists.
    val criticalLabel: Int? get() = when (phase) {
        "reconnecting" -> R.string.room_activity_chip_reconnecting
        "stageInvite" -> R.string.room_activity_chip_invite
        "yourTurn" -> R.string.room_activity_chip_turn
        "activityResponse" -> responseAction
        "speaking" -> if (microphoneOn) R.string.room_activity_chip_mic else null
        else -> null
    }

    /** The earliest real deadline or freshness boundary; no per-tick work. */
    fun nextExpiry(): Long? = listOfNotNull(
        deadline,
        speakerExpiresAt.takeIf { speakerName != null },
        actionExpiresAt.takeIf { actionable },
    ).minOrNull()

    /** Never display expired information, even if the process wakes late. */
    fun expire(now: Long): RoomActivityState {
        if ((deadline != null && deadline <= now) ||
            (actionable && (actionExpiresAt == null || actionExpiresAt <= now))) {
            return RoomActivityState(token, startedAt, "refresh", microphoneOn,
                null, null, null, null)
        }
        if (speakerName != null && (speakerExpiresAt == null || speakerExpiresAt <= now)) {
            return copy(speakerName = null, speakerExpiresAt = null, speakerPortrait = null,
                speakerEnergy = null, activityKind = activityKind.takeIf { actionable })
        }
        return this
    }

    companion object {
        fun parse(arguments: Any?): RoomActivityState? {
            val values = arguments as? Map<*, *> ?: return null
            val token = values["token"] as? String ?: return null
            if (!token.matches(Regex("[0-9a-f]{32}"))) return null
            val startedAt = (values["startedAt"] as? Number)?.toLong() ?: return null
            val phase = values["phase"] as? String ?: return null
            if (phase !in setOf("listening", "muted", "speaking", "reconnecting",
                    "stageInvite", "microMic", "yourTurn", "activityResponse")) return null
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
            val actionPhase = phase in setOf("yourTurn", "activityResponse")
            val activityKind = (values["activityKind"] as? String)?.takeIf {
                RoomActivityGame.fromWire(it) != null &&
                    (actionPhase || (speaker != null &&
                        phase in setOf("listening", "muted", "speaking")))
            }
            val actionExpiry = (values["actionExpiresAt"] as? Number)?.toLong()
                ?.takeIf { it > now && it <= now + 60_000L }
            val invalidAction = actionPhase && (actionExpiry == null ||
                (deadline != null && deadline <= now) ||
                (phase == "activityResponse" && RoomActivityGame.fromWire(activityKind)?.response == null))
            // A stale action degrades to a neutral resume card, never a
            // tappable answer to a round that already expired.
            if (invalidAction) return RoomActivityState(token, startedAt, "refresh",
                microphoneOn, null, null, null, null)
            return RoomActivityState(token, startedAt, phase, microphoneOn, deadline, language, count, role,
                speaker, speakerExpiry.takeIf { speaker != null },
                (values["speakerPortrait"] as? ByteArray)?.takeIf { speaker != null && it.size <= 40 * 1024 },
                (values["speakerEnergy"] as? Int)?.takeIf { speaker != null && it in 1..4 },
                activityKind, actionExpiry)
        }
    }
}
