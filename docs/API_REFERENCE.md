# Audited API route inventory
Source: current Java controller mappings at user-service `273203c125a42b23b7ce726a2d34ad57e754f25f` and live-communication-service `d4b33a1ede3b4e65d744d4f4882da896734810fd` (28 December 2026). Each method/path is counted separately. All 145 routes are classified in API_COVERAGE.csv and API_COVERAGE.json: 135 client-wired, five covered by alternative routes, five server-only. This is a source-level inventory, not an OpenAPI definition or staging verification. The release gate remains fail-closed.

## Identity
| Method | Path | Contract |
|---|---|---|
| POST | `/api/v1/users/me` | Create profile; displayName, nativeLanguage, gender required; username optional; 201 |
| GET | `/api/v1/users/me` | Owner profile, including username, interests, learning objectives, availability and timezone; optional utcOffsetMinutes (-840..840) includes server daily discovery |
| PATCH | `/api/v1/users/me` | Partial profile edit; username uses the 3–30 lowercase handle rule and server change interval; supplied `learningLanguages`, `interests`, `learningObjectives` and `availability` lists replace their stored values. Interests cap at 8, objectives at 4 and availability at 28 ISO weekday/slot entries. Omitted fields are preserved; empty lists clear a field. An empty timezone clears it. |
| DELETE | `/api/v1/users/me` | Idempotently delete the owner profile and related data; Auth0 identity deletion is best-effort and server-configured; 204 |
| GET | `/api/v1/users/username-available` | Authenticated username query; returns `username` and caller-specific `available`; 3–30 lowercase letters, digits, underscore or dot |
| GET | `/api/v1/users/{userId}` | Public profile; expand=socialStats; omit gender; returns public interests, learning objectives, availability and timezone. A signed-in viewer may receive their own match explanation. |
| POST | `/api/v1/users/batch` | Up to 500 IDs |
| GET | `/api/v1/users/search` | Prefix q max 50 UTF-16 units; size 1–50 default 20 |
| GET | `/api/v1/users/explore` | Optional q max 50 UTF-16 units; filter and paired cursor |
| GET | `/api/v1/users/matchmaking` | nativeLang, learningLang, size 1–100 default 20; paired afterCreatedAt and afterId; includes server-scored `matchExplanation` reason codes and values |
| GET | `/api/v1/users/me/languages` | Owner language matrix with native languages and learning proficiency; read before changes or when profile summary is incomplete |
| GET | `/api/v1/users/{userId}/languages` | Public language matrix with native languages and learning proficiency; fetch only when public profile matrix is incomplete |
| POST | `/api/v1/users/me/languages` | Add/update entry; at most two learning languages, configurable total (default 20); upserts may change language type; returns authoritative userId and matrix |
| DELETE | `/api/v1/users/me/languages/{languageCode}` | Remove listed language; primary native language protected, secondary native rows removable; returns authoritative userId and matrix |
| PUT | `/api/v1/users/me/avatar` | Authenticated raw JPEG/PNG owner upload |
| GET | `/api/v1/users/{userId}/avatar/{version}` | Anonymous versioned avatar; current immutable; older resolves current short cache |

The owner GET/POST/PATCH requests opt into daily discovery using the local UTC offset. The Rooms banner uses server cards for the current local date first, including activity cards with English display text and a different practice-language creation action. “Another idea” rotates through the returned cards before local curated suggestions. The mobile language manager uses complete profile language data, rechecks a pending action against the owner matrix, and applies the returned matrix instead of reloading the entire profile. It does not offer native-language conversion or deletion. Its preflight is **not** an atomic conditional write: the backend would need expected role/level or a version to close a cross-device race between read and write.

## Social
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/users/{userId}/follow/live-notifications` | Read caller-specific `muted` state for a followed member |
| PATCH | `/api/v1/users/{userId}/follow/live-notifications` | Body `{"muted": boolean}`; update is 204 |
| POST | `/api/v1/users/{userId}/follow` | Follow/unfollow; no self follow |
| DELETE | `/api/v1/users/{userId}/follow` | Follow/unfollow; no self follow |
| GET | `/api/v1/users/{userId}/followers` | Zero-based offset page, newest first |
| GET | `/api/v1/users/{userId}/following` | Zero-based offset page, newest first |
| GET | `/api/v1/users/{userId}/social` | Counts and caller relationship; refresh owner counters in place on Profile visibility/reconnect or relationship events |
| POST | `/api/v1/users/{userId}/block` | Block/unblock |
| DELETE | `/api/v1/users/{userId}/block` | Block/unblock |
| GET | `/api/v1/users/me/blocks` | At most 500 IDs |

## Preferences
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/users/me/preferences` | ETag; If-None-Match; 304; private cache keyed by principal |
| PATCH | `/api/v1/users/me/preferences` | Merge Patch or application/json |
| DELETE | `/api/v1/users/me/preferences` | Reset defaults; returns the reset preference DTO and fresh ETag |

