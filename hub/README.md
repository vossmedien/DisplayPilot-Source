# DisplayPilot Video Hub

The DisplayPilot Video Hub is the self-hosted server for DisplayPilot screen
recordings. It is free software (GPL-3.0-or-later), needs no license or account
with anyone, and works as soon as the administrator account has been created.
It provides administration, device pairing, resumable `.dpvideo` ingestion,
stable video revisions, metadata and search, unlisted shares and recoverable
deletion. It does not import or modify the DisplayPilot macOS app.

The Astro/React application provides the administrator and public playback
flows: setup/login, dashboard, searchable and paginated videos, resumable
browser import, Range-based playback with transcript/chapters, optimistic
metadata editing, revisions, unlisted shares, trash, devices, and health/storage
settings. Server-side rendering/AI and raw-project processing are outside this
Hub.

## Components

- `apps/api`: Fastify API, PostgreSQL store, ordered SQL migrations, Argon2id
  password hashing, opaque server-side admin sessions, CSRF/origin validation,
  request throttling, security headers, TUS upload state, streaming ZIP
  validation, and health/readiness probes.
- `apps/web`: responsive Astro/React Hub application with German and English UI,
  keyboard focus treatment, native dialog/player controls, and hash routes that
  keep raw share tokens out of HTTP request URLs.
- `infra/caddy`: the only edge service; routes `/api/*` and `/health/*` to the
  API and all other requests to the static web container.
- `compose.yml`: private PostgreSQL/API/web network without outbound access for
  the API, persistent database and media volumes, health-gated startup, and
  loopback-only development binding by default.

## Local start

Requirements: Node.js 24+, pnpm 11+, Docker Engine with Compose v2.

```sh
cd hub
cp .env.example .env
# Replace both password placeholders with the same long random value.
docker compose up --build --detach --wait
docker compose exec hub-api sh -c 'cat "$HUB_SETUP_TOKEN_FILE"'
```

Open `http://127.0.0.1:8890` and paste the printed one-time setup token. The API
creates that token with mode `0600` inside the persistent media volume, never
logs it, and removes it after the first successful setup transaction. That
transaction creates the singleton admin account; subsequent setup requests
return `409` even when they race. The database enforces the singleton constraint
in addition to the transaction advisory lock.

Do not use the local defaults on an Internet-facing host. Production requires:

- `HUB_DEPLOYMENT_ENV=production`
- an HTTPS canonical `HUB_PUBLIC_ORIGIN`
- `HUB_COOKIE_SECURE=true`
- a domain or HTTPS listener in `HUB_CADDY_SITE_ADDRESS`
- strong unique database credentials and host-level backup/monitoring policy

Startup fails closed when the production origin/cookie contract is invalid or
when a migration checksum drifts.

## API boundary

| Endpoint | Purpose |
| --- | --- |
| `GET /health/live` | Process liveness only |
| `GET /health/ready` | Minimal unauthenticated readiness status only |
| `GET /api/v1/system/readiness` | Admin-only database, migrations, media volume, and free-space detail |
| `GET /api/v1/version` | Release/API version and implemented capabilities |
| `GET /api/v1/auth/csrf` | Issues the HttpOnly double-submit token and returns the matching request token |
| `GET /api/v1/system/status` | Setup/authentication state for the web shell |
| `GET /api/v1/auth/session` | Current authenticated admin session |
| `POST /api/v1/setup` | Bootstrap-token-protected atomic one-time admin setup |
| `POST /api/v1/auth/login` | Rate-limited admin login |
| `POST /api/v1/auth/logout` | Session revocation |
| `POST /api/v1/pairing-codes` | Short-lived, one-time device pairing code |
| `POST /api/v1/pairing/exchange` | Pairing exchange; returns one raw device token once |
| `GET /api/v1/devices/self` | Device-token validation and current paired-device status |
| `GET/DELETE /api/v1/devices/:deviceID` | Device inventory/revocation |
| `OPTIONS/POST /api/v1/uploads` | TUS capabilities and idempotent upload creation |
| `HEAD/PATCH/DELETE /api/v1/uploads/:uploadID` | Offset discovery, resume, checksum, termination |
| `GET /api/v1/videos` and `GET /api/v1/videos/:videoID` | Private catalog and current stable video data |
| `GET /api/v1/videos/:videoID/revisions` | Paginated immutable media revision history |
| `GET /api/v1/videos/:videoID/{media,poster,chapters.vtt,captions/:language}` | Authenticated byte-range media assets |
| `PATCH/PUT /api/v1/videos/:videoID/*` | If-Match metadata, transcript, and chapter edits |
| `GET /api/v1/search` | Metadata/transcript/chapter results with deep-link time |
| `POST/GET /api/v1/videos/:videoID/shares` | Create/list unlisted shares |
| `DELETE /api/v1/shares/:shareID` | Share revocation |
| `POST /api/v1/public/shares/access` | Public access using a redacted `Authorization: Share …` token |
| `DELETE /api/v1/videos/:videoID` | Move to the 30-day trash |
| `POST/DELETE /api/v1/trash/:videoID` | Restore or confirmed permanent deletion |

The complete request/response and `.dpvideo` contract is in
[`docs/API.md`](docs/API.md).

