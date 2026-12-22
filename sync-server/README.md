# DisplayPilot Sync Server

The self-hosted relay for DisplayPilot device sync. It stores encrypted records
and hands them to the other devices of the same sync group. It needs no account
and no license. Licensed under GPL-3.0-or-later.

## Setup

Requirements: Docker with Compose v2.

```sh
cd sync-server
cp .env.example .env
# Set POSTGRES_PASSWORD and RELAY_ACCESS_TOKEN (openssl rand -hex 32 each).
docker compose up --build --detach --wait
curl http://localhost:8790/health/ready
```

Set `PUBLIC_URL` to the address your devices use. DisplayPilot has no setting
for a relay yet: the address and the token are build values
(`DisplayPilotDeviceSyncRelayBaseURL` and `DisplayPilotDeviceSyncRelayToken` in
Info.plist). Builds without them offer iCloud sync only.

The server refuses to start without `RELAY_ACCESS_TOKEN`, unless
`RELAY_ALLOW_OPEN=1` is set. The token is required to create, recover or join a
sync group (`X-DisplayPilot-Relay-Token` header). All other requests are
authorised by the signature of an already paired device, or by a one-time
pairing secret. Changing the token does not remove existing devices; revoke a
device inside DisplayPilot.

## TLS

The server speaks plain HTTP and listens on `127.0.0.1` only. Devices require
HTTPS, so put a TLS reverse proxy in front of it. With Caddy on the same host:

```
sync.example.com {
	reverse_proxy 127.0.0.1:8790
}
```

with `PUBLIC_URL=https://sync.example.com`. The proxy must pass the original
`Host` header and allow request bodies of up to 48 MiB. Its address must be
covered by `TRUSTED_PROXIES`, otherwise all clients share one rate limit.

## Backup

A backup needs both volumes, taken together while the server is stopped:

```sh
docker compose stop sync-server
docker compose exec -T postgres pg_dump -U displaypilot_sync -Fc displaypilot_sync > sync.dump
docker compose run --rm --no-deps -T sync-server tar -C /var/lib/displaypilot/sync-blobs -cf - . > sync-blobs.tar
docker compose start sync-server
```

Backups contain ciphertext and the metadata listed below. They do not contain
the keys: if every device and the recovery code are lost, the data cannot be
decrypted, with or without a backup.

## What the server can and cannot see

Cannot see: record contents, device names, group keys, naming keys, recovery
codes (only a hash), device private keys.

Can see: random group and device identifiers, public keys, app versions, record
types (for example snippet, collection, history item, protected vault record),
opaque record names, sizes, timestamps, logical clocks, deletion markers, the
number of devices, request times and client IP addresses (held in memory for
rate limiting, not logged by this server; your reverse proxy may log them).

A server operator can withhold, delete or replay stored ciphertext, but cannot
read it or forge a record: devices sign every record and verify it themselves.

## Limits

One server instance per blob volume. Limits are configured through the
variables in `src/config.ts`. There is no built-in cap on the number of sync
groups, so keep the token private.

This is a fresh database schema; it does not upgrade the database of the former
commercial service.

## Development

```sh
corepack pnpm install
corepack pnpm check
corepack pnpm test
```

`SYNC_TEST_DATABASE_URL=postgres://…@127.0.0.1:5432/displaypilot_sync_test`
additionally runs the PostgreSQL tests. `pnpm e2e` runs the two-device flow
against the running Compose stack (set `RELAY_ACCESS_TOKEN` to the same value).
