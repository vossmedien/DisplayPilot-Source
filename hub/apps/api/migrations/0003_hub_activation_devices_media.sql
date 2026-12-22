CREATE TABLE hub_receipts (
  singleton_id smallint PRIMARY KEY DEFAULT 1 CHECK (singleton_id = 1),
  receipt_id uuid NOT NULL UNIQUE,
  schema_version smallint NOT NULL CHECK (schema_version = 2),
  product_id text NOT NULL CHECK (product_id = 'displaypilot'),
  binding_id uuid NOT NULL REFERENCES hub_identity(instance_id),
  license_id_hash char(64) NOT NULL CHECK (license_id_hash ~ '^[a-f0-9]{64}$'),
  status text NOT NULL CHECK (status IN ('active', 'denied')),
  purchased_at timestamptz NOT NULL,
  update_eligible_until timestamptz NOT NULL,
  issued_at timestamptz NOT NULL,
  signed_payload text NOT NULL,
  signature text NOT NULL,
  key_id text NOT NULL,
  imported_at timestamptz NOT NULL DEFAULT now(),
  deactivated_at timestamptz,
  CHECK (update_eligible_until >= purchased_at),
  CHECK (length(signed_payload) BETWEEN 32 AND 8192),
  CHECK (length(signature) BETWEEN 32 AND 2048),
  CHECK (length(key_id) BETWEEN 1 AND 128)
);

