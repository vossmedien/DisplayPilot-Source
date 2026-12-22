import { randomUUID } from "node:crypto";
import { rm } from "node:fs/promises";
import type { LocalMediaStorage } from "../storage.js";
import { hashAdminPassword, PasswordVerificationGate } from "../passwords.js";
import { hashOpaqueToken, randomOpaqueToken } from "../security.js";
import { conflict, HubFeatureError, notFound, unauthorized } from "./errors.js";
import { MediaMutationLock } from "./media-mutation-lock.js";
import type {
  ChapterMarker,
  HubFeatureStore,
  TranscriptSegment,
  VideoDetail,
  VideoMetadataPatch,
  VideoRecord,
  VideoSearchResult,
  VideoShare
} from "./types.js";

export class VideoService {
  constructor(
    private readonly store: Pick<HubFeatureStore,
      "listVideos" | "listVideoPage" | "getVideoRecord" | "getVideo" | "updateVideoMetadata" | "replaceTranscript" | "replaceChapters" |
      "searchVideos" | "trashVideo" | "restoreVideo" | "permanentlyDeleteVideo" | "listVideoRevisions">,
    private readonly mediaStorage: LocalMediaStorage,
    private readonly trashRetentionDays: number,
    private readonly mediaMutationLock = new MediaMutationLock()
  ) {}

  async list(includeDeleted = false): Promise<Array<VideoRecord & { etag: string }>> {
    return (await this.store.listVideos(includeDeleted)).map((video) => ({ ...video, etag: videoETag(video) }));
  }

  async page(trashOnly: boolean, offset: number, limit: number): Promise<{
    videos: Array<VideoRecord & { etag: string }>;
    total: number;
  }> {
    const page = await this.store.listVideoPage(trashOnly, offset, limit);
    return {
      videos: page.videos.map((video) => ({ ...video, etag: videoETag(video) })),
      total: page.total
    };
  }

  async get(videoID: string, includeDeleted = false): Promise<VideoDetail & { etag: string }> {
    const video = await this.store.getVideo(videoID, includeDeleted);
    if (!video) throw notFound("video_not_found");
    return { ...video, etag: videoETag(video) };
  }

  async updateMetadata(
    videoID: string,
    ifMatch: string | undefined,
    patch: VideoMetadataPatch,
    now = new Date()
  ): Promise<VideoDetail & { etag: string }> {
    return this.mutate(videoID, ifMatch, (expected) =>
      this.store.updateVideoMetadata(videoID, expected, patch, now)
    );
  }

  async replaceTranscript(
    videoID: string,
    ifMatch: string | undefined,
    segments: TranscriptSegment[],
    now = new Date()
  ): Promise<VideoDetail & { etag: string }> {
    return this.mutate(videoID, ifMatch, (expected, current) => {
      validateTranscript(segments, current.durationMs);
      return this.store.replaceTranscript(videoID, expected, segments, now);
    });
  }

  async replaceChapters(
    videoID: string,
    ifMatch: string | undefined,
    chapters: ChapterMarker[],
    now = new Date()
  ): Promise<VideoDetail & { etag: string }> {
    return this.mutate(videoID, ifMatch, (expected, current) => {
      validateChapters(chapters, current.durationMs);
      return this.store.replaceChapters(videoID, expected, chapters, now);
    });
  }

  async search(query: string, limit = 50): Promise<VideoSearchResult[]> {
    const normalized = query.trim();
    if (normalized.length < 2 || normalized.length > 200) {
      throw new HubFeatureError(400, "search_query_invalid");
    }
    return this.store.searchVideos(normalized, Math.min(Math.max(limit, 1), 100));
  }

  async revisions(videoID: string, offset: number, limit: number): Promise<{
    revisions: Array<{
      id: string;
      revisionNumber: number;
      sourceRevision: number;
      packageChecksum: string;
      createdAt: string;
      current: boolean;
    }>;
    total: number;
  }> {
    const video = await this.store.getVideoRecord(videoID, true);
    if (!video) throw notFound("video_not_found");
    const page = await this.store.listVideoRevisions(videoID, offset, limit);
    return {
      revisions: page.revisions.map((revision) => ({
        id: revision.id,
        revisionNumber: revision.revisionNumber,
        sourceRevision: revision.sourceRevision,
        packageChecksum: revision.packageChecksum,
        createdAt: revision.createdAt.toISOString(),
        current: revision.id === video.currentRevisionID
      })),
      total: page.total
    };
  }

  async trash(videoID: string, ifMatch: string | undefined, now = new Date()): Promise<VideoDetail & { etag: string }> {
    const purgeAfter = new Date(now.getTime() + this.trashRetentionDays * 24 * 60 * 60 * 1_000);
    return this.mutate(videoID, ifMatch, (expected) =>
      this.store.trashVideo(videoID, expected, now, purgeAfter)
    );
  }

