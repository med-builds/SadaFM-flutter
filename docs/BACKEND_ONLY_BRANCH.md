# Backend-only Flutter build

This branch contains one app entry point, one authenticated router and the
existing API integrations for both SadaFM services. The offline demo source,
APK workflow and sample data remain in main; they are not part of this app.

- Account gate: Auth0 native DPoP session and server profile. No signed-out sample room can be joined.
- Rooms, stage, comments, Micro-Mic, moderation and activities: existing Live Communication Service API, SSE and LiveKit snapshots.
- People, follows, profile, preferences, private messages and alerts: existing User Service API, notification stream and authenticated account state.
- Game scores, votes, membership and message delivery remain server-authoritative.
- People identity and visibility-filtered room presence load independently.
  Reconnection revalidates loaded presence batches; joining from a person’s
  card verifies their current room first. Profile mutations and reconciliation
  are scoped to the authenticated client that started them.
- Room discovery, invitation availability, notifications and room snapshots retry
  transient transport/gateway failures with bounded backoff; authorization and
  invalid response failures stop rather than repeatedly requesting the backend.
  A stale pre-reconnect snapshot cannot restore permissions. A failed snapshot
  stops microphone capture; recovery requires a fresh explicit unmute.
  On directory reconnect, previously loaded REST pages are revalidated;
  unconfirmed rooms do not expose Join or stale attendance counts.
- Alerts follow the latest server cursor chain after reconnect and automatically
  re-load previously requested history; revoked access hides cached notices.
  Account preferences serialize writes per client and reject stale read responses.
- Native push registration handles token rotation during in-flight requests.
  Revocation intent is stored before DELETE and restored after process death;
  retries cannot silently re-enable a disabled device. Queued actions belong to
  the account binding that requested them.
- Notebook refreshes on foreground and pull-to-refresh. Duplicate saves from one
  client coalesce, and ambiguous writes are checked against server state;
  edits pre-read the current entry to preserve other-client notes and review
  history, and conflicting edits are refused. The current User Service
  (273203c) implements PUT upsert by word and provides no atomic
  create-if-absent or conditional edit contract. Simultaneous cross-device
  writes still require server support for a full concurrency guarantee.
- Achievements read the current server response (Live Communication Service
  d4b33a1); retained profile and progress routes revalidate on return and
  foreground, without refreshing for every room event.
- Live room Micro-Mic events use epoch-millisecond expiry on the current Live
  Communication Service (d4b33a1). Received invites use server time, reject
  duplicates, and survive same-room reconnect while responses stay gated by
  a fresh snapshot. Invitations missed entirely during disconnection still
  require an authenticated server replay/read contract.
- The room comment API stores a bounded latest window (no older cursor).
  When the retained window advances beyond the reading anchor, Flutter shows
  available current comments rather than an empty deferred feed or locally
  retained, potentially deleted history. The 500-unit content limit and
  mention spans follow the Java DTO's UTF-16 contract. Ambiguous sends
  reconcile only with a unique matching comment in a fresh server snapshot;
  exact cross-device idempotency still requires an API request ID.
- Bundled authored conversation and game packs are real selectable content, not fabricated participant state. Welcome portraits are decorative brand artwork.
- Tests use controlled service responses in test/; they are never bundled. Offline preview-specific suites remain on main; live and shared-widget tests stay here.

The production gateway https://sadafm.com forwards to the current Heroku
services and matches both backends' checked-in DPoP origin allowlists. Use
config.production.example.json as a template for your untracked config.
Supply the existing native Auth0 client ID through AUTH0_NATIVE_CLIENT_ID;
the SPA's public client ID is not a substitute. These build-time values are
public application configuration, not private credentials. The optional
FIREBASE_* fields in the template can also be supplied as matching GitHub
repository variables for Android/iOS build jobs. Without valid platform
values, the app uses in-app SSE and native push stays unavailable. APNs
signing and delivery still require signed-device verification.

Verification is separate from authenticated deployment: both raw Heroku health
endpoints returned HTTP 200; both protected direct and gateway endpoints
returned HTTP 401 without a token. No authenticated production write or
physical-device login was performed. Do not advertise a release as end-to-end
verified until the native registration and real account flow pass.

### Room invitation eligibility

Verified against live service `d4b33a1` and user service `273203c`. The invite picker checks the search results in one authenticated `POST /voice-rooms/{roomId}/invite-candidates` request, excludes self, and only offers backend-approved recipients. Previously claimed and privacy-restricted recipients are not offered on fresh search. A typed duplicate response confirms an existing room invite; a typed privacy or ban refusal disables the affected row without exposing the recipient's settings. Other failures remain retryable and never imply delivery. The send operation still revalidates on the server; local tests are not staging evidence.

