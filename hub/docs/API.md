# DisplayPilot Hub API v1

All JSON APIs are under `/api/v1`. Browser-admin writes require a valid admin
session, exact `Origin`, CSRF cookie, and matching `X-CSRF-Token`. Admin reads
require the session. Native device calls use `Authorization: Bearer dph_…`.
Known API errors have the stable shape `{ "error": "code" }` and never echo
credentials, pairing codes, or raw tokens.

## Initial setup

`POST /setup` requires `{ email, password, setupToken }` plus the normal Origin
and CSRF contract. The 256-bit setup token is generated once in the protected
media volume and must be read by the host operator with the documented Compose
command. It is never returned by an HTTP endpoint or written to logs and is
deleted after the singleton administrator transaction succeeds. Later setup
attempts return `409` regardless of the supplied token.

The browser serializes setup, login, and logout submissions and disables their
fields while the request is active, preventing duplicate setup transactions or
avoidable rate-limit consumption. Because the application route itself lives in
the URL fragment, the visible skip link cancels native fragment navigation and
focuses `#hub-main` directly instead of feeding `#hub-main` into the hash router.

## Pairing and devices

- `POST /pairing-codes`, admin write: returns an eight-character code and its
  expiry. Codes live for five minutes by default, at most fifteen, are hashed,
  and can be consumed once.
- `POST /pairing/exchange`, rate limited, body:
  `{ code, deviceIdentifier, displayName, appBuild, existingDeviceToken? }`.
  Returns `deviceToken` exactly once. A new identifier needs no prior token;
  reclaiming an existing identifier requires one of that device's still-active
  tokens and then revokes its old tokens atomically.
  Exchanges are serialized; pairing-code, device, and continuity-token checks
  share one locked transaction, so replays and revocation races fail closed.
- `GET /devices/self`, device bearer: validates the current device token and
  returns its non-secret device record. A revoked token receives `401`; the
  native client then removes its stale Keychain credential and requires a new
  pairing code.
- `GET /devices`, admin read; `DELETE /devices/:deviceID`, admin write.

## TUS 1.0 upload subset

The core, creation, expiration, checksum, and termination extensions are
implemented. `OPTIONS /uploads` advertises limits and `sha1,sha256` checksum
algorithms. Every non-OPTIONS request requires `Tus-Resumable: 1.0.0`.

Device creation uses `POST /uploads` with:

- `Authorization: Bearer dph_…`
- `Upload-Length`
- `Upload-Metadata` containing base64 `filename` and `filetype`; filename must
  end in `.dpvideo`, and type must be
  `application/vnd.displaypilot.dpvideo+zip` or `application/zip`
- `Idempotency-Key`, 16–128 safe ASCII characters

The `201` response includes `Location`, offset zero, and expiry. Repeating the
same device/key/metadata returns the same resource; changing length or metadata
with that key returns `409`.

The administrator web application uses the same endpoints without an
`Authorization` header. In that mode the HttpOnly admin session owns the upload
and every create/PATCH/DELETE request also requires the normal Origin and CSRF
contract. Idempotency is scoped to `(owner kind, owner ID, key)`, so an admin and
a paired device cannot collide.

The first successful import records the upload owner for the stable `videoID`.
A paired device may publish later revisions only for videos created by that
same device; it cannot replace another device's or an administrator's video by
choosing its UUID in a package. The administrator may import a revision for any
video. Trashed videos reject new package revisions until restored.

Use `HEAD /uploads/:uploadID` to obtain `Upload-Offset`, `Upload-Length`,
metadata, expiry, and state. Completed sessions also return
`Upload-Complete: 1` and `Video-ID`, which lets a client recover when the final
PATCH response was lost. `PATCH` requires
`Content-Type: application/offset+octet-stream` and the exact current
`Upload-Offset`. Bytes stream to a temporary chunk, optionally validate
`Upload-Checksum`, fsync, then append and compare-and-set the persisted offset.
A mismatch never advances the offset. `DELETE` terminates an unfinished upload.
Offsets and ownership live in PostgreSQL, while partial bytes remain in local
media storage. After a browser or API restart, `HEAD` returns the durable
offset. Browsers deliberately do not persist file handles: the web UI stores a
non-secret upload fingerprint and idempotency key before sending the creation
request, then asks the administrator to select the same name/size/mtime file
again before resuming. Retrying after a lost creation response therefore
resolves the original server resource instead of reserving a second upload.
The checkpoint also retains the bounded filename and length needed to resolve
and terminate that idempotent resource after a browser reload even before the
file is selected again. Each HEAD response replaces the local offset with the
durable server value. File replacement is disabled while bytes are moving, and
discard is serialized so overlapping clicks cannot leave a ghost UI state or
an invisible active reservation.