## Notifications
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/notifications` | Paired cursor; size 1–50 default 20 |
| GET | `/api/v1/notifications/unread-count` | Authoritative unread count |
| PATCH | `/api/v1/notifications/{id}/read` | Mark one read |
| POST | `/api/v1/notifications/mark-all-read` | Legacy bulk read; preserve history |
| POST | `/api/v1/notifications/mark-read-through/{throughId}` | Mark the caller’s inbox through its loaded snapshot anchor; newer alerts stay unread |
| DELETE | `/api/v1/notifications/{id}` | Delete one |
| DELETE | `/api/v1/notifications` | filter all/unread/live/social |
| GET | `/api/v1/notifications/stream` | Authenticated SSE; Last-Event-ID replay up to 100 missed inbox rows |
| POST | `/api/v1/notifications/push-subscriptions` | Register FCM token for authenticated caller; JSON token (10–4096 characters, FCM token alphabet), optional platform (max 24); 204 |
| DELETE | `/api/v1/notifications/push-subscriptions` | Revoke caller’s FCM token; JSON token body preferred to avoid URL logging; 204 |

## Discovery
| Method | Path | Contract |
|---|---|---|
| POST | `/api/v1/voice-rooms` | Create/reconcile caller single active room; visible title max 80 UTF-16 units, optional visible or empty topic max 255; 201 session |
| GET | `/api/v1/voice-rooms` | targetLanguage, size 1–100 default 20, paired cursor, expand=speakers |
| GET | `/api/v1/voice-rooms/{roomId}` | Active metadata; optional speakers |
| PATCH | `/api/v1/voice-rooms/{roomId}` | Host title/topic/stage-seat update; same title/topic limits as creation |
| DELETE | `/api/v1/voice-rooms/{roomId}` | Host closes; 204 before asynchronous cleanup |
| POST | `/api/v1/voice-rooms/{roomId}/transfer-host` | Host transfers to an active participant with `{"toUserId":"<participantId>"}`; 204 |
| POST | `/api/v1/voice-rooms/{roomId}/keepalive` | Host requests next solo idle extension during warning (5m then 10m by default; 204 does not prove a grant) |
| POST | `/api/v1/voice-rooms/{roomId}/invite-candidates` | Batch checks current room invitation eligibility (up to 100 candidate IDs) |
| POST | `/api/v1/voice-rooms/{roomId}/invites` | Participant sends durable invite; no self or banned target |
| GET | `/api/v1/voice-rooms/presence/{userId}` | Visibility-filtered presence |
| POST | `/api/v1/voice-rooms/presence/batch` | Up to 500 users |
| GET | `/api/v1/voice-rooms/feed` | SSE snapshot then open/update/close/live-stat and ping; reconnect fresh snapshot; targetLanguage, or availabilityRoomIds (up to 64 UUIDs) for authenticated exact-ID ROOM_AVAILABILITY snapshots |

## Session
| Method | Path | Contract |
|---|---|---|
| POST | `/api/v1/voice-rooms/{roomId}/participants/join` | Join/rejoin; room, LiveKit URL/token, role, publish/mute, snapshot |
| GET | `/api/v1/voice-rooms/{roomId}/participants/snapshot` | Joined; reconcile stage, queue, moderators, invites, chat/topic, activity/poll on reconnect; obsolete HTTP reads do not block a new media epoch |
| POST | `/api/v1/voice-rooms/{roomId}/participants/leave` | Joined; optional host successorUserId if others remain; 204 |
| GET | `/api/v1/voice-rooms/{roomId}/participants` | Signed-in summaries |
| GET | `/api/v1/voice-rooms/{roomId}/participants/audience` | Joined; opaque cursor; 20 per page |
| DELETE | `/api/v1/voice-rooms/{roomId}/participants/{targetUserId}` | Host kick and ban |

## Stage
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/voice-rooms/{roomId}/stage` | Stage state already covered by the participant snapshot |
| POST/DELETE | `/api/v1/voice-rooms/{roomId}/moderators/{targetUserId}` | Alias for the stage moderator routes below; mobile uses those canonical routes |
| POST | `/api/v1/voice-rooms/{roomId}/stage/join` | Eligible joined user claims seat |
| POST | `/api/v1/voice-rooms/{roomId}/stage/leave` | Vacate seat |
| POST | `/api/v1/voice-rooms/{roomId}/stage/raise-hand` | Member queue enter/leave; no host/mod queue |
| DELETE | `/api/v1/voice-rooms/{roomId}/stage/raise-hand` | Member queue enter/leave; no host/mod queue |
| DELETE | `/api/v1/voice-rooms/{roomId}/stage/raise-hand/{targetUserId}` | Host/mod dismiss |
| POST | `/api/v1/voice-rooms/{roomId}/stage/promote/{targetUserId}` | Host/mod; optional MICRO_MIC |
| POST | `/api/v1/voice-rooms/{roomId}/stage/invite/{targetUserId}` | Host/mod send/cancel ephemeral invitation |
| DELETE | `/api/v1/voice-rooms/{roomId}/stage/invite/{targetUserId}` | Host/mod send/cancel ephemeral invitation |
| POST | `/api/v1/voice-rooms/{roomId}/stage/invite/accept` | Invited listener accepts muted seat |
| POST | `/api/v1/voice-rooms/{roomId}/stage/invite/decline` | Invited listener declines |
| POST | `/api/v1/voice-rooms/{roomId}/stage/mute/{targetUserId}` | Host/mod mute/unmute present speaker |
| DELETE | `/api/v1/voice-rooms/{roomId}/stage/mute/{targetUserId}` | Host/mod mute/unmute present speaker |
| POST | `/api/v1/voice-rooms/{roomId}/stage/demote/{targetUserId}` | Host/mod step down |
| POST | `/api/v1/voice-rooms/{roomId}/stage/moderator/{targetUserId}` | Host assign/revoke; max five |
| DELETE | `/api/v1/voice-rooms/{roomId}/stage/moderator/{targetUserId}` | Host assign/revoke; max five |
| POST | `/api/v1/voice-rooms/{roomId}/stage/network-mode` | Joined low-bandwidth subscriptions |
| PUT | `/api/v1/voice-rooms/{roomId}/stage/self-mute` | Seated speaker; Hot Seat policy can forbid unmute |
| POST | `/api/v1/voice-rooms/{roomId}/stage/micro-mic` | Host/mod enable/disable |
| POST | `/api/v1/voice-rooms/{roomId}/stage/micro-mic/join` | Eligible listener joins muted |
| POST | `/api/v1/voice-rooms/{roomId}/stage/micro-mic/extend/{targetUserId}` | Host/mod extends soft pass |
| POST | `/api/v1/voice-rooms/{roomId}/stage/invite/respond` | Invited listener accept/pass targeted mic invite |

