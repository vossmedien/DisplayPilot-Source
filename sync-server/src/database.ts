import { randomUUID } from "node:crypto";
import pg from "pg";

const { Pool } = pg;
export type Database = pg.Pool;
export type Transaction = pg.PoolClient;

// Sent as one simple query, so PostgreSQL runs it as a single implicit
// transaction and the advisory lock serialises concurrent starts.
const migration = `
SELECT pg_advisory_xact_lock(hashtextextended('displaypilot-sync:migrate', 0));
CREATE TABLE IF NOT EXISTS schema_migrations (
  version integer PRIMARY KEY,
  applied_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS audit_events (
  id uuid PRIMARY KEY,
  event_type text NOT NULL,
  subject_id text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS sync_groups (
  id uuid PRIMARY KEY,
  incarnation_id uuid NOT NULL,
  recovery_credential_hash text NOT NULL,
  key_epoch integer NOT NULL CHECK (key_epoch > 0),
  next_revision bigint NOT NULL DEFAULT 1 CHECK (next_revision > 0),
  quota_bytes bigint NOT NULL CHECK (quota_bytes > 0),
  used_bytes bigint NOT NULL DEFAULT 0 CHECK (used_bytes >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS sync_groups_incarnation_unique
  ON sync_groups(incarnation_id);
CREATE TABLE IF NOT EXISTS sync_devices (
  id uuid PRIMARY KEY,
  group_id uuid NOT NULL REFERENCES sync_groups(id) ON DELETE CASCADE,
  credential_hash text NOT NULL,
  signing_public_key text NOT NULL,
  agreement_public_key text NOT NULL,
  encrypted_alias text NOT NULL,
  app_version text NOT NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked')),
  acknowledged_cursor bigint NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  UNIQUE(group_id, credential_hash)
);
CREATE INDEX IF NOT EXISTS sync_devices_group_idx ON sync_devices(group_id, status);
CREATE TABLE IF NOT EXISTS sync_pairing_sessions (
  id uuid PRIMARY KEY,
  group_id uuid NOT NULL REFERENCES sync_groups(id) ON DELETE CASCADE,
  inviter_device_id uuid NOT NULL REFERENCES sync_devices(id) ON DELETE CASCADE,
  secret_hash text NOT NULL,
  expires_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'joined', 'approved')),
  join_receipt_hash text,
  proposed_device_id uuid,
  proposed_credential_hash text,
  signing_public_key text,
  agreement_public_key text,
  encrypted_alias text,
  proof text,
  safety_fingerprint text,
  app_version text,
  key_envelope jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  joined_at timestamptz,
  approved_at timestamptz
);
CREATE INDEX IF NOT EXISTS sync_pairing_expiry_idx ON sync_pairing_sessions(expires_at, status);
CREATE UNIQUE INDEX IF NOT EXISTS sync_pairing_one_live_per_inviter
  ON sync_pairing_sessions(inviter_device_id) WHERE status IN ('open', 'joined');
CREATE INDEX IF NOT EXISTS sync_pairing_group_live_idx
  ON sync_pairing_sessions(group_id, status, expires_at);
CREATE TABLE IF NOT EXISTS sync_key_envelopes (
  group_id uuid NOT NULL REFERENCES sync_groups(id) ON DELETE CASCADE,
  device_id uuid NOT NULL REFERENCES sync_devices(id) ON DELETE CASCADE,
  key_epoch integer NOT NULL,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(group_id, device_id, key_epoch)
);
CREATE TABLE IF NOT EXISTS sync_records (
  group_id uuid NOT NULL REFERENCES sync_groups(id) ON DELETE CASCADE,
  record_name text NOT NULL,
  entity_kind text NOT NULL,
  record_channel text NOT NULL,
  schema_version integer NOT NULL,
  modified_at_ms bigint NOT NULL,
  logical_clock bigint NOT NULL,
  origin_device_tag text NOT NULL,
  is_deleted boolean NOT NULL,
  key_epoch integer NOT NULL,
  record_signature text NOT NULL,
  signer_device_id uuid NOT NULL REFERENCES sync_devices(id),
  encrypted_payload bytea,
  blob_key text,
  payload_size integer NOT NULL,
  payload_sha256 text NOT NULL,
  revision bigint NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(group_id, record_name),
  CHECK ((encrypted_payload IS NULL) <> (blob_key IS NULL)),
  CONSTRAINT sync_records_channel_check CHECK (record_channel IN ('library', 'protectedVault')),
  CONSTRAINT sync_records_entity_channel_check CHECK (
    (entity_kind = 'protectedVaultRecord' AND record_channel = 'protectedVault')
    OR (entity_kind <> 'protectedVaultRecord' AND record_channel = 'library')
  )
);
CREATE UNIQUE INDEX IF NOT EXISTS sync_records_group_revision_unique
  ON sync_records(group_id, revision);
CREATE INDEX IF NOT EXISTS sync_records_channel_change_idx
  ON sync_records(group_id, record_channel, revision);
CREATE TABLE IF NOT EXISTS sync_device_channel_cursors (
  device_id uuid NOT NULL REFERENCES sync_devices(id) ON DELETE CASCADE,
  channel text NOT NULL CHECK (channel IN ('library', 'protectedVault')),
  acknowledged_cursor bigint NOT NULL DEFAULT 0 CHECK (acknowledged_cursor >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(device_id, channel)
);
CREATE TABLE IF NOT EXISTS sync_request_nonces (
  device_id uuid NOT NULL REFERENCES sync_devices(id) ON DELETE CASCADE,
  nonce text NOT NULL,
  observed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(device_id, nonce)
);
CREATE INDEX IF NOT EXISTS sync_nonce_expiry_idx ON sync_request_nonces(observed_at);
CREATE TABLE IF NOT EXISTS sync_idempotency_keys (
  device_id uuid NOT NULL REFERENCES sync_devices(id) ON DELETE CASCADE,
  idempotency_key text NOT NULL,
  request_hash text NOT NULL,
  response jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(device_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS sync_idempotency_expiry_idx ON sync_idempotency_keys(created_at);
INSERT INTO schema_migrations (version) VALUES (1) ON CONFLICT DO NOTHING;
`;

export function createDatabase(connectionString: string): Database {
  return new Pool({ connectionString, max: 10 });
}

export async function migrate(database: Database): Promise<void> {
  await database.query(migration);
}

export async function withTransaction<T>(
  database: Database,
  operation: (client: Transaction) => Promise<T>
): Promise<T> {
  const client = await database.connect();
  try {
    await client.query("BEGIN");
    const result = await operation(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

export async function audit(
  client: Database | Transaction,
  eventType: string,
  subjectID: string | null,
  metadata: Record<string, unknown> = {}
): Promise<void> {
  await client.query(
    "INSERT INTO audit_events (id, event_type, subject_id, metadata) VALUES ($1, $2, $3, $4)",
    [randomUUID(), eventType, subjectID, JSON.stringify(metadata)]
  );
}
