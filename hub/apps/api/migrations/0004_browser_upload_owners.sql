ALTER TABLE upload_sessions
  ADD COLUMN owner_kind text,
  ADD COLUMN owner_id uuid;

UPDATE upload_sessions
SET owner_kind = 'device', owner_id = device_id;

ALTER TABLE upload_sessions
  ALTER COLUMN owner_kind SET NOT NULL,
  ALTER COLUMN owner_id SET NOT NULL,
  ALTER COLUMN device_id DROP NOT NULL,
  ADD CONSTRAINT upload_sessions_owner_kind_check
    CHECK (owner_kind IN ('device', 'admin')),
  ADD CONSTRAINT upload_sessions_owner_shape_check
    CHECK ((owner_kind = 'device' AND device_id = owner_id) OR
           (owner_kind = 'admin' AND device_id IS NULL));

ALTER TABLE upload_sessions
  DROP CONSTRAINT upload_sessions_device_id_idempotency_key_key;

CREATE UNIQUE INDEX upload_sessions_owner_idempotency_idx
  ON upload_sessions(owner_kind, owner_id, idempotency_key);

CREATE INDEX upload_sessions_owner_idx
  ON upload_sessions(owner_kind, owner_id, updated_at DESC);