CREATE TABLE pairing_codes (
  id uuid PRIMARY KEY,
  code_hash char(64) NOT NULL UNIQUE CHECK (code_hash ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  CHECK (expires_at > created_at)
);

CREATE INDEX pairing_codes_expiry_idx ON pairing_codes (expires_at);

CREATE TABLE hub_devices (
  id uuid PRIMARY KEY,
  device_identifier uuid NOT NULL UNIQUE,
  display_name text NOT NULL CHECK (length(display_name) BETWEEN 1 AND 100),
  app_build text NOT NULL CHECK (length(app_build) BETWEEN 1 AND 64),
  paired_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz
);

CREATE TABLE hub_device_tokens (
  id uuid PRIMARY KEY,
  device_id uuid NOT NULL REFERENCES hub_devices(id) ON DELETE CASCADE,
  token_hash char(64) NOT NULL UNIQUE CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz
);

CREATE INDEX hub_device_tokens_device_idx ON hub_device_tokens (device_id);

CREATE TABLE upload_sessions (
  id uuid PRIMARY KEY,
  device_id uuid NOT NULL REFERENCES hub_devices(id) ON DELETE RESTRICT,
  idempotency_key text NOT NULL CHECK (length(idempotency_key) BETWEEN 16 AND 128),
  upload_length bigint NOT NULL CHECK (upload_length > 0),
  upload_offset bigint NOT NULL DEFAULT 0 CHECK (upload_offset >= 0 AND upload_offset <= upload_length),
  file_name text NOT NULL CHECK (length(file_name) BETWEEN 1 AND 255),
  media_type text NOT NULL CHECK (length(media_type) BETWEEN 1 AND 128),
  upload_metadata text NOT NULL CHECK (length(upload_metadata) <= 4096),
  part_key text NOT NULL UNIQUE,
  state text NOT NULL CHECK (state IN ('uploading', 'validating', 'completed', 'failed', 'terminated')),
  error_code text,
  video_id uuid,
  revision_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  UNIQUE (device_id, idempotency_key),
  CHECK (expires_at > created_at)
);

CREATE INDEX upload_sessions_expiry_idx ON upload_sessions (expires_at);

CREATE TABLE videos (
  video_id uuid PRIMARY KEY,
  title text NOT NULL CHECK (length(title) BETWEEN 1 AND 300),
  description text NOT NULL DEFAULT '' CHECK (length(description) <= 10000),
  language text NOT NULL CHECK (length(language) BETWEEN 2 AND 35),
  duration_ms bigint NOT NULL CHECK (duration_ms > 0),
  content_revision bigint NOT NULL DEFAULT 1 CHECK (content_revision > 0),
  current_revision_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  purge_after timestamptz,
  CHECK ((deleted_at IS NULL AND purge_after IS NULL) OR
         (deleted_at IS NOT NULL AND purge_after IS NOT NULL AND purge_after > deleted_at))
);

CREATE TABLE video_revisions (
  id uuid PRIMARY KEY,
  video_id uuid NOT NULL REFERENCES videos(video_id) ON DELETE CASCADE,
  revision_number bigint NOT NULL CHECK (revision_number > 0),
  source_revision bigint NOT NULL CHECK (source_revision > 0),
  package_checksum char(64) NOT NULL CHECK (package_checksum ~ '^[a-f0-9]{64}$'),
  storage_key text NOT NULL UNIQUE,
  manifest jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (video_id, revision_number),
  UNIQUE (video_id, package_checksum)
);

ALTER TABLE videos
  ADD CONSTRAINT videos_current_revision_fk
  FOREIGN KEY (current_revision_id) REFERENCES video_revisions(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE upload_sessions
  ADD CONSTRAINT upload_sessions_video_fk FOREIGN KEY (video_id) REFERENCES videos(video_id) ON DELETE SET NULL,
  ADD CONSTRAINT upload_sessions_revision_fk FOREIGN KEY (revision_id) REFERENCES video_revisions(id) ON DELETE SET NULL;

CREATE TABLE video_transcript_segments (
  video_id uuid NOT NULL REFERENCES videos(video_id) ON DELETE CASCADE,
  id uuid NOT NULL,
  position integer NOT NULL CHECK (position >= 0),
  start_ms bigint NOT NULL CHECK (start_ms >= 0),
  end_ms bigint NOT NULL CHECK (end_ms > start_ms),
  text text NOT NULL CHECK (length(text) BETWEEN 1 AND 20000),
  speaker text CHECK (length(speaker) <= 200),
  confidence double precision CHECK (confidence IS NULL OR (confidence >= 0 AND confidence <= 1)),
  PRIMARY KEY (video_id, id),
  UNIQUE (video_id, position)
);

CREATE TABLE video_chapters (
  video_id uuid NOT NULL REFERENCES videos(video_id) ON DELETE CASCADE,
  id uuid NOT NULL,
  position integer NOT NULL CHECK (position >= 0),
  start_ms bigint NOT NULL CHECK (start_ms >= 0),
  end_ms bigint NOT NULL CHECK (end_ms > start_ms),
  title text NOT NULL CHECK (length(title) BETWEEN 1 AND 300),
  summary text NOT NULL DEFAULT '' CHECK (length(summary) <= 10000),
  keywords jsonb NOT NULL DEFAULT '[]'::jsonb,
  PRIMARY KEY (video_id, id),
  UNIQUE (video_id, position),
  CHECK (jsonb_typeof(keywords) = 'array')
);

CREATE INDEX videos_metadata_search_idx ON videos USING gin (
  to_tsvector('simple', title || ' ' || description)
);
CREATE INDEX video_transcript_search_idx ON video_transcript_segments USING gin (
  to_tsvector('simple', text)
);
CREATE INDEX video_chapter_search_idx ON video_chapters USING gin (
  to_tsvector('simple', title || ' ' || summary)
);

CREATE TABLE video_shares (
  id uuid PRIMARY KEY,
  video_id uuid NOT NULL REFERENCES videos(video_id) ON DELETE CASCADE,
  token_hash char(64) NOT NULL UNIQUE CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  password_hash text,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  revoked_at timestamptz,
  CHECK (password_hash IS NULL OR length(password_hash) BETWEEN 32 AND 512),
  CHECK (expires_at IS NULL OR expires_at > created_at)
);

CREATE INDEX video_shares_video_idx ON video_shares (video_id);
CREATE INDEX videos_trash_idx ON videos (purge_after) WHERE deleted_at IS NOT NULL;