All state-changing browser requests require the exact configured `Origin`, the
CSRF cookie, and the matching `X-CSRF-Token` header. Session cookies are
HttpOnly, SameSite=Strict, path-scoped to `/`, and use the `__Host-` prefix in
Secure mode. Only SHA-256 hashes of random session tokens are stored in the
database.

Pairing codes, device tokens, admin-session tokens, and share tokens are stored
only as SHA-256 hashes. Optional share passwords use Argon2id. Login and public
share-password verification use one shared, fail-fast Argon2 work budget in the
API process; saturation returns `429` with `Retry-After` instead of queueing
unbounded native memory/CPU work. A newly created
raw share token is returned once in a browser-fragment URL. Public access sends
it once in the redacted `Authorization` header and receives a short-lived,
HttpOnly, path-scoped playback cookie; media requests never contain the raw
share token in their URL. Only the playback grant's SHA-256 hash and expiry are
stored in PostgreSQL, so an unexpired public player survives a normal API
container restart without weakening revocation, expiry, or trash checks.

Fastify's raw request logging is disabled. Beyond the standard timestamp, level,
and event label, the Hub emits only the server-generated request ID, HTTP method,
registered route template, status code, and duration. Process/host identity, raw
URLs and query values, headers, bodies, IP addresses, file names, tokens, error
messages, and stack traces are excluded; internal failures expose only a
closed-form error type.

## Migrations and storage

Migration files are immutable, contiguous `NNNN_name.sql` files. Their SHA-256
checksums are recorded in `schema_migrations`; startup applies pending versions
inside one advisory-locked transaction and rejects changed history.

`LocalMediaStorage` is the current storage adapter. It owns one configured root,
rejects escaping object keys, performs a real write/delete probe, and reports
filesystem free space. TUS offsets live in PostgreSQL while incomplete bytes
remain in `uploads/`; a restarted API resumes from the persisted offset. A
startup recovery step also returns interrupted `validating` sessions to a
writable state so a zero-byte final PATCH can safely retrigger atomic promotion.
Both native and browser clients retain their resume state until HEAD or the
final PATCH confirms the exact end offset, `Upload-Complete: 1`, and a valid
promoted `Video-ID`; transferred bytes alone never become a visible success.
Creation reserves active-session count and bytes atomically per owner and
globally, subtracts every active upload's remaining bytes and bounded transient
chunk reservations from the observed media-volume capacity, and preserves the
configured free-space floor. Each append reserves its temporary chunk in a
short capacity section, consumes the remote request body outside the global
capacity mutex, and rechecks headroom for the brief part-file copy before
writing. Request and validation concurrency remains bounded without an
in-memory wait queue.
Maintenance claims expired
sessions terminally before deleting part files and retries failed cleanup.

Completed archives receive a complete structural preflight and reserve their
declared expanded size plus bounded filesystem overhead before the first entry
is written. They are then extracted into an isolated staging directory with entry,
path, compressed/uncompressed-size, MIME/magic, manifest-reference, timeline,
and SHA-256 checks. No entry is promoted until every check succeeds. Promotion
renames a complete staging directory inside the same media volume and commits
the media revision plus upload completion in one database transaction. That
filesystem/DB hand-off and the orphan reference-check/delete decision share one
short process lock, so maintenance cannot remove a revision between rename and
commit. A repeat
of the same `videoID` creates a new media revision while the stable video and
share identity remains unchanged.

The current local-storage adapter is a single-writer deployment boundary: run
one API replica per media volume. PostgreSQL offset compare-and-set protects
request concurrency, while the API process serializes filesystem appends for an
upload. Horizontal replicas need a distributed/file lease before they may share
the same media root.

The API starts a non-overlapping, bounded maintenance sweep. Each run selects at
most 500 videos whose `purgeAfter` has elapsed, a bounded batch of expired
uploads, and removes old staging entries,
temporary upload chunks, and unreferenced revision directories after the
configured orphan grace period. Referenced revisions are never selected for
orphan cleanup. A committed permanent delete therefore stays successful even
if its immediate filesystem cleanup is interrupted; the surviving unreferenced
directory is retried by a later sweep. Directory enumeration is streamed and
each candidate's PostgreSQL reference check plus deletion is serialized against
media promotion and permanent deletion rather than materializing the full
revision inventory in memory. Sweep errors are logged only with a stable,
credential-free error class.

See [`docs/OPERATIONS.md`](docs/OPERATIONS.md) for production configuration,
backup/restore, upgrades, and troubleshooting.

## Verification

```sh
cd hub
corepack pnpm install --frozen-lockfile
corepack pnpm --filter @displaypilot/hub-api check
corepack pnpm --filter @displaypilot/hub-web check
corepack pnpm --filter @displaypilot/hub-api test
corepack pnpm --filter @displaypilot/hub-web test
corepack pnpm build
docker compose config --quiet
docker buildx bake --file docker-bake.hcl --print
```

For publishable multi-architecture images, set `REGISTRY` and `TAG`, then run:

```sh
docker buildx bake --file docker-bake.hcl --push
```

The bake targets declare `linux/amd64` and `linux/arm64`. Actual cross-platform
image builds still require a configured BuildKit builder and should be part of
the release pipeline.