  async restore(videoID: string, ifMatch: string | undefined, now = new Date()): Promise<VideoDetail & { etag: string }> {
    const current = await this.store.getVideo(videoID, true);
    if (!current?.deletedAt) throw notFound("trashed_video_not_found");
    const expected = parseIfMatch(ifMatch, current);
    const restored = await this.store.restoreVideo(videoID, expected, now);
    if (!restored) throw await this.concurrencyError(videoID);
    return { ...restored, etag: videoETag(restored) };
  }

  async permanentlyDelete(videoID: string, confirmation: string, ifMatch?: string): Promise<void> {
    if (confirmation !== videoID) throw new HubFeatureError(400, "permanent_delete_confirmation_invalid");
    const current = await this.store.getVideo(videoID, true);
    if (!current?.deletedAt) throw notFound("trashed_video_not_found");
    const expected = parseIfMatch(ifMatch, current);
    if (!await this.deleteTrashed(videoID, expected)) throw await this.concurrencyError(videoID);
  }

  async purgeExpired(videoID: string, now = new Date()): Promise<boolean> {
    const current = await this.store.getVideo(videoID, true);
    if (!current?.deletedAt || !current.purgeAfter || current.purgeAfter > now) return false;
    return this.deleteTrashed(videoID, current.contentRevision);
  }

  private async deleteTrashed(videoID: string, expectedRevision: number): Promise<boolean> {
    return this.mediaMutationLock.run(async () => {
      const storageKeys = await this.store.permanentlyDeleteVideo(videoID, expectedRevision);
      if (!storageKeys) return false;
      await Promise.all(storageKeys.map(async (key) => {
        try {
          const path = this.mediaStorage.resolveObjectPath(key);
          await rm(path, { recursive: true, force: true });
        } catch {
          // The committed database deletion is the irreversible success point.
          // Any surviving directory is now unreferenced and the durable media
          // sweep retries its physical removal after the configured grace.
        }
      }));
      return true;
    });
  }

  private async mutate(
    videoID: string,
    ifMatch: string | undefined,
    operation: (expectedRevision: number, current: VideoDetail) => Promise<VideoDetail | null>
  ): Promise<VideoDetail & { etag: string }> {
    const current = await this.store.getVideo(videoID, false);
    if (!current) throw notFound("video_not_found");
    const expected = parseIfMatch(ifMatch, current);
    const updated = await operation(expected, current);
    if (!updated) throw await this.concurrencyError(videoID);
    return { ...updated, etag: videoETag(updated) };
  }

  private async concurrencyError(videoID: string): Promise<HubFeatureError> {
    const current = await this.store.getVideo(videoID, true);
    return conflict("video_revision_conflict", current ? { ETag: videoETag(current) } : {});
  }
}

export interface PublicShareAccess {
  shareID: string;
  videoID: string;
  title: string;
  description: string;
  language: string;
  durationMs: number;
  mediaRevision: number;
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
  deepLinkBase: string;
}

export interface PlaybackAuthorization {
  shareID: string;
  video: VideoRecord;
}

export class ShareService {
  constructor(private readonly store: Pick<HubFeatureStore,
    "getVideo" | "insertShare" | "listShares" | "findShareByTokenHash" |
    "insertSharePlaybackGrant" | "findShareByPlaybackGrantHash" | "revokeShare">,
  private readonly passwordVerifications = new PasswordVerificationGate()) {}

  async create(input: {
    videoID: string;
    password?: string;
    expiresAt?: Date;
  }, now = new Date()): Promise<{ shareID: string; shareToken: string; expiresAt: string | null }> {
    const video = await this.store.getVideo(input.videoID, false);
    if (!video) throw notFound("video_not_found");
    if (input.expiresAt && input.expiresAt <= now) throw new HubFeatureError(400, "share_expiry_invalid");
    if (input.password && (input.password.length < 12 || input.password.length > 256)) {
      throw new HubFeatureError(400, "share_password_invalid");
    }
    const shareToken = `dps_${randomOpaqueToken()}`;
    const share: VideoShare = {
      id: randomUUID(),
      videoID: input.videoID,
      tokenHash: hashOpaqueToken(shareToken),
      passwordHash: input.password ? await hashAdminPassword(input.password) : null,
      createdAt: now,
      expiresAt: input.expiresAt ?? null,
      revokedAt: null
    };
    await this.store.insertShare(share);
    return {
      shareID: share.id,
      shareToken,
      expiresAt: share.expiresAt?.toISOString() ?? null
    };
  }

