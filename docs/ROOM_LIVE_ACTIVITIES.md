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
  timed Micro-Mic seat, confirmed personal activity turn or pending response. Deadlines are
  converted from the room's existing server clock; native clocks render them
  without per-second IPC or HTTP. Repeated state notifications are deduplicated;
  a real room event may renew the local stale date after ten minutes.
- Confirmed aggregate language, participant count and host/moderator role may
  supplement the state, plus the transient display name of a currently confirmed speaking stage
  participant and their existing profile portrait. No room title, user/account identifiers, invitation
  note, game prompt, chat or access token is exported. The name is a private
  preview, not an identifier used for deep links or backend registration. Android redacts
  even the status on private lock screens. English, French and Arabic resources
  use native localization and platform text layout.
- Ocean marks ongoing voice, Coral marks a speaking invitation or timed seat.
  Actionable games use the exact in-app SadaAccent roles: Quick quiz Lavender,
  Word clue Ocean, Hot seat Coral, Two Truths Rose, Story Chain Periwinkle and
  Poll Amber. Confirmed response action uses the appropriate Answer, Guess,
  Vote or Play now label. After a server-confirmed response, the next eligible
  task or an ordinary Ocean voice card replaces it. The iOS layout uses one glanceable tonal
  surface, a portrait and name as the primary voice content, one filled return
  action and a separate leave icon. A dominant countdown and native progress
  track appear only for confirmed time-sensitive tasks; elapsed session time,
  repeated brand/role labels and aggregate counts do not compete with the face.
  Quiet room context can appear when no one is speaking. Android retains system-controlled
  notification composition and native countdowns. Reconnecting is neutral.

## Active speaker attribution

- Use the existing LiveKit `ActiveSpeakersChangedEvent` list, filtered against
  the current joined stage roster, microphone and mute state. A participant
  that left or moved off stage cannot be selected from a delayed media event.
  Keep the selected voice while it remains active during overlapping speech;
  otherwise choose the first currently active, verified stage participant.
- Coalesce frequent audio events for the system surface (one-second window);
  confirmed speaker identity still changes promptly. Sample the selected
  speaker's actual LiveKit `audioLevel` (0–1) into four bounded bands, at most
  once per four seconds for the same speaker. The radial voice ring and
  symmetric waveform-inspired level bars visualize that sample, not a recording
  or random animation. Clear the level together with the speaker. Reduced
  Motion and reduced luminance keep the iOS visual cue static; Android
  respects the global animation setting. On supported iOS versions the
  radial shape interpolates its actual band and the bars use a short spring
  on changes. No free-running loop, and the OS controls update delivery. No room-wide rebuild or
  additional room API call. Identical state is
  deduplicated; a 31-second local recheck while a speaker or personal action
  is shown keeps the state current. Speaker identity and actionable state
  each expire after 45 seconds if the
  process cannot refresh it. Reconnect, departure, mute, silence and leave
  clear the speaker and portrait; a stale iOS activity retains only the existing neutral status.
- Lock Screen and expanded Dynamic Island prioritize the live speaker when
  there is no more urgent task. A circular portrait with a radial Ocean
  speaking ring identifies the active person (Coral for Micro-Mic, the
  current confirmed activity accent for a game action); the compact/minimal Island uses a small face
  and a truncated name or countdown. Android uses the native large icon plus
  the standard title or secondary line, preserving promoted eligibility.
  The radial mark on the Android portrait is drawn from the same level.
  Platform controls determine notification arrangement, tint and buttons;
  a custom full-width waveform would require forbidden RemoteViews for a
  promoted notification. iOS uses a pill return action, a circular leave
  action and a fuller tonal level meter. Native date-relative progress stays
  linear: Apple documents a nil custom-style fraction for date intervals,
  so a fabricated wavy fill could no longer guarantee a live countdown.
- The Speaking pill includes Live or one known active game category
  (Quick quiz, Word clue, Hot seat, Two Truths, Story Chain or Poll).
  Only the existing confirmed attention selector may add context, never
  a prompt, answer or arbitrary game name. A true personal turn outranks
  ordinary responses. Between a pending game response and a pending poll
  vote, the earlier valid deadline wins; a tie prefers the game. Unknown,
  completed, answered and expired tasks do not appear as actionable.
  An untimed response may still be opened, but has no invented countdown.
  A passive game does not interrupt the voice surface and its context
  disappears with stale speaker attribution, expiry or higher-priority
  Micro-Mic/invite. The Stage mic badge requires the pictured person to be
  the local confirmed speaker on an unmuted timed seat.