## Room Chat
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/voice-rooms/{roomId}/comments` | Joined; last 50, pinned topic, reaction and mute state; mobile uses participant snapshot chat |
| POST | `/api/v1/voice-rooms/{roomId}/comments` | Joined unmuted; TEXT/CORRECTION/GIF; visible content max 500 UTF-16 units; corrections require visible correctedContent max 500; optional tip max 200; mentions max 10; server sanitizes and normalizes; 201 |
| PUT | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/reaction` | Joined unmuted; one reaction per caller |
| DELETE | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/reaction` | Joined unmuted; one reaction per caller |
| DELETE | `/api/v1/voice-rooms/{roomId}/comments/{commentId}` | Host/mod; moderator cannot delete host comment |
| POST | `/api/v1/voice-rooms/{roomId}/comments/mute/{targetUserId}` | Host/mod chat mute |
| DELETE | `/api/v1/voice-rooms/{roomId}/comments/mute/{targetUserId}` | Host/mod chat mute |
| PUT | `/api/v1/voice-rooms/{roomId}/comments/topic` | Host/mod pinned topic |
| DELETE | `/api/v1/voice-rooms/{roomId}/comments/topic` | Host/mod pinned topic |
| PUT | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/pin` | Host/mod pinned comment |
| DELETE | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/pin` | Host/mod pinned comment |
| PUT | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/correction-resolution` | Corrected person accepts or dismisses; 204 |
| POST | `/api/v1/voice-rooms/{roomId}/comments/{commentId}/translation` | Caller-only translation; UNAVAILABLE is a normal response |
| POST | `/api/v1/voice-rooms/{roomId}/reactions` | Joined ephemeral reaction burst; 202 |

