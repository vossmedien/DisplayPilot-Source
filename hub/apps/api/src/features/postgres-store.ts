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
import { PostgresHubVideoStore } from "./postgres-store-video.js";
import { mapDevice, mapUpload } from "./postgres-store-mappers.js";

export class PostgresHubFeatureStore extends PostgresHubVideoStore implements HubFeatureStore {
  constructor(pool: pg.Pool) {
    super(pool);
  }

  async insertPairingCode(record: PairingCodeRecord): Promise<boolean> {
    const result = await this.pool.query(`
      INSERT INTO pairing_codes(id, code_hash, created_at, expires_at)
      VALUES($1, $2, $3, $4)
      ON CONFLICT (code_hash) DO NOTHING
      RETURNING id
    `, [record.id, record.codeHash, record.createdAt, record.expiresAt]);
    return Boolean(result.rows[0]);
  }

  async exchangePairingCode(input: PairingExchangeInput): Promise<PairingExchangeResult> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      // Serialize exchanges so two codes cannot race to create the same device.
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended('displaypilot-hub-pairing-v1', 0))");
      const consumed = await client.query(`
        UPDATE pairing_codes SET consumed_at = $2
        WHERE code_hash = $1 AND consumed_at IS NULL AND expires_at > $2
        RETURNING id
      `, [input.codeHash, input.consumedAt]);
      if (!consumed.rows[0]) {
        await client.query("ROLLBACK");
        return { kind: "invalid" };
      }

      const existing = await client.query(
        "SELECT * FROM hub_devices WHERE device_identifier = $1 FOR UPDATE",
        [input.device.deviceIdentifier]
      );
      let device: HubDevice;
      if (existing.rows[0]) {
        if (!input.continuityTokenHash) {
          await client.query("ROLLBACK");
          return { kind: "invalid" };
        }
        const continuity = await client.query(`
          SELECT token.id FROM hub_device_tokens AS token
          WHERE token.token_hash = $1 AND token.device_id = $2 AND token.revoked_at IS NULL
          FOR UPDATE
        `, [input.continuityTokenHash, existing.rows[0].id]);
        if (!continuity.rows[0] || existing.rows[0].revoked_at) {
          await client.query("ROLLBACK");
          return { kind: "invalid" };
        }
        const updated = await client.query(`
          UPDATE hub_devices SET display_name = $2, app_build = $3, paired_at = $4,
            last_seen_at = $4, revoked_at = NULL
          WHERE id = $1 RETURNING *
        `, [existing.rows[0].id, input.device.displayName, input.device.appBuild, input.consumedAt]);
        device = mapDevice(updated.rows[0]);
        await client.query(
          "UPDATE hub_device_tokens SET revoked_at = COALESCE(revoked_at, $2) WHERE device_id = $1",
          [device.id, input.consumedAt]
        );
      } else {
        if (input.continuityTokenHash) {
          await client.query("ROLLBACK");
          return { kind: "invalid" };
        }
        const inserted = await client.query(`
          INSERT INTO hub_devices(id, device_identifier, display_name, app_build, paired_at, last_seen_at)
          VALUES($1, $2, $3, $4, $5, $5) RETURNING *
        `, [
          input.device.id,
          input.device.deviceIdentifier,
          input.device.displayName,
          input.device.appBuild,
          input.consumedAt
        ]);
        device = mapDevice(inserted.rows[0]);
      }
      await client.query(`
        INSERT INTO hub_device_tokens(id, device_id, token_hash, created_at, last_seen_at)
        VALUES($1, $2, $3, $4, $4)
      `, [input.tokenID, device.id, input.tokenHash, input.consumedAt]);
      await client.query("COMMIT");
      return { kind: "paired", device };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async authenticateDeviceToken(tokenHash: string, seenAt: Date): Promise<DeviceAuthentication | null> {
    const result = await this.pool.query(`
      UPDATE hub_device_tokens AS token SET last_seen_at = $2
      FROM hub_devices AS device
      WHERE token.token_hash = $1 AND token.revoked_at IS NULL
        AND token.device_id = device.id AND device.revoked_at IS NULL
      RETURNING token.id AS token_id, device.*
    `, [tokenHash, seenAt]);
    const row = result.rows[0];
    if (!row) return null;
    await this.pool.query("UPDATE hub_devices SET last_seen_at = $2 WHERE id = $1", [row.id, seenAt]);
    return { tokenID: String(row.token_id), device: mapDevice(row) };
  }

  async listDevices(): Promise<HubDevice[]> {
    const result = await this.pool.query("SELECT * FROM hub_devices ORDER BY paired_at DESC");
    return result.rows.map(mapDevice);
  }

  async revokeDevice(deviceID: string, revokedAt: Date): Promise<boolean> {
    const result = await this.pool.query(`
      WITH revoked_device AS (
        UPDATE hub_devices SET revoked_at = COALESCE(revoked_at, $2)
        WHERE id = $1 RETURNING id
      ), revoked_tokens AS (
        UPDATE hub_device_tokens SET revoked_at = COALESCE(revoked_at, $2)
        WHERE device_id IN (SELECT id FROM revoked_device)
      )
      SELECT id FROM revoked_device
    `, [deviceID, revokedAt]);
    return Boolean(result.rows[0]);
  }

  async createUpload(
    upload: TusUpload,
    limits: UploadReservationLimits,
    capacity: UploadCapacitySnapshot
  ): Promise<{ created: boolean; upload: TusUpload }> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT pg_advisory_xact_lock(hashtext('displaypilot-upload-reservations'))");
      const existing = await client.query(
        "SELECT * FROM upload_sessions WHERE owner_kind = $1 AND owner_id = $2 AND idempotency_key = $3",
        [upload.owner.kind, upload.owner.id, upload.idempotencyKey]
      );
      if (existing.rows[0]) {
        await client.query("COMMIT");
        return { created: false, upload: mapUpload(existing.rows[0]) };
      }
      const reservations = await client.query(`
        SELECT
          COUNT(*)::bigint AS global_sessions,
          COALESCE(SUM(upload_length), 0)::bigint AS global_bytes,
          COALESCE(SUM(GREATEST(upload_length - upload_offset, 0)), 0)::bigint AS global_remaining_bytes,
          COUNT(*) FILTER (WHERE owner_kind = $1 AND owner_id = $2)::bigint AS owner_sessions,
          COALESCE(SUM(upload_length) FILTER (WHERE owner_kind = $1 AND owner_id = $2), 0)::bigint AS owner_bytes
        FROM upload_sessions
        WHERE state IN ('uploading', 'validating') AND expires_at > $3
      `, [upload.owner.kind, upload.owner.id, upload.createdAt]);
      const row = reservations.rows[0] as Record<string, unknown>;
      if (
        Number(row.global_sessions) >= limits.maximumActiveSessions ||
        Number(row.owner_sessions) >= limits.maximumActiveSessionsPerOwner ||
        Number(row.global_bytes) + upload.uploadLength > limits.maximumReservedBytes ||
        Number(row.owner_bytes) + upload.uploadLength > limits.maximumReservedBytesPerOwner
      ) {
        throw new HubFeatureError(429, "tus_upload_quota_exceeded", { "Retry-After": "60" });
      }
      if (capacity.freeBytes - Number(row.global_remaining_bytes) - upload.uploadLength < capacity.minimumFreeBytes) {
        throw new HubFeatureError(507, "upload_storage_capacity_exceeded");
      }
      const inserted = await client.query(`
        INSERT INTO upload_sessions(
          id, device_id, owner_kind, owner_id, idempotency_key, upload_length, upload_offset, file_name,
          media_type, upload_metadata, part_key, state, created_at, updated_at, expires_at
        ) VALUES($1, $2, $3, $4, $5, $6, 0, $7, $8, $9, $10, 'uploading', $11, $11, $12)
        RETURNING *
      `, [
        upload.id,
        upload.deviceID,
        upload.owner.kind,
        upload.owner.id,
        upload.idempotencyKey,
        upload.uploadLength,
        upload.fileName,
        upload.mediaType,
        upload.uploadMetadata,
        upload.partKey,
        upload.createdAt,
        upload.expiresAt
      ]);
      await client.query("COMMIT");
      return { created: true, upload: mapUpload(inserted.rows[0]) };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async activeUploadRemainingBytes(now: Date): Promise<number> {
    const result = await this.pool.query(`
      SELECT COALESCE(SUM(GREATEST(upload_length - upload_offset, 0)), 0)::bigint AS remaining_bytes
      FROM upload_sessions
      WHERE state IN ('uploading', 'validating') AND expires_at > $1
    `, [now]);
    const remaining = Number((result.rows[0] as { remaining_bytes: string | number }).remaining_bytes);
    if (!Number.isSafeInteger(remaining) || remaining < 0) {
      throw new HubFeatureError(500, "upload_capacity_invalid");
    }
    return remaining;
  }

  async findUpload(uploadID: string): Promise<TusUpload | null> {
    const result = await this.pool.query("SELECT * FROM upload_sessions WHERE id = $1", [uploadID]);
    return result.rows[0] ? mapUpload(result.rows[0]) : null;
  }

  async compareAndSetUploadOffset(
    uploadID: string,
    expectedOffset: number,
    newOffset: number,
    updatedAt: Date
  ): Promise<boolean> {
    const result = await this.pool.query(`
      UPDATE upload_sessions SET upload_offset = $3, updated_at = $4
      WHERE id = $1 AND upload_offset = $2 AND state = 'uploading'
      RETURNING id
    `, [uploadID, expectedOffset, newOffset, updatedAt]);
    return Boolean(result.rows[0]);
  }

  async recoverInterruptedUploadValidations(updatedAt: Date): Promise<number> {
    const result = await this.pool.query(`
      UPDATE upload_sessions SET state = 'uploading', error_code = NULL, updated_at = $1
      WHERE state = 'validating'
      RETURNING id
    `, [updatedAt]);
    return result.rows.length;
  }

  async claimExpiredUploads(expiredAt: Date, limit: number): Promise<TusUpload[]> {
    const result = await this.pool.query(`
      WITH candidates AS (
        SELECT id FROM upload_sessions
        WHERE (state IN ('uploading', 'validating') AND expires_at <= $1)
           OR (state = 'failed' AND error_code = 'tus_upload_expired')
        ORDER BY expires_at, id
        FOR UPDATE SKIP LOCKED
        LIMIT $2
      )
      UPDATE upload_sessions AS upload
      SET state = 'failed', error_code = 'tus_upload_expired', updated_at = $1
      FROM candidates
      WHERE upload.id = candidates.id
      RETURNING upload.*
    `, [expiredAt, limit]);
    return result.rows.map(mapUpload);
  }

  async deleteExpiredUpload(uploadID: string): Promise<boolean> {
    const result = await this.pool.query(`
      DELETE FROM upload_sessions
      WHERE id = $1 AND state = 'failed' AND error_code = 'tus_upload_expired'
      RETURNING id
    `, [uploadID]);
    return Boolean(result.rows[0]);
  }

  async setUploadState(
    uploadID: string,
    state: UploadState,
    updatedAt: Date,
    result: { errorCode?: string; videoID?: string; revisionID?: string } = {}
  ): Promise<void> {
    await this.pool.query(`
      UPDATE upload_sessions SET state = $2, updated_at = $3,
        error_code = $4, video_id = COALESCE($5, video_id), revision_id = COALESCE($6, revision_id)
      WHERE id = $1
    `, [
      uploadID,
      state,
      updatedAt,
      result.errorCode ?? null,
      result.videoID ?? null,
      result.revisionID ?? null
    ]);
  }

}