At API startup, any session left in `validating` by a stopped process is reset
to `uploading` without changing its durable offset. When that offset already
equals `Upload-Length`, the owner sends an empty, checksummed final PATCH; the
server revalidates the complete part and atomically promotes it. This recovery
is safe for the documented single-writer media-volume deployment.

Creation atomically enforces global and per-owner active-session and reserved
byte ceilings plus the media free-space floor. PATCH handling uses non-queueing
global/per-owner body slots and a separate validation semaphore; overload
returns `429`/`503` with `Retry-After`. The HTTP server also applies a bounded
whole-request receive deadline. Before reading a PATCH body, the server reserves
its maximum temporary chunk under a short global capacity mutex, then streams
the attacker-paced body outside that mutex. The durable local append re-probes
capacity while accounting for every active upload's remaining bytes and other
transient reservations. Maintenance terminally claims expired sessions
before removing part files and retries failed removals on a later sweep.

## `.dpvideo` package v1

The archive must contain only manifest-referenced files and, at minimum:

- `manifest.json`, `checksums.json`, `video.mp4`
- `transcript.json`, `chapters.json`
- at least one `captions.<language>.vtt`, `chapters.vtt`
- `poster.jpg` or PNG and at least one image under `thumbnails/`

`manifest.json` uses `schemaVersion: 1`, stable UUID `videoID`, positive source
revision, title/description/language/duration/export/app-build metadata, and a
`files` object containing every reference. Transcript and chapter documents use
schema version 1 and integer millisecond ranges. Chapters must be sorted and
non-overlapping; all ranges must fit the final duration.

`checksums.json` is `{ "algorithm": "sha256", "files": { … } }` and must
cover every archive file except itself, with no missing or extra names. Duplicate,
absolute, parent-relative, backslash, NUL, encrypted, symlink/special, excessive,
or unreferenced entries are rejected. A full entry-directory preflight reserves
the declared expanded bytes plus bounded filesystem overhead before extraction
writes anything. Declared and streamed byte limits are both enforced, including
compression ratio for every non-empty entry. Posters and
thumbnails additionally have independent encoded-byte, dimension, pixel-count,
and actual JPEG/PNG-type limits; VTT assets use the metadata byte ceiling.
Caption-track, transcript-segment, and chapter-marker counts have independent
configured ceilings. Any
failure removes staging and creates no visible media revision.

## Videos, edits, search, and trash

`GET /videos?offset=0&limit=24` returns active videos plus
`page: { offset, limit, total, hasMore }`; `trash=true` selects trashed videos.
Each item has an authenticated poster URL. `GET /videos/:videoID` returns
`ETag: "dpvideo:<videoID>:<contentRevision>"` and the current transcript,
chapters, and media descriptors. `GET /videos/:videoID/revisions?offset=0&limit=50`
returns a bounded immutable revision page plus
`page: { offset, limit, total, hasMore }`, without storage paths.

The player exposes every transcript/chapter through keyboard-operable previous
and next pages while rendering at most 250 transcript segments and 100 chapters
at once. Playback automatically follows the active page. This applies equally
to administrator and public-share views, so a valid near-limit package cannot
create a 200,000-node timeline DOM.
Transcript/chapter editors also render bounded pages and materialize sparse
edits only on save. The player attaches only the selected caption track through
a bounded language selector.

Authenticated `media`, `poster`, `chapters.vtt`, and `captions/:language`
subresources support `Accept-Ranges: bytes`, a single normal/open/suffix range,
`If-Range`, `ETag`, `206`, and a bounded `416` response. Paths are resolved only
from the already-validated current manifest and are containment-checked again
at read time.

`GET /videos/:videoID/export/video.mp4` downloads the current immutable media
revision, and `GET /videos/:videoID/export/metadata.json` downloads the current
Hub-edited title, transcript, chapters, revision metadata, and non-secret share
records. Both are admin reads, work for trashed videos until permanent deletion,
and need only the administrator session.

The following writes require that exact ETag value in `If-Match`; missing is
`428`, stale is `409` with the current ETag:

- `PATCH /videos/:videoID/metadata` with any of `title`, `description`, `language`
- `PUT /videos/:videoID/transcript` with `{ segments: […] }`
- `PUT /videos/:videoID/chapters` with `{ chapters: […] }`

