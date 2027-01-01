# Contract gaps and release blockers

The mobile client contract checks use user-service revision `273203c125a42b23b7ce726a2d34ad57e754f25f` and live-communication-service revision `d145fa8e4d72d61ac211bcfba08dcee34063d731`, including the DTOs and authorization behavior used by current flows. The production gateway and service health endpoints have been checked, but native Auth0 client authorization, Firebase/APNs setup and an authenticated staging account still require verification. Local mocks and Android emulator runs do not establish staging behavior. Use test accounts and non-production environments only.

| Feature | Existing starter | Required before production |
|---|---|---|
| Auth | Auth0 native login, credential restore/refresh, DPoP-bound API requests and logout are implemented | The native client must be authorized for the API audience; staging identity, refresh and logout behavior still need verification |
| Profiles | Native onboarding, avatar, language matrix, username availability and edits, and confirmed account deletion | Verify identity privacy, username policy and matrix constraints on staging |
| People | Authenticated search and reciprocal matchmaking, profile reads and connection lists, and visibility-filtered single/batch room presence with direct room entry | Staging verification; the separate batch-profile lookup has no current caller because list/search and live-room snapshot responses include the summaries used by mobile |
| Connections | Authenticated follower/following lists, follow/unfollow, block management, and per-follow live alerts | Follow and block actions reconcile an ambiguous response with current server evidence rather than repeating the write. Unblocking remains idempotently retryable because the capped block list cannot prove absence. Verify privacy, delivery and pagination on staging |
| Rooms | Native discovery uses keyset HTTP pages merged with realtime updates; creation, durable invitations, host settings, handoff, end-room and host idle keepalive (server-provided 5m/10m offers and exhausted state) use the live services | Staging; the local service filters personal bans after cursor generation, which can misalign `content` and `cursors` |
| Session | Muted LiveKit join, app-scoped media, joined snapshot reconciliation, leave, host handoff, cursor-paged audience and host/moderator kick/ban | Reconnect starts a fresh snapshot immediately; obsolete responses cannot restore permissions or clear a newer request. Staging and physical-device lifecycle verification |
| Stage | Role-aware queue, seat, invitation, moderator, mute, Micro-Mic timing/extension and targeted invite responses, adaptive network mode, and native-language context from participant snapshots | Staging and device permission verification |
| Room chat | Server-backed text, reactions, topic/pin and host/moderator moderation | Staging/realtime verification. Reply context uses the joined snapshot's latest 50 comments. The separate history route repeats that window and exposes no older cursor. Correction/GIF authoring is exposed (GIF requires configuration) |
| Engagements | Server-backed activities, guesses, story lines, polls, authorable word chains, ready-made quiz chains with server-driven advancement, server-ranked standings and consent-filtered completed story copy | Two Truths supports both immediate authoring and the waiting-round statements route; staging/realtime verification |
| Notebook | Server-backed list, save, edit, review and removal; limits match the DTO and local duplicate checks preserve existing notes | Cross-device duplicate save can overwrite metadata: the current upsert finds by word and updates the existing row even when the request used a different ID. The client preflight is not atomic; backend create-if-absent or explicit conditional update is required. |
| Achievements | Reads progress and badges from the live service; no local earning calculation | Staging verification |
| Preferences | Server-backed theme, language, privacy, notification settings (including private-message and request alerts) and reset | Verify default DTO and ETag behavior on staging |
| Notifications | Server-backed inbox, unread count, read/delete and SSE replay | Native FCM token registration/revocation is client-wired; actual app options, signed APNs configuration, foreground/background/terminated delivery and account-switch staging/device evidence remain required. The audited User Service `273203c` contains [merged PR #35](https://github.com/med-builds/SadaFM-user-service/pull/35), which sends generic native OS-visible DM alerts without sender name or message preview. Web delivery remains data-only. Verify deployed staging revision, full backend transport tests and real device delivery; do not reimplement the merged contract. |
| Private chat | Native authenticated REST, requests, texts/replies, corrections, configured GIFs, room invites, reactions, edits/delete, report, read, mute/archive and shared SSE reconciliation | Inbox pinning matches the web’s device-local preference, not a server endpoint. Whole-conversation deletion is not exposed by the audited web or user-service contract. Native foreground voice-note recording/playback and read-only message context are client-wired; cross-client codec compatibility, native notification delivery, device/staging safety and cross-account authorization verification remain gates |

All 145 controller routes are classified in API_COVERAGE. 135 operations are client-wired, five use an existing alternative route, and five are server-only. Social lookup and waiting-round Two Truths statements are wired. Alternative routes are not separate mobile release requirements. None of the 135 client operations is authenticated staging-verified.

Additional UI not backed by the supplied map: private audio calls, a browsable remote activity catalogue, standalone report endpoints, and cross-user badge progress. Verify elsewhere or explicitly defer; do not make unsupported buttons appear operational. The verified room-comment translation route is wired, but returns an unavailable result without a configured provider. The desktop screenshot is a visual reference, not evidence that every displayed action has a backend route. A production release requires a signed-off gap list; unsupported features must be disabled or absent rather than silently simulated.

## Additive backend draft contracts

The current audited main-branch inventory remains 145 routes. The two
unmerged backend PRs introduce additional guarantees; this Flutter branch now
consumes them conditionally and retains the existing legacy behavior when they
are absent.

- User service draft #36: private owner profile responses carry a revision token.
  PATCH compares it under the profile lock. Language mutations send the
  observed role and level; notebook saves use create-only and edits send the
  fresh entry revision. Exact caller-owned `GET /api/v1/users/{userId}/block`
  resolves both positive and negative block state after an ambiguous response.
  This new route is draft-only and does not change the main-branch inventory.
- Live communication draft #21: discovery produces aligned visible cursors
  after bans. Joined snapshots expose the caller's own unexpired
  `engagement.microMicInvite` (explicit null when absent); the mobile client
  ignores an obsolete snapshot if a newer realtime invite arrived meanwhile.
  No separate polling route or extra normal-path network request is needed.

Both drafts require actual PostgreSQL/Redis HTTP integration verification before
merging or deploying. No production service or database was changed. The
client cannot claim the stronger atomic guarantees on a legacy deployment.
The owner profile revision protects full profile PATCHes; the separate language
contract checks role and level inside the current transaction.

## Remaining production gates

- Run the full backend build and database-backed integration suite on an
  available runner, apply/review the notebook revision migration in staging,
  and verify end-to-end rollout compatibility.
- Perform authenticated Android/iOS device journeys, including a lost response,
  simultaneous edits from two clients and reconnect with a pending invitation.
  For DM push, confirm the staging image and native Firebase/APNs setup first,
  then use two disposable staging accounts to verify request/message alerts,
  generic lock-screen copy, cold-start and warm taps, and safe account switching.
- Room chat exposes the latest 50 comments only. Older-history pagination and
  reply context outside that window still need a service contract. Translation
  remains provider-dependent; private audio calls and standalone report
  endpoints remain outside the verified contract.
