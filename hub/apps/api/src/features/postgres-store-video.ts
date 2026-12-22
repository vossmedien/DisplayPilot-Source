import type pg from "pg";
import type {
  ChapterMarker,
  DeviceAuthentication,
  HubDevice,
  HubFeatureStore,
  PairingCodeRecord,
  PairingExchangeInput,
  PairingExchangeResult,
  PublicShareRecord,
  SharePlaybackGrant,
  PromoteVideoInput,
  PromoteVideoResult,
  TranscriptSegment,
  TusUpload,
  UploadCapacitySnapshot,
  UploadReservationLimits,
  UploadState,
  VideoDetail,
  VideoMetadataPatch,
  VideoRecord,
  VideoRevisionRecord,
  VideoSearchResult,
  VideoShare
} from "./types.js";
import { HubFeatureError } from "./errors.js";
import {
  mapChapter,
  mapShare,
  mapTranscript,
  mapVideoRecord,
  mapVideoRevision,
  markUploadCompleted,
  readVideoRecord,
  replaceChapterRows,
  replaceTranscriptRows,
  videoRecordQuery
} from "./postgres-store-mappers.js";

export class PostgresHubVideoStore {
  constructor(protected readonly pool: pg.Pool) {}

  async promoteVideoRevision(input: PromoteVideoInput): Promise<PromoteVideoResult> {
    const { manifest } = input.validated;
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const insertedVideo = await client.query(`
        INSERT INTO videos(
          video_id, title, description, language, duration_ms, content_revision,
          upload_owner_kind, upload_owner_id, created_at, updated_at
        )
        VALUES($1, $2, $3, $4, $5, 1, $6, $7, $8, $8)
        ON CONFLICT (video_id) DO NOTHING RETURNING video_id
      `, [
        manifest.videoID,
        manifest.title,
        manifest.description,
        manifest.language,
        manifest.durationMs,
        input.owner.kind,
        input.owner.id,
        input.now
      ]);
      const lockedVideo = await client.query(`
        SELECT video_id, upload_owner_kind, upload_owner_id, deleted_at
        FROM videos WHERE video_id = $1 FOR UPDATE
      `, [manifest.videoID]);
      const current = lockedVideo.rows[0];
      if (!current) throw new Error("Promoted video disappeared");
      if (!insertedVideo.rows[0]) {
        if (current.deleted_at) throw new HubFeatureError(409, "dpvideo_video_trashed");
        if (input.owner.kind === "device" && (
          current.upload_owner_kind !== "device" || String(current.upload_owner_id) !== input.owner.id
        )) {
          throw new HubFeatureError(403, "dpvideo_video_owner_mismatch");
        }
      }
      const duplicate = await client.query(
        "SELECT id FROM video_revisions WHERE video_id = $1 AND package_checksum = $2",
        [manifest.videoID, input.validated.packageChecksum]
      );
      if (duplicate.rows[0]) {
        await markUploadCompleted(client, input.uploadID, manifest.videoID, String(duplicate.rows[0].id), input.now);
        const video = await readVideoRecord(client, manifest.videoID, true);
        if (!video) throw new Error("Promoted video disappeared");
        await client.query("COMMIT");
        return { kind: "duplicate", video };
      }
      const sequence = await client.query(
        "SELECT COALESCE(MAX(revision_number), 0) + 1 AS revision_number FROM video_revisions WHERE video_id = $1",
        [manifest.videoID]
      );
      const revisionNumber = Number(sequence.rows[0].revision_number);
      await client.query(`
        INSERT INTO video_revisions(
          id, video_id, revision_number, source_revision, package_checksum, storage_key, manifest, created_at
        ) VALUES($1, $2, $3, $4, $5, $6, $7::jsonb, $8)
      `, [
        input.revisionID,
        manifest.videoID,
        revisionNumber,
        manifest.revision,
        input.validated.packageChecksum,
        input.storageKey,
        JSON.stringify(manifest),
        input.now
      ]);
      await client.query(`
        UPDATE videos SET title = $2, description = $3, language = $4, duration_ms = $5,
          current_revision_id = $6, updated_at = $7,
          content_revision = CASE WHEN $8 THEN content_revision ELSE content_revision + 1 END
        WHERE video_id = $1
      `, [
        manifest.videoID,
        manifest.title,
        manifest.description,
        manifest.language,
        manifest.durationMs,
        input.revisionID,
        input.now,
        Boolean(insertedVideo.rows[0])
      ]);
      await replaceTranscriptRows(client, manifest.videoID, input.validated.transcript);
      await replaceChapterRows(client, manifest.videoID, input.validated.chapters);
      await markUploadCompleted(client, input.uploadID, manifest.videoID, input.revisionID, input.now);
      const video = await readVideoRecord(client, manifest.videoID, true);
      if (!video) throw new Error("Promoted video disappeared");
      await client.query("COMMIT");
      return { kind: "created", video };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async listVideos(includeDeleted: boolean): Promise<VideoRecord[]> {
    const result = await this.pool.query(`${videoRecordQuery}
      ${includeDeleted ? "" : "WHERE video.deleted_at IS NULL"}
      ORDER BY video.updated_at DESC
    `);
    return result.rows.map(mapVideoRecord);
  }

  async listVideoPage(
    trashOnly: boolean,
    offset: number,
    limit: number
  ): Promise<{ videos: VideoRecord[]; total: number }> {
    const predicate = trashOnly ? "video.deleted_at IS NOT NULL" : "video.deleted_at IS NULL";
    const [page, count] = await Promise.all([
      this.pool.query(`${videoRecordQuery}
        WHERE ${predicate}
        ORDER BY video.updated_at DESC, video.video_id
        LIMIT $1 OFFSET $2
      `, [limit, offset]),
      this.pool.query(`SELECT COUNT(*) AS total FROM videos AS video WHERE ${predicate}`)
    ]);
    return {
      videos: page.rows.map(mapVideoRecord),
      total: Number(count.rows[0]?.total ?? 0)
    };
  }

  async listExpiredTrashVideoIDs(now: Date, limit: number): Promise<string[]> {
    const result = await this.pool.query(`
      SELECT video_id FROM videos
      WHERE deleted_at IS NOT NULL AND purge_after <= $1
      ORDER BY purge_after, video_id
      LIMIT $2
    `, [now, limit]);
    return result.rows.map((row) => String(row.video_id));
  }

  async listVideoRevisions(
    videoID: string,
    offset: number,
    limit: number
  ): Promise<{ revisions: VideoRevisionRecord[]; total: number }> {
    const [page, count] = await Promise.all([
      this.pool.query(`
        SELECT id, video_id, revision_number, source_revision, package_checksum, storage_key, created_at
        FROM video_revisions WHERE video_id = $1
        ORDER BY revision_number DESC LIMIT $2 OFFSET $3
      `, [videoID, limit, offset]),
      this.pool.query("SELECT COUNT(*) AS total FROM video_revisions WHERE video_id = $1", [videoID])
    ]);
    return { revisions: page.rows.map(mapVideoRevision), total: Number(count.rows[0]?.total ?? 0) };
  }

  async isStorageKeyReferenced(storageKey: string): Promise<boolean> {
    const result = await this.pool.query(
      "SELECT 1 FROM video_revisions WHERE storage_key = $1 LIMIT 1",
      [storageKey]
    );
    return Boolean(result.rows[0]);
  }

  async getVideo(videoID: string, includeDeleted: boolean): Promise<VideoDetail | null> {
    const video = await this.getVideoRecord(videoID, includeDeleted);
    if (!video) return null;
    const [transcript, chapters] = await Promise.all([
      this.pool.query("SELECT * FROM video_transcript_segments WHERE video_id = $1 ORDER BY position", [videoID]),
      this.pool.query("SELECT * FROM video_chapters WHERE video_id = $1 ORDER BY position", [videoID])
    ]);
    return {
      ...video,
      transcript: transcript.rows.map(mapTranscript),
      chapters: chapters.rows.map(mapChapter)
    };
  }

  async getVideoRecord(videoID: string, includeDeleted: boolean): Promise<VideoRecord | null> {
    return this.getVideoRecordInternal(videoID, includeDeleted);
  }

  async updateVideoMetadata(
    videoID: string,
    expectedRevision: number,
    patch: VideoMetadataPatch,
    now: Date
  ): Promise<VideoDetail | null> {
    const result = await this.pool.query(`
      UPDATE videos SET title = COALESCE($3, title), description = COALESCE($4, description),
        language = COALESCE($5, language), content_revision = content_revision + 1, updated_at = $6
      WHERE video_id = $1 AND content_revision = $2 AND deleted_at IS NULL
      RETURNING video_id
    `, [
      videoID,
      expectedRevision,
      patch.title ?? null,
      patch.description ?? null,
      patch.language ?? null,
      now
    ]);
    return result.rows[0] ? this.getVideo(videoID, false) : null;
  }

  async replaceTranscript(
    videoID: string,
    expectedRevision: number,
    segments: TranscriptSegment[],
    now: Date
  ): Promise<VideoDetail | null> {
    return this.replaceContentRows(videoID, expectedRevision, now, (client) =>
      replaceTranscriptRows(client, videoID, segments)
    );
  }

  async replaceChapters(
    videoID: string,
    expectedRevision: number,
    chapters: ChapterMarker[],
    now: Date
  ): Promise<VideoDetail | null> {
    return this.replaceContentRows(videoID, expectedRevision, now, (client) =>
      replaceChapterRows(client, videoID, chapters)
    );
  }

  async searchVideos(query: string, limit: number): Promise<VideoSearchResult[]> {
    const result = await this.pool.query(`
      WITH matches AS (
        SELECT video.video_id, video.title, 0::bigint AS start_ms, 'metadata'::text AS match_type,
          left(video.title || CASE WHEN video.description = '' THEN '' ELSE ' — ' || video.description END, 500) AS excerpt
        FROM videos AS video
        WHERE video.deleted_at IS NULL
          AND to_tsvector('simple', video.title || ' ' || video.description) @@ plainto_tsquery('simple', $1)
        UNION ALL
        SELECT segment.video_id, video.title, segment.start_ms, 'transcript', left(segment.text, 500)
        FROM video_transcript_segments AS segment
        JOIN videos AS video ON video.video_id = segment.video_id
        WHERE video.deleted_at IS NULL
          AND to_tsvector('simple', segment.text) @@ plainto_tsquery('simple', $1)
        UNION ALL
        SELECT chapter.video_id, video.title, chapter.start_ms, 'chapter', left(chapter.title || ' — ' || chapter.summary, 500)
        FROM video_chapters AS chapter
        JOIN videos AS video ON video.video_id = chapter.video_id
        WHERE video.deleted_at IS NULL
          AND to_tsvector('simple', chapter.title || ' ' || chapter.summary) @@ plainto_tsquery('simple', $1)
      )
      SELECT * FROM matches ORDER BY title, start_ms LIMIT $2
    `, [query, limit]);
    return result.rows.map((row) => ({
      videoID: String(row.video_id),
      title: String(row.title),
      startMs: Number(row.start_ms),
      matchType: row.match_type as VideoSearchResult["matchType"],
      excerpt: String(row.excerpt),
      deepLink: `/#/videos/${row.video_id}?t=${Number(row.start_ms) / 1_000}`
    }));
  }

  async trashVideo(
    videoID: string,
    expectedRevision: number,
    deletedAt: Date,
    purgeAfter: Date
  ): Promise<VideoDetail | null> {
    const result = await this.pool.query(`
      UPDATE videos SET deleted_at = $3, purge_after = $4, content_revision = content_revision + 1, updated_at = $3
      WHERE video_id = $1 AND content_revision = $2 AND deleted_at IS NULL RETURNING video_id
    `, [videoID, expectedRevision, deletedAt, purgeAfter]);
    return result.rows[0] ? this.getVideo(videoID, true) : null;
  }

  async restoreVideo(videoID: string, expectedRevision: number, restoredAt: Date): Promise<VideoDetail | null> {
    const result = await this.pool.query(`
      UPDATE videos SET deleted_at = NULL, purge_after = NULL,
        content_revision = content_revision + 1, updated_at = $3
      WHERE video_id = $1 AND content_revision = $2 AND deleted_at IS NOT NULL RETURNING video_id
    `, [videoID, expectedRevision, restoredAt]);
    return result.rows[0] ? this.getVideo(videoID, false) : null;
  }

  async permanentlyDeleteVideo(videoID: string, expectedRevision: number): Promise<string[] | null> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const video = await client.query(
        `SELECT video_id FROM videos
         WHERE video_id = $1 AND content_revision = $2 AND deleted_at IS NOT NULL
         FOR UPDATE`,
        [videoID, expectedRevision]
      );
      if (!video.rows[0]) {
        await client.query("ROLLBACK");
        return null;
      }
      const revisions = await client.query(
        "SELECT storage_key FROM video_revisions WHERE video_id = $1",
        [videoID]
      );
      await client.query("DELETE FROM videos WHERE video_id = $1", [videoID]);
      await client.query("COMMIT");
      return revisions.rows.map((row) => String(row.storage_key));
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async insertShare(share: VideoShare): Promise<void> {
    await this.pool.query(`
      INSERT INTO video_shares(id, video_id, token_hash, password_hash, created_at, expires_at, revoked_at)
      VALUES($1, $2, $3, $4, $5, $6, $7)
    `, [
      share.id,
      share.videoID,
      share.tokenHash,
      share.passwordHash,
      share.createdAt,
      share.expiresAt,
      share.revokedAt
    ]);
  }

  async listShares(videoID: string): Promise<VideoShare[]> {
    const result = await this.pool.query(
      "SELECT * FROM video_shares WHERE video_id = $1 ORDER BY created_at DESC",
      [videoID]
    );
    return result.rows.map(mapShare);
  }

  async findShareByTokenHash(tokenHash: string): Promise<PublicShareRecord | null> {
    const result = await this.pool.query(`
      SELECT share.*, video.*, revision.revision_number, revision.storage_key
      FROM video_shares AS share
      JOIN videos AS video ON video.video_id = share.video_id
      JOIN video_revisions AS revision ON revision.id = video.current_revision_id
      WHERE share.token_hash = $1
    `, [tokenHash]);
    return result.rows[0]
      ? { share: mapShare(result.rows[0]), video: mapVideoRecord(result.rows[0]) }
      : null;
  }

  async insertSharePlaybackGrant(grant: SharePlaybackGrant): Promise<void> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      // Keep the durable restart-safe grant set bounded just as the previous
      // process-local cache was. The short table lock serializes the count and
      // eviction hand-off without holding any attacker-paced request body.
      await client.query("LOCK TABLE video_share_playback_grants IN SHARE ROW EXCLUSIVE MODE");
      await client.query(
        "DELETE FROM video_share_playback_grants WHERE expires_at <= $1",
        [grant.createdAt]
      );
      const count = await client.query("SELECT count(*)::integer AS value FROM video_share_playback_grants");
      const overflow = Math.max(Number(count.rows[0]?.value ?? 0) - 9_999, 0);
      if (overflow > 0) {
        await client.query(`
          DELETE FROM video_share_playback_grants
          WHERE token_hash IN (
            SELECT token_hash FROM video_share_playback_grants
            ORDER BY created_at, token_hash
            LIMIT $1
          )
        `, [overflow]);
      }
      await client.query(`
        INSERT INTO video_share_playback_grants(token_hash, share_id, created_at, expires_at)
        VALUES($1, $2, $3, $4)
      `, [grant.tokenHash, grant.shareID, grant.createdAt, grant.expiresAt]);
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async findShareByPlaybackGrantHash(
    tokenHash: string,
    shareID: string,
    now: Date
  ): Promise<PublicShareRecord | null> {
    const result = await this.pool.query(`
      SELECT share.*, video.*, revision.revision_number, revision.storage_key
      FROM video_share_playback_grants AS playback
      JOIN video_shares AS share ON share.id = playback.share_id
      JOIN videos AS video ON video.video_id = share.video_id
      JOIN video_revisions AS revision ON revision.id = video.current_revision_id
      WHERE playback.token_hash = $1
        AND playback.share_id = $2
        AND playback.expires_at > $3
        AND share.revoked_at IS NULL
        AND (share.expires_at IS NULL OR share.expires_at > $3)
        AND video.deleted_at IS NULL
    `, [tokenHash, shareID, now]);
    return result.rows[0]
      ? { share: mapShare(result.rows[0]), video: mapVideoRecord(result.rows[0]) }
      : null;
  }

  async revokeShare(shareID: string, revokedAt: Date): Promise<boolean> {
    const result = await this.pool.query(`
      UPDATE video_shares SET revoked_at = COALESCE(revoked_at, $2)
      WHERE id = $1 RETURNING id
    `, [shareID, revokedAt]);
    return Boolean(result.rows[0]);
  }

  private async replaceContentRows(
    videoID: string,
    expectedRevision: number,
    now: Date,
    replace: (client: pg.PoolClient) => Promise<void>
  ): Promise<VideoDetail | null> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const updated = await client.query(`
        UPDATE videos SET content_revision = content_revision + 1, updated_at = $3
        WHERE video_id = $1 AND content_revision = $2 AND deleted_at IS NULL RETURNING video_id
      `, [videoID, expectedRevision, now]);
      if (!updated.rows[0]) {
        await client.query("ROLLBACK");
        return null;
      }
      await replace(client);
      await client.query("COMMIT");
      return this.getVideo(videoID, false);
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  private async getVideoRecordInternal(videoID: string, includeDeleted: boolean): Promise<VideoRecord | null> {
    return readVideoRecord(this.pool, videoID, includeDeleted);
  }
}
