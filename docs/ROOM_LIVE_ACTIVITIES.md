# Native room Live Activities

One device-local system surface follows an authenticated, connected voice room.
The preview/test fixture routes do not publish fake audio sessions to the OS.
Existing in-app room return bars, audio lifecycle and backend contracts stay
unchanged.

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
- No room title, participants, room/account identifiers, invitation note, game
  prompt, chat or access token is sent to the system surface. Android redacts
  even the status on private lock screens. English, French and Arabic resources
  use native localization and platform text layout.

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
- The current implementation is **local ActivityKit**, not APNs remote Live
  Activity delivery. LiveKit events update it while the app session runs.
  Sleeping or terminated clients cannot guarantee immediate server-side
  end/turn updates. A future remote update contract would require private
  per-activity token registration, explicit ownership/expiry/revocation and
  APNs update/end delivery; no new unverified endpoints were introduced.

## Official guidance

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
