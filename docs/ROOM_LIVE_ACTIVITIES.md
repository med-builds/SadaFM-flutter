# Native room Live Activities

One device-local system surface follows an authenticated, connected voice room.
The preview/test fixture routes do not publish fake audio sessions to the OS.
Existing in-app room return bars and audio lifecycle stay unchanged. Remote
terminal delivery is optional and disabled by default.

## Presentation

- iOS 16.2+: WidgetKit extension with ActivityKit, Lock Screen and compact,
  minimal and expanded Dynamic Island layouts. The system controls visibility.
- Android 26+: the existing mediaPlayback foreground-service notification.
  Android 16+ requests promoted ongoing notification treatment for an active
  voice session, subject to notification permission, OS/OEM eligibility and the
  user's settings. No additional foreground service or custom RemoteViews.
- One session, one opaque per-connection token. The system surface shows only
  listening, microphone state, reconnecting, a targeted speaking invitation,
  timed Micro-Mic seat or a confirmed personal activity turn. Deadlines are
  converted from the room's existing server clock; native clocks render them
  without per-second IPC or HTTP. Repeated state notifications are deduplicated;
  a real room event may renew the local stale date after ten minutes.
- Confirmed aggregate language, participant count and host/moderator role may
  supplement the state, plus the transient display name of a currently confirmed speaking stage
  participant. No room title, user/account identifiers, profile photo, invitation
  note, game prompt, chat or access token is exported. The name is a private
  preview, not an identifier used for deep links or backend registration. Android redacts
  even the status on private lock screens. English, French and Arabic resources
  use native localization and platform text layout.
- Ocean marks ongoing voice, Coral marks a speaking invitation or timed seat,
  and Iris marks a personal game turn. The iOS layout uses one glanceable tonal status surface, a dominant timer,
  compact return/deep-link and leave controls, and a full-width native progress
  track only for confirmed start/end intervals. Android retains system-controlled
  notification composition and native countdowns. Reconnecting is neutral.

## Active speaker attribution

- Use the existing LiveKit `ActiveSpeakersChangedEvent` list, filtered against
  the current joined stage roster, microphone and mute state. A participant
  that left or moved off stage cannot be selected from a delayed media event.
  Keep the selected voice while it remains active during overlapping speech;
  otherwise choose the first currently active, verified stage participant.
- Coalesce frequent audio events for the system surface (one-second window);
  no room-wide rebuild or additional network call. Identical state is
  deduplicated; a single 31-second local recheck while a speaker is shown keeps
  a continuous turn current. The native name expires after 45 seconds if the
  process cannot refresh it. Reconnect, departure, mute, silence and leave
  clear the name; a stale iOS activity retains only the existing neutral status.
- Lock Screen and expanded Dynamic Island prioritize the live speaker when
  there is no more urgent task. Compact Island can show a truncated name
  alongside the indicator; invitation/game deadlines still take priority.
  Android uses the standard notification title or secondary line. Names are
  marked privacy-sensitive on iOS and never included in the Android public
  notification version or short-critical chip label. No new push fields,
  notification permissions or avatar downloads.

## Interaction and lifetime

- The activity starts after the real joined room snapshot and media connection.
  On reconnect it reflects uncertainty and actual microphone state, not an
  assumed mute. Existing foreground-only capture policy remains unchanged.
- Tapping opens the authenticated session via its ephemeral token. An expired
  or foreign token returns to Rooms and never joins, unmutes or mutates a room.
  Leave opens the existing native confirmation/host handoff flow in the app.
  An already disconnected room is never auto-rejoined by this route.
- Account replacement, room switch, explicit leave, terminal disconnect and
  provider disposal invalidate the token and end the activity. Android keeps
  its required audio service notification until audio teardown completes.
- Native timers downgrade expired state even if Dart is suspended. iOS sets a
  bounded stale date (earlier for timed states); it also clears surviving
  activities on cold launch. No activity is restarted after user dismissal.
- A personal turn opens the currently confirmed activity, not a stale game;
  opening the room never accepts an invitation or unmutes the microphone.
- Local ActivityKit works without the backend extension. Optional remote dismissal
  requires `SADAFM_REMOTE_LIVE_ACTIVITIES=true`, an already confirmed opted-in
  iOS push device and the deployed authenticated routes below. It is off by
  default. The native ActivityKit push token and confirmed FCM token are
  registered privately with the server; registration and revocation follow the
  current session and token rotation.

## Optional remote terminal delivery

`PUT /api/v1/voice-rooms/{roomId}/live-activities/{activityId}` registers
`{fcmToken, pushToken}`; DELETE revokes the same owner-scoped registration.
The backend validates membership and device ownership and bounds token lifetime.
Only terminal room closure or member removal is delivered remotely. There is no
remote microphone control, push-to-start, or remote game timer update. Local
stale-date protection remains necessary if delivery is lost.

Deploy User Service [draft #37](https://github.com/med-builds/SadaFM-user-service/pull/37)
before Live Service [draft #22](https://github.com/med-builds/SadaFM-live-communication-service/pull/22)
only after integration and signed-device validation. Neither has been deployed.

## Official guidance

- [LiveKit Flutter active speakers](https://docs.livekit.io/reference/client-sdk-flutter/livekit_client/ActiveSpeakersChangedEvent-class.html):
  use the SDK's confirmed, audio-level ordered list; keep the user-facing
  attribution stable during overlapping speech.

- [Google Material 3 Expressive research](https://design.google/library/expressive-material-design-google-research):
  meaningful contrast, hierarchy and state-led color, not decorative effects.
- [SwiftUI timed ProgressView](https://developer.apple.com/documentation/swiftui/progressview/init(timerinterval:countsdown:label:currentvaluelabel:)):
  use native time-based progress with a confirmed interval.

- [Apple Live Activities HIG](https://developer.apple.com/design/human-interface-guidelines/live-activities):
  one glanceable activity, useful controls, no duplicate alerts.
- [ActivityKit display and lifecycle](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities):
  SwiftUI extension, native clock, stale date, immediate dismissal.
- [Android Live Updates](https://developer.android.com/develop/ui/views/notifications/live-update):
  user-initiated ongoing tasks, standard notifications, promotion eligibility.
- [Android foreground service types](https://developer.android.com/develop/background-work/services/fgs/service-types):
  preserve mediaPlayback; no new background microphone permissions.
- [Flutter deep linking](https://docs.flutter.dev/ui/navigation/deep-linking):
  retain the existing router, reject stale native actions without mutation.

## Device release gates

Install signed builds, verify background listening, lock/unlock, Dynamic
Island, Android status chip and fallback notification, Android notification
permission denied, iOS Live Activities disabled, leave/host handoff, expired
invitation, reconnect and terminal room end, sign-out and process termination.
Verify native VoiceOver/TalkBack, system text size, Arabic RTL, light/dark and
privacy. Native compilation and source checks do not prove these device flows.
