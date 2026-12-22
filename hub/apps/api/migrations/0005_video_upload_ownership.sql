ALTER TABLE videos
  ADD COLUMN upload_owner_kind text,
  ADD COLUMN upload_owner_id uuid;

WITH first_upload AS (
  SELECT DISTINCT ON (video_id) video_id, owner_kind, owner_id
  FROM upload_sessions
  WHERE video_id IS NOT NULL
  ORDER BY video_id, updated_at, id
)
UPDATE videos AS video
SET upload_owner_kind = first_upload.owner_kind,
    upload_owner_id = first_upload.owner_id
FROM first_upload
WHERE first_upload.video_id = video.video_id;

UPDATE videos
SET upload_owner_kind = 'admin',
    upload_owner_id = (SELECT id FROM admin_accounts WHERE singleton_id = 1)
WHERE upload_owner_kind IS NULL;

ALTER TABLE videos
  ALTER COLUMN upload_owner_kind SET NOT NULL,
  ALTER COLUMN upload_owner_id SET NOT NULL,
  ADD CONSTRAINT videos_upload_owner_kind_check
    CHECK (upload_owner_kind IN ('device', 'admin'));

CREATE INDEX videos_upload_owner_idx
  ON videos(upload_owner_kind, upload_owner_id);
