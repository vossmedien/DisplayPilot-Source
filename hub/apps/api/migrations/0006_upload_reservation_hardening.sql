CREATE INDEX upload_sessions_active_reservations_idx
  ON upload_sessions(state, expires_at, owner_kind, owner_id)
  INCLUDE (upload_length)
  WHERE state IN ('uploading', 'validating');

CREATE INDEX upload_sessions_expired_cleanup_idx
  ON upload_sessions(expires_at, id)
  WHERE state IN ('uploading', 'validating')
     OR (state = 'failed' AND error_code = 'tus_upload_expired');