### Audience pagination and post-mutation snapshots

The live service at `d4b33a1` pages listeners by their mutable Redis presence rank; the cursor is the final returned user ID, and a missing cursor returns an empty terminal page. It does not expose a stable roster revision or global audience search on main. The app preserves loaded pages across comment/activity updates, but invalidates them when the confirmed audience or stage roster changes, when the backend emits presence/profile changes, or on reconnect. In-flight old pages cannot repopulate a new roster; repeated/incomplete cursors offer a first-page reload, without losing the typed filter. Partial search results are labelled as such. Unauthorized page responses hide cached rows and revalidate the room session. This improves consistency without inventing stable server-side pagination; membership can still change between backend page reads.

Room mutations now wait for a read started after the mutation, sharing one trailing snapshot rather than accepting an older in-flight response as confirmation. In particular, a committed Micro-Mic acceptance whose response is lost is reconciled before the action completes. Backend and main branch remain unchanged.

### Ordinary stage offers and unversioned activity deletion

The live service at `d4b33a1` includes `StageInviteInfo.inviteId`, recipient, optional inviter and an ISO expiration in the joined snapshot. The Flutter dialog is keyed to that identity; replacing an offer dismisses the old dialog and allows the new offer to be opened. The countdown uses the server clock, and a refresh is scheduled on the known deadline even if the dialog is not open. Accept and decline both revalidate the original identity and current permission before calling the existing routes. Lost responses reconcile the confirmed seat or absence of a pending invite. Accepting never starts local microphone capture.

The stage accept/decline routes and the generic activity DELETE do **not** accept an expected invitation/activity ID. The client re-reads immediately before these writes and refuses actions whose target changed; a concurrent replacement between the read and write remains a server-side contract gap. No fake token, body field, or new endpoint was introduced. Full atomic protection would require the service to compare the expected ID in its existing atomic operation.

The service also replaces its game or poll slot when starting a new activity or opening a poll. Flutter now checks that the relevant slot is still available after a fresh snapshot before sending a launch. This protects against a stale editor without discarding drafts, but a separate client can still race the read/write gap; atomic create-if-empty needs service support.

### Timed activities and input constraints

The live service at `d4b33a1` validates Java UTF-16 sizes and visible single-line content. Activity forms, story lines and word guesses now share the grapheme-safe UTF-16 formatter used for comments. The native counter displays the actual transport units near the limit; the visible-text check also rejects filler-only text and control-only drafts. The backend still owns canonical Unicode NFC normalization and sanitization, so the client does not rewrite user drafts. Hot Seat offers only the supported 60–300 second duration range; quiz/word use 15–300 seconds, and polls 15–600 seconds.

Timed poll and quiz actions use the synchronized server clock. On a missed realtime timer event the client coalesces an immediate snapshot refresh and at most one trailing retry per deadline; it does not send a reveal, close, or advance mutation. A poll vote can receive HTTP success after its deadline without being recorded. The client reports confirmation only when the fresh, authenticated snapshot contains that vote or quiz choice, including recovery after a lost response. Word Clue and Hot Seat countdowns remain host-paced, as their service contract differs from the hard poll/quiz timers. Native/staging delivery remains unverified.

### Profile draft safety and onboarding validation

The user service at `273203c` applies PATCH fields independently; null fields are unchanged and empty lists/empty timezone strings explicitly clear values. Flutter now records the original editor baseline (including route restoration), compares a fresh authenticated read before saving, and sends only intentional differences. Unrelated remote edits survive; same-field conflicts require the person to use the latest values or retain their own changed fields before another save. Availability and timezone are treated as one logical setting. A lost PATCH response is reconciled using only fields actually sent, and an avatar response with a mismatched identity cannot replace the created profile. This is a client-side safeguard, not an atomic compare-and-swap; simultaneous writes after the fresh read still require server versioning to guarantee conflict protection.

Onboarding and profile editors also use the shared Java UTF-16 limit formatter and visible-text checks. Name is limited to 50 units and bio to 300, while Arabic, emoji and active IME composition remain supported. The server still owns final text normalization. No user-service changes, migrations or production writes were made.

### Solo host keepalive (live service d145fa8)

The server's room events now include the next extension duration and signal
when none is left. The native client shows the provided duration, handles a
legacy missing field, rejects malformed or obsolete targeted warnings, and
prevents an exhausted extension request. The 204 acknowledgement is not proof
of granted time: the service still owns closure and resets its extension counter
when another participant joins. No new endpoint, client timer or fake lease.
