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

type Queryable = Pick<pg.Pool | pg.PoolClient, "query">;

export const videoRecordQuery = `
  SELECT video.*, revision.revision_number, revision.storage_key
  FROM videos AS video
  JOIN video_revisions AS revision ON revision.id = video.current_revision_id
`;

export async function readVideoRecord(
  database: Queryable,
  videoID: string,
  includeDeleted: boolean
): Promise<VideoRecord | null> {
  const result = await database.query(`${videoRecordQuery}
    WHERE video.video_id = $1 ${includeDeleted ? "" : "AND video.deleted_at IS NULL"}
  `, [videoID]);
  return result.rows[0] ? mapVideoRecord(result.rows[0]) : null;
}

export async function replaceTranscriptRows(database: Queryable, videoID: string, segments: TranscriptSegment[]): Promise<void> {
  await database.query("DELETE FROM video_transcript_segments WHERE video_id = $1", [videoID]);
  if (segments.length === 0) return;
  await database.query(`
    INSERT INTO video_transcript_segments(video_id, id, position, start_ms, end_ms, text, speaker, confidence)
    SELECT $1, item.id, item.position, item.start_ms, item.end_ms, item.text, item.speaker, item.confidence
    FROM jsonb_to_recordset($2::jsonb) AS item(
      id uuid, position integer, start_ms bigint, end_ms bigint, text text, speaker text, confidence double precision
    )
  `, [videoID, JSON.stringify(segments.map((segment, position) => ({
    id: segment.id,
    position,
    start_ms: segment.startMs,
    end_ms: segment.endMs,
    text: segment.text,
    speaker: segment.speaker ?? null,
    confidence: segment.confidence ?? null
  })))]);
}

export async function replaceChapterRows(database: Queryable, videoID: string, chapters: ChapterMarker[]): Promise<void> {
  await database.query("DELETE FROM video_chapters WHERE video_id = $1", [videoID]);
  if (chapters.length === 0) return;
  await database.query(`
    INSERT INTO video_chapters(video_id, id, position, start_ms, end_ms, title, summary, keywords)
    SELECT $1, item.id, item.position, item.start_ms, item.end_ms, item.title, item.summary, item.keywords
    FROM jsonb_to_recordset($2::jsonb) AS item(
      id uuid, position integer, start_ms bigint, end_ms bigint, title text, summary text, keywords jsonb
    )
  `, [videoID, JSON.stringify(chapters.map((chapter, position) => ({
    id: chapter.id,
    position,
    start_ms: chapter.startMs,
    end_ms: chapter.endMs,
    title: chapter.title,
    summary: chapter.summary,
    keywords: chapter.keywords ?? []
  })))]);
}

export async function markUploadCompleted(
  database: Queryable,
  uploadID: string,
  videoID: string,
  revisionID: string,
  now: Date
): Promise<void> {
  const result = await database.query(`
    UPDATE upload_sessions SET state = 'completed', video_id = $2, revision_id = $3,
      error_code = NULL, updated_at = $4
    WHERE id = $1 AND state = 'validating' RETURNING id
  `, [uploadID, videoID, revisionID, now]);
  if (!result.rows[0]) throw new Error("Upload state changed during media promotion");
}

export function mapDevice(row: Record<string, unknown>): HubDevice {
  return {
    id: String(row.id),
    deviceIdentifier: String(row.device_identifier),
    displayName: String(row.display_name),
    appBuild: String(row.app_build),
    pairedAt: new Date(row.paired_at as string | Date),
    lastSeenAt: new Date(row.last_seen_at as string | Date),
    revokedAt: row.revoked_at ? new Date(row.revoked_at as string | Date) : null
  };
}

export function mapUpload(row: Record<string, unknown>): TusUpload {
  return {
    id: String(row.id),
    owner: {
      kind: row.owner_kind as "device" | "admin",
      id: String(row.owner_id)
    },
    deviceID: row.device_id ? String(row.device_id) : null,
    idempotencyKey: String(row.idempotency_key),
    uploadLength: Number(row.upload_length),
    uploadOffset: Number(row.upload_offset),
    fileName: String(row.file_name),
    mediaType: String(row.media_type),
    uploadMetadata: String(row.upload_metadata),
    partKey: String(row.part_key),
    state: row.state as UploadState,
    errorCode: row.error_code ? String(row.error_code) : null,
    videoID: row.video_id ? String(row.video_id) : null,
    revisionID: row.revision_id ? String(row.revision_id) : null,
    createdAt: new Date(row.created_at as string | Date),
    updatedAt: new Date(row.updated_at as string | Date),
    expiresAt: new Date(row.expires_at as string | Date)
  };
}

export function mapVideoRevision(row: Record<string, unknown>): VideoRevisionRecord {
  return {
    id: String(row.id),
    videoID: String(row.video_id),
    revisionNumber: Number(row.revision_number),
    sourceRevision: Number(row.source_revision),
    packageChecksum: String(row.package_checksum),
    storageKey: String(row.storage_key),
    createdAt: new Date(row.created_at as string | Date)
  };
}

export function mapVideoRecord(row: Record<string, unknown>): VideoRecord {
  return {
    videoID: String(row.video_id),
    title: String(row.title),
    description: String(row.description),
    language: String(row.language),
    durationMs: Number(row.duration_ms),
    contentRevision: Number(row.content_revision),
    currentRevisionID: String(row.current_revision_id),
    currentMediaRevision: Number(row.revision_number),
    storageKey: String(row.storage_key),
    createdAt: new Date(row.created_at as string | Date),
    updatedAt: new Date(row.updated_at as string | Date),
    deletedAt: row.deleted_at ? new Date(row.deleted_at as string | Date) : null,
    purgeAfter: row.purge_after ? new Date(row.purge_after as string | Date) : null
  };
}

export function mapTranscript(row: Record<string, unknown>): TranscriptSegment {
  return {
    id: String(row.id),
    startMs: Number(row.start_ms),
    endMs: Number(row.end_ms),
    text: String(row.text),
    ...(row.speaker ? { speaker: String(row.speaker) } : {}),
    ...(row.confidence === null || row.confidence === undefined ? {} : { confidence: Number(row.confidence) })
  };
}

export function mapChapter(row: Record<string, unknown>): ChapterMarker {
  return {
    id: String(row.id),
    startMs: Number(row.start_ms),
    endMs: Number(row.end_ms),
    title: String(row.title),
    summary: String(row.summary),
    keywords: Array.isArray(row.keywords) ? row.keywords.map(String) : []
  };
}

export function mapShare(row: Record<string, unknown>): VideoShare {
  return {
    id: String(row.id),
    videoID: String(row.video_id),
    tokenHash: String(row.token_hash),
    passwordHash: row.password_hash ? String(row.password_hash) : null,
    createdAt: new Date(row.created_at as string | Date),
    expiresAt: row.expires_at ? new Date(row.expires_at as string | Date) : null,
    revokedAt: row.revoked_at ? new Date(row.revoked_at as string | Date) : null
  };
}