  async list(videoID: string): Promise<Array<{
    id: string;
    videoID: string;
    passwordProtected: boolean;
    createdAt: string;
    expiresAt: string | null;
    revokedAt: string | null;
  }>> {
    return (await this.store.listShares(videoID)).map((share) => ({
      id: share.id,
      videoID: share.videoID,
      passwordProtected: Boolean(share.passwordHash),
      createdAt: share.createdAt.toISOString(),
      expiresAt: share.expiresAt?.toISOString() ?? null,
      revokedAt: share.revokedAt?.toISOString() ?? null
    }));
  }

  async access(rawToken: string, password: string | undefined, now = new Date()): Promise<PublicShareAccess> {
    return (await this.resolveAccess(rawToken, password, now)).access;
  }

  private async resolveAccess(
    rawToken: string,
    password: string | undefined,
    now: Date
  ): Promise<{ access: PublicShareAccess; video: VideoRecord }> {
    if (!rawToken.startsWith("dps_") || rawToken.length < 40 || rawToken.length > 128) {
      throw unauthorized("share_invalid");
    }
    const match = await this.store.findShareByTokenHash(hashOpaqueToken(rawToken));
    if (
      !match ||
      match.share.revokedAt ||
      match.share.expiresAt && match.share.expiresAt <= now ||
      match.video.deletedAt
    ) {
      throw unauthorized("share_invalid");
    }
    if (match.share.passwordHash) {
      const valid = password && await this.passwordVerifications.verify(match.share.passwordHash, password);
      if (!valid) throw unauthorized("share_password_invalid");
    }
    const detail = await this.store.getVideo(match.video.videoID, false);
    if (!detail) throw unauthorized("share_invalid");
    return { access: {
      shareID: match.share.id,
      videoID: detail.videoID,
      title: detail.title,
      description: detail.description,
      language: detail.language,
      durationMs: detail.durationMs,
      mediaRevision: detail.currentMediaRevision,
      transcript: detail.transcript,
      chapters: detail.chapters,
      deepLinkBase: `/#/share/${rawToken}?t=`
    }, video: detail };
  }

  async createPlaybackGrant(
    rawToken: string,
    password: string | undefined,
    now = new Date()
  ): Promise<{ access: PublicShareAccess; video: VideoRecord; rawGrant: string; expiresAt: Date }> {
    const resolved = await this.resolveAccess(rawToken, password, now);
    const { access } = resolved;
    const rawGrant = `dpg_${randomOpaqueToken()}`;
    const expiresAt = new Date(now.getTime() + 12 * 60 * 60 * 1_000);
    await this.store.insertSharePlaybackGrant({
      tokenHash: hashOpaqueToken(rawGrant),
      shareID: access.shareID,
      createdAt: now,
      expiresAt
    });
    return { access, video: resolved.video, rawGrant, expiresAt };
  }

  async authorizePlayback(
    rawGrant: string | undefined,
    shareID: string,
    now = new Date()
  ): Promise<PlaybackAuthorization> {
    if (!rawGrant?.startsWith("dpg_") || rawGrant.length < 40 || rawGrant.length > 128) {
      throw unauthorized("share_invalid");
    }
    const match = await this.store.findShareByPlaybackGrantHash(
      hashOpaqueToken(rawGrant),
      shareID,
      now
    );
    if (!match) throw unauthorized("share_invalid");
    return { shareID: match.share.id, video: match.video };
  }

  async revoke(shareID: string, now = new Date()): Promise<void> {
    if (!await this.store.revokeShare(shareID, now)) throw notFound("share_not_found");
  }
}

export function videoETag(video: Pick<VideoRecord, "videoID" | "contentRevision">): string {
  return `"dpvideo:${video.videoID}:${video.contentRevision}"`;
}

function parseIfMatch(value: string | undefined, current: VideoRecord): number {
  if (!value) throw new HubFeatureError(428, "if_match_required", { ETag: videoETag(current) });
  if (value !== videoETag(current)) throw conflict("video_revision_conflict", { ETag: videoETag(current) });
  return current.contentRevision;
}

function validateTranscript(segments: readonly TranscriptSegment[], durationMs: number): void {
  let previousStart = -1;
  for (const segment of segments) {
    if (
      segment.startMs < previousStart ||
      segment.endMs <= segment.startMs ||
      segment.endMs > durationMs ||
      !segment.text.trim()
    ) throw new HubFeatureError(400, "transcript_invalid");
    previousStart = segment.startMs;
  }
}

function validateChapters(chapters: readonly ChapterMarker[], durationMs: number): void {
  let previousEnd = 0;
  for (const chapter of chapters) {
    if (
      chapter.startMs < previousEnd ||
      chapter.endMs <= chapter.startMs ||
      chapter.endMs > durationMs ||
      !chapter.title.trim()
    ) throw new HubFeatureError(400, "chapters_invalid");
    previousEnd = chapter.endMs;
  }
}