## Engagements
| Method | Path | Contract |
|---|---|---|
| POST | `/api/v1/voice-rooms/{roomId}/activity` | Host/mod except Two Truths seated author; one active activity; mode DTO required |
| POST | `/api/v1/voice-rooms/{roomId}/activity/reveal` | Authorized author or host/mod; quiz timer-only |
| POST | `/api/v1/voice-rooms/{roomId}/activity/next-turn` | Active speaker or host/mod |
| POST | `/api/v1/voice-rooms/{roomId}/activity/word-chain/next` | Host/mod advances word clue chain |
| POST | `/api/v1/voice-rooms/{roomId}/activity/word-chain/stop` | Host/mod stops chain |
| POST | `/api/v1/voice-rooms/{roomId}/activity/statements` | Complete waiting Two Truths round by matching activity ID; host/mod or eligible seated speaker; three visible statements max 140 UTF-16, odd index 0–2 remains hidden until reveal |
| POST | `/api/v1/voice-rooms/{roomId}/activity/guess` | Present participant quiz/Two Truths vote |
| POST | `/api/v1/voice-rooms/{roomId}/activity/word-hint` | Moderator hint |
| POST | `/api/v1/voice-rooms/{roomId}/activity/word-guess` | Participant guess |
| POST | `/api/v1/voice-rooms/{roomId}/activity/story-line` | Active seated speaker line; activity ID and expected turn when available |
| POST | `/api/v1/voice-rooms/{roomId}/activity/complete` | Host only; completed story with at least one contribution; body `{id}` |
| POST | `/api/v1/voice-rooms/{roomId}/activity/story-consent` | Caller contributor only; `{id, consent}` with INCLUDE_NAME, ANONYMOUS or EXCLUDE |
| DELETE | `/api/v1/voice-rooms/{roomId}/activity` | Host/mod clear |
| POST | `/api/v1/voice-rooms/{roomId}/activity/poll` | Host/mod opens two-option poll; optional anonymous and hideResultsUntilClose; client launch host-only |
| POST | `/api/v1/voice-rooms/{roomId}/activity/poll/vote` | Participant votes |
| DELETE | `/api/v1/voice-rooms/{roomId}/activity/poll` | Host/mod closes |

## Achievements
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/engagement-gamification/me` | Caller aggregate progress and badges |

## Forbidden client routes
- POST /api/v1/notifications/internal/{presence-visibility,room-invite-candidates,dispatch,chat-invitations}: service secret only.
- POST /webhooks/livekit: signed server webhook, not a mobile operation.

## Private messaging
- Direct message text uses at most 1000 UTF-16 units, corrected text 300, report reason 64. The user service currently stores single-line text, so the client replaces line breaks and tabs with spaces at submission, leaving server NFC normalization intact. Linked correction edits send only `correctedBody`; the original remains the viewer-scoped reply. Send acknowledgements must match the conversation, kind and client message ID; retries preserve the complete frozen payload.
- Private chat uses the authenticated user-service /api/v1/dm controller; the legacy unscoped reaction toggle is deliberately replaced by scoped idempotent PUT/DELETE; see the living API_COVERAGE inventory for all routes. Native room invitations use POST /api/v1/voice-rooms/{roomId}/chat-invites on the live service (a74d539), NOT room comments. Native voice-note grants and contextual history are client-wired. The context route returns the authorized anchor and surrounding messages without advancing the read cursor. Voice-note authoring uses an authenticated upload grant (contentType, sizeBytes, durationMs), an isolated signed HTTPS PUT, and the normal idempotent message send (VOICE_NOTE, mediaObjectKey, voiceDurationMs, voiceCodec). Playback uses the authenticated media-url grant followed by an isolated bounded HTTPS GET. Both use a 5 MiB / 120 second cap and native foreground audio; device and codec compatibility are not yet established.

## Notebook
| Method | Path | Contract |
|---|---|---|
| GET | `/api/v1/users/me/notebook` | Private owned entries, newest first, no-store; maximum 200 |
| PUT | `/api/v1/users/me/notebook/{entryId}` | Word required visible max 120 UTF-16, optional multiline clue max 300 and note max 500, optional category max 60 and language max 40; preserves saved timestamp on server; duplicate word may return a different existing ID |
| POST | `/api/v1/users/me/notebook/{entryId}/review` | Updated owned entry with authoritative reviewedAt timestamp |
| DELETE | `/api/v1/users/me/notebook/{entryId}` | Idempotent owned delete, 204 |

Notebook input validation, counters and keyboard composition match the DTO. Server NFC normalization remains authoritative. See CONTRACT_GAPS.md for the unresolved cross-device upsert race.

## Draft mobile concurrency and recovery capabilities

User service draft #36 advertises `profileRevision` on the owner profile. New clients send `expectedRevision` for profile PATCH, `expectedRole` and `expectedLevel` for language writes, and `createOnly` or the entry's `expectedRevision` for notebook PUT. A 409 means the server did not commit the stale edit. Flutter refreshes the current state and may retry once only for a disjoint profile change. It uses exact caller-owned GET `/api/v1/users/{userId}/block` only when the owner capability is present. Older backends keep their legacy preflight and recovery behavior.

Live communication draft #21 supplies `snapshot.engagement.microMicInvite`. The client preserves an already-known invite when older servers omit it; explicit null is authoritative unless a newer realtime invite arrived in flight. These draft contracts are client-wired and locally tested, not deployed or staging-verified.
