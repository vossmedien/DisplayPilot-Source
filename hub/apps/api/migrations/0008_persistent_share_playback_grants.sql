CREATE TABLE video_share_playback_grants (
  token_hash char(64) PRIMARY KEY CHECK (token_hash ~ '^[a-f0-9]{64}$'),
  share_id uuid NOT NULL REFERENCES video_shares(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  CHECK (expires_at > created_at)
);

CREATE INDEX video_share_playback_grants_share_idx
  ON video_share_playback_grants (share_id);
CREATE INDEX video_share_playback_grants_expiry_idx
  ON video_share_playback_grants (expires_at);
