# DisplayPilot Video Hub operations

This runbook covers the current single-node Docker Compose deployment. The Hub
keeps PostgreSQL and media in separate named volumes and must run exactly one
API writer for each media volume.

## Production configuration

Copy `.env.example` to `.env` and provide real values outside version control.
At minimum:

- use a long unique `POSTGRES_PASSWORD` in both `POSTGRES_PASSWORD` and
  `HUB_DATABASE_URL`;
- set `HUB_DEPLOYMENT_ENV=production`;
- set `HUB_PUBLIC_ORIGIN` to the exact HTTPS browser origin and
  `HUB_COOKIE_SECURE=true`;
- set `HUB_CADDY_SITE_ADDRESS` to the public host name and expose the intended
  80/443 ports at the host or reverse-proxy boundary;
- keep `HUB_TRUST_PROXY_HOPS=1` for the supplied single-Caddy topology. The API
  default is `0` so a directly exposed deployment cannot let clients choose the
  IP address used by login, setup, pairing, and share rate limits. Set a nonzero
  value only for the exact number of trusted proxy hops in front of the API;
- size `HUB_MIN_MEDIA_FREE_BYTES`, upload/package limits, trash retention, sweep
  interval, and orphan grace for the installation.

Do not place database passwords or device/share tokens in Compose files, logs,
tickets, or backups stored without access control. PostgreSQL, the API and the
web container stay on the Compose-internal network; the API needs no outbound
access.

Before opening the service externally, validate configuration:

```sh
docker compose config --quiet
docker buildx bake --file docker-bake.hcl --print
```

Start and wait for health gates:

```sh
docker compose up --build --detach --wait
curl --fail --silent --show-error https://hub.example.test/health/ready
```

Replace the example origin with the configured public origin. The public probe
intentionally returns only `{ "status": "ready" }` or
`{ "status": "not_ready" }`. After administrator login,
`GET /api/v1/system/readiness` reports database state, matching
applied/expected migration versions, writable media volume, and free space.

Before the one-time administrator setup, retrieve the generated bootstrap token
from inside the API container and paste it into the setup form:

```sh
docker compose exec hub-api sh -c 'cat "$HUB_SETUP_TOKEN_FILE"'
```

The token file is mode `0600`, persists across pre-setup restarts, is never
logged or served over HTTP, and is removed after setup succeeds. If setup is
already complete, the command must fail because the file no longer exists.

Caddy exposes a container-local upstream readiness probe on `127.0.0.1:2015`.
The Compose healthcheck uses that stable listener, so switching the public site
from local `:8080` to an automatic-HTTPS host name does not invalidate the
container health contract.

## Consistent backup

Create a protected destination with enough space. Stop edge/web first so no new
browser request starts, then stop the API writer before copying media. PostgreSQL
can remain running for `pg_dump`.

```sh
umask 077
mkdir -p backup
docker compose stop caddy hub-web hub-api
docker compose exec -T postgres sh -c 'pg_dump --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --format=custom' > backup/database.dump
docker compose run --rm --no-deps -T --entrypoint sh hub-api -c 'tar -C /var/lib/displaypilot-hub -czf - media' > backup/media.tgz
docker compose start hub-api hub-web caddy
```

Record the deployed source/image versions and retain `.env` through a separate
secret-management backup. Check both files are non-empty and store them with
restricted permissions. A backup is not proven until a restore rehearsal has
completed on an isolated host.

## Restore to a fresh installation

Use the same or a compatible Hub release and a fresh, empty set of volumes. Do
not restore over a running installation.

```sh
docker compose up --detach --wait postgres
docker compose exec -T postgres sh -c 'dropdb --if-exists --username "$POSTGRES_USER" "$POSTGRES_DB" && createdb --username "$POSTGRES_USER" "$POSTGRES_DB"'
docker compose exec -T postgres sh -c 'pg_restore --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --exit-on-error' < backup/database.dump
docker compose run --rm --no-deps -T --entrypoint sh hub-api -c 'tar -C /var/lib/displaypilot-hub -xzf -' < backup/media.tgz
docker compose up --detach --wait
```

Then verify `/health/ready`, administrator login, catalog counts, one poster,
one seeked video range, one transcript deep link, and—using a newly created
synthetic share—public playback. Unexpired public playback grants live in the
Hub database and survive a normal API restart. A restore to an older database
snapshot can intentionally invalidate cookies issued after that snapshot; raw
share links remain valid unless their share was revoked or expired.

## Upgrade and rollback

The Hub never updates itself and contacts no update service.

1. Read the release notes and take and rehearse the backup above.
2. Check out the new source release (or pin its published images).
3. Run `docker compose up --build --detach --wait`. The newly started API
   applies its ordered, checksum-protected pending database migrations before it
   becomes ready.
4. Confirm readiness reports the new expected migration version and run the
   functional checks from the restore section.

Upgrading from a release that still required activation: migration 0010 drops
the stored activation receipt. Administrator, devices, videos and shares are
kept. Remove the now ignored `HUB_COMMERCIAL_ACTIVATION_URL`,
`HUB_RECEIPT_PUBLIC_KEY_BASE64`, `HUB_RELEASE_PUBLIC_KEY_BASE64` and
`HUB_UPDATE_*` lines from `.env`. Going back to such a release needs the
pre-upgrade database backup.

Migrations are ordered, checksum-protected, and forward-only. Startup refuses a
modified historical migration. Code rollback across a newly applied migration
is not claimed safe; restore the pre-upgrade database and media backup together.

## Troubleshooting

- `database: unavailable`: inspect PostgreSQL health and the redacted host/user/
  database parts of `HUB_DATABASE_URL`; never print its password.
- migration `drift` or version mismatch: stop, deploy the exact immutable
  migration history, and do not edit an applied SQL file.
- media `writable: false`: check the `media-data` mount, UID 10001 ownership, and
  host filesystem permissions.
- free bytes below minimum: add capacity or remove data through normal trash and
  confirmed deletion; do not delete revision directories by hand.
- upload resume after browser restart: select the exact same `.dpvideo` file.
  The browser then performs TUS `HEAD` and continues from the durable offset.
- upload expired/invalid: discard it in the UI and start a new upload. Expired
  sessions and parts are terminally claimed and retried by maintenance; old
  staging/chunk/revision orphans are collected after the configured grace.
- upload `429 tus_upload_quota_exceeded` or `tus_upload_busy`: respect
  `Retry-After`; review the global/per-owner reservation and concurrency
  settings before raising them, and keep byte ceilings below safe media capacity.
- login or protected-share `429 password_verification_busy`: the shared Argon2
  work budget is saturated. Respect `Retry-After`; investigate request volume
  and trusted-proxy configuration instead of adding an unbounded retry queue.
- public link asks again after API restart: verify migration readiness and that
  the same PostgreSQL volume was retained. A restored older snapshot, an expired
  12-hour grant, share revocation/expiry, or trash correctly requires access again.
- share/media returns 401 after revoke, expiry, or trash: expected fail-closed
  behavior.

Beyond their timestamp, level, and event label, Hub API access records contain
only a server-generated request ID, HTTP method, registered route template,
status code, and duration. Process/host identity, raw URLs and query values
(including transcript searches), headers, bodies, IP addresses, file names,
tokens, error messages, and stack traces are deliberately not logged. Keep log
exports bounded when sharing diagnostics:

```sh
docker compose logs --tail=200 hub-api postgres caddy hub-web
```