- Flutter resolves the same HTTPS or bundled stage avatar as the room UI,
  reusing the image cache, and sends only a cropped 96px PNG over the local
  channel. At most two loads and twelve session thumbnails are retained.
  Late responses cannot replace a different speaker or room. The iOS host
  compresses that image to a JPEG of at most 1,600 bytes, leaving headroom
  for the 4 KB ActivityKit state limit; the extension has no network access.
  Missing or unreadable photos fall back to initials on iOS and the standard
  app icon on Android. No new entitlements or image URL in ActivityKit state.
- Names/photos are privacy-sensitive on iOS and absent in the Android public
  notification version and critical chip. No new push fields or permission.
  The OS may coalesce activity updates; this is not a frame-rate audio meter.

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
- The card and action on a personal turn or pending response open only the
  currently confirmed activity category (poll or game). Revalidate the opaque
  room token and current action at tap time; an outdated category returns to
  the room, not an unrelated activity. The selected poll is opened directly
  even when both activities are active, without submitting anything, clearing
  the comment draft, accepting an invitation or unmuting the microphone.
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

- [LiveKit Flutter audioLevel](https://docs.livekit.io/reference/client-sdk-flutter/livekit_client/Participant/audioLevel.html):
  normalized level in four coarse bands.
- [LiveKit Flutter active speakers](https://docs.livekit.io/reference/client-sdk-flutter/livekit_client/ActiveSpeakersChangedEvent-class.html):
  use the SDK's confirmed, audio-level ordered list; keep the user-facing
  attribution stable during overlapping speech.

- [Google Material 3 Expressive research](https://design.google/library/expressive-material-design-google-research):
  meaningful contrast, hierarchy and state-led color, not decorative effects.
- [SwiftUI progress style fraction](https://developer.apple.com/documentation/swiftui/progressviewstyleconfiguration/fractioncompleted):
  nil for date-relative intervals; preserve the native timer.
- [SwiftUI timed ProgressView](https://developer.apple.com/documentation/swiftui/progressview/init(timerinterval:countsdown:label:currentvaluelabel:)):
  use native time-based progress with a confirmed interval.

- [Apple Live Activities HIG](https://developer.apple.com/design/human-interface-guidelines/live-activities):
  one glanceable activity, useful controls, no duplicate alerts.
- [ActivityKit ContentState size limit](https://developer.apple.com/documentation/activitykit/activityattributes/contentstate):
  bounded portrait bytes leave margin below the 4 KB maximum.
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

## Engagement screenshot fixtures

Run `flutter test --dart-define=SADA_ROOM_SCREENSHOTS=true test/room_preview_capture_test.dart --name "room activity"`
to render all six real inline demo room activity routes on both platform
variants. Material glyphs are loaded from the actual bundled font; system
typefaces are substitutes and some emoji may differ. Artifacts are under
`build/room-screenshots`. WidgetKit/Android OS Live Activity design previews
are illustrative, not device screenshots.

## Framework-first implementation boundaries

- Dart uses the existing LiveKit active-speaker event and sampled audio level,
  existing room attention/publication state, records, `Timer`, and
  `MethodChannel`. There is no second audio engine, polling transport,
  background service or synthetic waveform.
- Flutter's `ImageProvider`, standard image cache and `paintImage` perform
  image resolution and BoxFit.cover painting. The remaining bounded bitmap
  encoding exists only to fit ActivityKit state; iOS uses
  `UIGraphicsImageRenderer`, `UIImage.jpegData` and Foundation `NSCache`
  for repeated portrait updates. The cache is cleared at room end.
- Native SwiftUI uses `ActivityConfiguration`, `DynamicIsland`,
  `Text(timerInterval:)`, `ProgressView(timerInterval:)`, semantic
  `Label`/`Link`, environment accessibility values and standard spring
  transitions. One typed game table supplies the icon, action and theme role.
  A small radial Shape and scalar level bars remain custom solely because
  the requested SadaFM voice ring has no native equivalent.
- Android uses the platform `Notification.Builder`, foreground playback
  service, chronometer, native actions, drawable color resources and one
  `Handler` expiry callback. The typed game table and pure expiry function
  keep the action deadline/speaker freshness rule in one place. The only
  custom drawing is the voice ring on the standard large-icon bitmap.