The browser keeps editor failures inside the active metadata, transcript, or
chapter dialog, translates invalid timeline ranges into actionable messages,
and serializes saves so a double submit cannot race the same ETag.

`GET /search?q=…` returns metadata, transcript, and chapter matches with
`startMs` and `/#/videos/<videoID>?t=<seconds>` deep links. The seconds value
retains the source timestamp's millisecond precision instead of rounding a
search hit down to the previous whole second. The browser renders this returned
deep link as a real anchor so it can be copied or opened in a new tab while
retaining its timestamp. Both the authenticated and public player expose a
copy action that builds an absolute deep link from the current playback time;
if Clipboard access is unavailable, the URL remains visibly selectable.
Changing the search query immediately removes results from the previous query
and keeps the loading state active across debounce and request completion, so a
stale transcript hit cannot be opened under a different visible query.
Re-uploading the same
`videoID` increments its media revision, replaces current imported content, and
keeps its stable identity and shares.

`DELETE /videos/:videoID` with `If-Match` moves it to trash and sets a default
30-day `purgeAfter`. `POST /trash/:videoID/restore` also requires `If-Match`.
Permanent `DELETE /trash/:videoID` requires both the displayed item's
`If-Match` and body `{ "confirmVideoID": "<same UUID>" }`; no wildcard or stale
confirmation is accepted. The browser serializes restore/delete mutations,
keeps recoverable delete failures inside the confirmation dialog, and refreshes
the trash list after a stale ETag or an entry removed by another administrator.
Permanent deletion shares the media mutation lock with upload promotion and the
orphan sweep. Once the database transaction removes the video, the API returns
success even if an individual filesystem removal is temporarily unavailable:
the surviving directory is unreferenced and the bounded maintenance sweep
retries physical removal. It never reports a reversible UI failure after the
database deletion has already committed.
The non-overlapping maintenance worker permanently deletes elapsed `purgeAfter`
records and their revision directories. Its default interval is six hours.

## Shares

`POST /videos/:videoID/shares` accepts optional `password` and RFC 3339
`expiresAt`. It returns the raw `dps_…` token once. Only its SHA-256 hash and an
optional Argon2id password hash are stored. Listing never returns either hash.
Admin login and public share-password access share one non-queueing API-process
verification budget. When all Argon2 slots are active, either path returns
`429 password_verification_busy` with `Retry-After: 1` before starting another
native verification.

The administrator UI serializes share creation and revocation so a double
submit cannot create a valid but undisplayed raw token. It captures the form
before awaiting, keeps failures in the open dialog, and waits for the refreshed
share inventory before accepting another mutation.

Public metadata access uses `POST /public/shares/access` with the raw token in
`Authorization: Share dps_…` and optional `{ "password": "…" }`. Expired,
revoked, trashed, unknown, and bad-password access fails closed. Existing shares
resolve the current media revision of their stable `videoID`.

The successful response sets a 12-hour HttpOnly, SameSite=Strict cookie scoped
to `/api/v1/public/shares/<shareID>` and returns public media descriptors. The
cookie is an opaque grant; only its SHA-256 hash and expiry are persisted in the
Hub database. Public
media endpoints re-check share revocation, expiry, and trash state for every
request and implement the same Range behavior as administrator media. A normal
API-container restart therefore preserves an unexpired playback session, while
share revocation, share/grant expiry, trash, or database restore to an older
snapshot still fail closed. If an in-flight browser range request was interrupted
during the restart, the visible player recovery action reloads the same media at
the last confirmed playback position.

The public player stores an error code rather than a pre-translated message, so
switching DE/EN rerenders the current authorized view without repeating a
password-protected access request or discarding its loaded metadata.

## Maintenance

The maintenance service starts with the API, runs immediately and then at
`HUB_SWEEP_INTERVAL_SECONDS`, never overlaps itself, and stops with the Fastify
lifecycle. A run processes at most 500 elapsed-trash records, with later runs
draining any remainder. In addition to elapsed trash it removes unreferenced entries older
than `HUB_ORPHAN_GRACE_SECONDS` from `staging/`, `upload-chunks/`, and revision
directories. Enumeration is streamed and PostgreSQL is queried for each
candidate immediately before deletion. That reference decision and removal use
the same short process lock as revision rename/database promotion, keeping
memory bounded while preventing a newly promoted directory from being mistaken
for an orphan.
