import type {
  ChapterMarker,
  DeviceAuthentication,
  HubDevice,
  HubFeatureStore,
  PairingCodeRecord,
  PairingExchangeInput,
  PairingExchangeResult,
  PromoteVideoInput,
  PromoteVideoResult,
  PublicShareRecord,
  SharePlaybackGrant,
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
} from "../../src/features/types.js";
import { HubFeatureError } from "../../src/features/errors.js";

interface TokenRow {
  id: string;
  deviceID: string;
  revokedAt: Date | null;
}

export class MemoryHubFeatureStore implements HubFeatureStore {
  readonly pairingCodes = new Map<string, PairingCodeRecord & { consumedAt: Date | null }>();
  readonly devices = new Map<string, HubDevice>();
  readonly tokenHashes = new Map<string, TokenRow>();
  readonly uploads = new Map<string, TusUpload>();
  readonly videos = new Map<string, VideoDetail>();
  readonly revisionStorage = new Map<string, string[]>();
  readonly revisions = new Map<string, VideoRevisionRecord[]>();
  readonly packageChecksums = new Map<string, Set<string>>();
  readonly videoOwners = new Map<string, { kind: "device" | "admin"; id: string }>();
  readonly shares = new Map<string, VideoShare>();
  readonly playbackGrants = new Map<string, SharePlaybackGrant>();

  async insertPairingCode(record: PairingCodeRecord): Promise<boolean> {
    if (this.pairingCodes.has(record.codeHash)) return false;
    this.pairingCodes.set(record.codeHash, { ...structuredClone(record), consumedAt: null });
    return true;
  }

  async exchangePairingCode(input: PairingExchangeInput): Promise<PairingExchangeResult> {
    const code = this.pairingCodes.get(input.codeHash);
    if (!code || code.consumedAt || code.expiresAt <= input.consumedAt) return { kind: "invalid" };

    const existing = [...this.devices.values()].find(
      (device) => device.deviceIdentifier === input.device.deviceIdentifier
    );
    if (existing) {
      const continuity = input.continuityTokenHash
        ? this.tokenHashes.get(input.continuityTokenHash)
        : null;
      if (!continuity || continuity.deviceID !== existing.id || continuity.revokedAt || existing.revokedAt) {
        return { kind: "invalid" };
      }
    } else if (input.continuityTokenHash) {
      return { kind: "invalid" };
    }
    code.consumedAt = input.consumedAt;
    const device: HubDevice = existing
      ? {
        ...existing,
        displayName: input.device.displayName,
        appBuild: input.device.appBuild,
        pairedAt: input.consumedAt,
        lastSeenAt: input.consumedAt,
        revokedAt: null
      }
      : structuredClone(input.device);
    this.devices.set(device.id, device);
    if (existing) {
      for (const token of this.tokenHashes.values()) {
        if (token.deviceID === existing.id) token.revokedAt ??= input.consumedAt;
      }
    }
    this.tokenHashes.set(input.tokenHash, { id: input.tokenID, deviceID: device.id, revokedAt: null });
    return { kind: "paired", device: structuredClone(device) };
  }

  async authenticateDeviceToken(tokenHash: string, seenAt: Date): Promise<DeviceAuthentication | null> {
    const token = this.tokenHashes.get(tokenHash);
    if (!token || token.revokedAt) return null;
    const device = this.devices.get(token.deviceID);
    if (!device || device.revokedAt) return null;
    device.lastSeenAt = seenAt;
    return { tokenID: token.id, device: structuredClone(device) };
  }

  async listDevices(): Promise<HubDevice[]> {
    return [...this.devices.values()].map((device) => structuredClone(device));
  }

  async revokeDevice(deviceID: string, revokedAt: Date): Promise<boolean> {
    const device = this.devices.get(deviceID);
    if (!device) return false;
    device.revokedAt ??= revokedAt;
    for (const token of this.tokenHashes.values()) {
      if (token.deviceID === deviceID) token.revokedAt ??= revokedAt;
    }
    return true;
  }

  async createUpload(
    upload: TusUpload,
    limits: UploadReservationLimits,
    capacity: UploadCapacitySnapshot
  ): Promise<{ created: boolean; upload: TusUpload }> {
    const existing = [...this.uploads.values()].find(
      (candidate) => candidate.owner.kind === upload.owner.kind && candidate.owner.id === upload.owner.id &&
        candidate.idempotencyKey === upload.idempotencyKey
    );
    if (existing) return { created: false, upload: structuredClone(existing) };
    const active = [...this.uploads.values()].filter(
      (candidate) => (candidate.state === "uploading" || candidate.state === "validating") &&
        candidate.expiresAt > upload.createdAt
    );
    const ownerActive = active.filter(
      (candidate) => candidate.owner.kind === upload.owner.kind && candidate.owner.id === upload.owner.id
    );
    if (
      active.length >= limits.maximumActiveSessions ||
      ownerActive.length >= limits.maximumActiveSessionsPerOwner ||
      active.reduce((total, candidate) => total + candidate.uploadLength, 0) + upload.uploadLength > limits.maximumReservedBytes ||
      ownerActive.reduce((total, candidate) => total + candidate.uploadLength, 0) + upload.uploadLength > limits.maximumReservedBytesPerOwner
    ) {
      throw new HubFeatureError(429, "tus_upload_quota_exceeded", { "Retry-After": "60" });
    }
    const remainingBytes = active.reduce(
      (total, candidate) => total + Math.max(0, candidate.uploadLength - candidate.uploadOffset),
      0
    );
    if (capacity.freeBytes - remainingBytes - upload.uploadLength < capacity.minimumFreeBytes) {
      throw new HubFeatureError(507, "upload_storage_capacity_exceeded");
    }
    this.uploads.set(upload.id, structuredClone(upload));
    return { created: true, upload: structuredClone(upload) };
  }

  async activeUploadRemainingBytes(now: Date): Promise<number> {
    return [...this.uploads.values()]
      .filter((upload) => (upload.state === "uploading" || upload.state === "validating") && upload.expiresAt > now)
      .reduce((total, upload) => total + Math.max(0, upload.uploadLength - upload.uploadOffset), 0);
  }

  async findUpload(uploadID: string): Promise<TusUpload | null> {
    const upload = this.uploads.get(uploadID);
    return upload ? structuredClone(upload) : null;
  }

  async compareAndSetUploadOffset(
    uploadID: string,
    expectedOffset: number,
    newOffset: number,
    updatedAt: Date
  ): Promise<boolean> {
    const upload = this.uploads.get(uploadID);
    if (!upload || upload.state !== "uploading" || upload.uploadOffset !== expectedOffset) return false;
    upload.uploadOffset = newOffset;
    upload.updatedAt = updatedAt;
    return true;
  }

  async recoverInterruptedUploadValidations(updatedAt: Date): Promise<number> {
    let recovered = 0;
    for (const upload of this.uploads.values()) {
      if (upload.state !== "validating") continue;
      upload.state = "uploading";
      upload.errorCode = null;
      upload.updatedAt = updatedAt;
      recovered += 1;
    }
    return recovered;
  }

  async claimExpiredUploads(expiredAt: Date, limit: number): Promise<TusUpload[]> {
    const claimed: TusUpload[] = [];
    for (const upload of [...this.uploads.values()].sort((left, right) => left.expiresAt.getTime() - right.expiresAt.getTime())) {
      if (claimed.length >= limit) break;
      if (!(
        (upload.state === "uploading" || upload.state === "validating") && upload.expiresAt <= expiredAt ||
        upload.state === "failed" && upload.errorCode === "tus_upload_expired"
      )) continue;
      upload.state = "failed";
      upload.errorCode = "tus_upload_expired";
      upload.updatedAt = expiredAt;
      claimed.push(structuredClone(upload));
    }
    return claimed;
  }

  async deleteExpiredUpload(uploadID: string): Promise<boolean> {
    const upload = this.uploads.get(uploadID);
    if (!upload || upload.state !== "failed" || upload.errorCode !== "tus_upload_expired") return false;
    return this.uploads.delete(uploadID);
  }

  async setUploadState(
    uploadID: string,
    state: UploadState,
    updatedAt: Date,
    result: { errorCode?: string; videoID?: string; revisionID?: string } = {}
  ): Promise<void> {
    const upload = this.uploads.get(uploadID);
    if (!upload) return;
    upload.state = state;
    upload.updatedAt = updatedAt;
    upload.errorCode = result.errorCode ?? null;
    if (result.videoID) upload.videoID = result.videoID;
    if (result.revisionID) upload.revisionID = result.revisionID;
  }

  async promoteVideoRevision(input: PromoteVideoInput): Promise<PromoteVideoResult> {
    const videoID = input.validated.manifest.videoID;
    const existing = this.videos.get(videoID);
    const existingOwner = this.videoOwners.get(videoID);
    if (existing?.deletedAt) throw new HubFeatureError(409, "dpvideo_video_trashed");
    if (existing && input.owner.kind === "device" && (
      existingOwner?.kind !== "device" || existingOwner.id !== input.owner.id
    )) {
      throw new HubFeatureError(403, "dpvideo_video_owner_mismatch");
    }
    const checksums = this.packageChecksums.get(videoID) ?? new Set<string>();
    if (checksums.has(input.validated.packageChecksum) && existing) {
      const upload = this.uploads.get(input.uploadID);
      if (upload) {
        upload.state = "completed";
        upload.videoID = existing.videoID;
        upload.revisionID = existing.currentRevisionID;
        upload.updatedAt = input.now;
      }
      return { kind: "duplicate", video: videoRecord(existing) };
    }
    checksums.add(input.validated.packageChecksum);
    this.packageChecksums.set(videoID, checksums);
    const mediaRevision = (existing?.currentMediaRevision ?? 0) + 1;
    const manifest = input.validated.manifest;
    const detail: VideoDetail = {
      videoID,
      title: manifest.title,
      description: manifest.description,
      language: manifest.language,
      durationMs: manifest.durationMs,
      contentRevision: existing ? existing.contentRevision + 1 : 1,
      currentRevisionID: input.revisionID,
      currentMediaRevision: mediaRevision,
      storageKey: input.storageKey,
      createdAt: existing?.createdAt ?? input.now,
      updatedAt: input.now,
      deletedAt: existing?.deletedAt ?? null,
      purgeAfter: existing?.purgeAfter ?? null,
      transcript: structuredClone(input.validated.transcript),
      chapters: structuredClone(input.validated.chapters)
    };
    this.videos.set(videoID, detail);
    if (!existing) this.videoOwners.set(videoID, structuredClone(input.owner));
    const keys = this.revisionStorage.get(videoID) ?? [];
    keys.push(input.storageKey);
    this.revisionStorage.set(videoID, keys);
    const revisions = this.revisions.get(videoID) ?? [];
    revisions.push({
      id: input.revisionID,
      videoID,
      revisionNumber: mediaRevision,
      sourceRevision: manifest.revision,
      packageChecksum: input.validated.packageChecksum,
      storageKey: input.storageKey,
      createdAt: input.now
    });
    this.revisions.set(videoID, revisions);
    const upload = this.uploads.get(input.uploadID);
    if (upload) {
      upload.state = "completed";
      upload.videoID = videoID;
      upload.revisionID = input.revisionID;
      upload.updatedAt = input.now;
    }
    return { kind: "created", video: videoRecord(detail) };
  }

  async listVideos(includeDeleted: boolean): Promise<VideoRecord[]> {
    return [...this.videos.values()]
      .filter((video) => includeDeleted || !video.deletedAt)
      .sort(compareVideos)
      .map(videoRecord);
  }

  async listVideoPage(
    trashOnly: boolean,
    offset: number,
    limit: number
  ): Promise<{ videos: VideoRecord[]; total: number }> {
    const matching = [...this.videos.values()]
      .filter((video) => trashOnly ? Boolean(video.deletedAt) : !video.deletedAt)
      .sort(compareVideos);
    return {
      videos: matching.slice(offset, offset + limit).map(videoRecord),
      total: matching.length
    };
  }

  async listExpiredTrashVideoIDs(now: Date, limit: number): Promise<string[]> {
    return [...this.videos.values()]
      .filter((video) => video.deletedAt && video.purgeAfter && video.purgeAfter <= now)
      .sort((left, right) => (left.purgeAfter?.getTime() ?? 0) - (right.purgeAfter?.getTime() ?? 0))
      .slice(0, limit)
      .map((video) => video.videoID);
  }

  async listVideoRevisions(
    videoID: string,
    offset: number,
    limit: number
  ): Promise<{ revisions: VideoRevisionRecord[]; total: number }> {
    const all = [...(this.revisions.get(videoID) ?? [])].reverse();
    return { revisions: structuredClone(all.slice(offset, offset + limit)), total: all.length };
  }

  async isStorageKeyReferenced(storageKey: string): Promise<boolean> {
    return [...this.revisions.values()].some((revisions) =>
      revisions.some((revision) => revision.storageKey === storageKey)
    );
  }

  async getVideo(videoID: string, includeDeleted: boolean): Promise<VideoDetail | null> {
    const video = this.videos.get(videoID);
    return video && (includeDeleted || !video.deletedAt) ? structuredClone(video) : null;
  }

  async getVideoRecord(videoID: string, includeDeleted: boolean): Promise<VideoRecord | null> {
    const video = this.videos.get(videoID);
    return video && (includeDeleted || !video.deletedAt) ? videoRecord(video) : null;
  }

  async updateVideoMetadata(
    videoID: string,
    expectedRevision: number,
    patch: VideoMetadataPatch,
    now: Date
  ): Promise<VideoDetail | null> {
    const video = this.mutableVideo(videoID, expectedRevision);
    if (!video) return null;
    if (patch.title !== undefined) video.title = patch.title;
    if (patch.description !== undefined) video.description = patch.description;
    if (patch.language !== undefined) video.language = patch.language;
    bump(video, now);
    return structuredClone(video);
  }

  async replaceTranscript(
    videoID: string,
    expectedRevision: number,
    segments: TranscriptSegment[],
    now: Date
  ): Promise<VideoDetail | null> {
    const video = this.mutableVideo(videoID, expectedRevision);
    if (!video) return null;
    video.transcript = structuredClone(segments);
    bump(video, now);
    return structuredClone(video);
  }

  async replaceChapters(
    videoID: string,
    expectedRevision: number,
    chapters: ChapterMarker[],
    now: Date
  ): Promise<VideoDetail | null> {
    const video = this.mutableVideo(videoID, expectedRevision);
    if (!video) return null;
    video.chapters = structuredClone(chapters);
    bump(video, now);
    return structuredClone(video);
  }

  async searchVideos(query: string, limit: number): Promise<VideoSearchResult[]> {
    const needle = query.toLocaleLowerCase("en-US");
    const results: VideoSearchResult[] = [];
    for (const video of this.videos.values()) {
      if (video.deletedAt) continue;
      if (`${video.title} ${video.description}`.toLocaleLowerCase("en-US").includes(needle)) {
        results.push(searchResult(video, 0, "metadata", `${video.title} — ${video.description}`));
      }
      for (const segment of video.transcript) {
        if (segment.text.toLocaleLowerCase("en-US").includes(needle)) {
          results.push(searchResult(video, segment.startMs, "transcript", segment.text));
        }
      }
      for (const chapter of video.chapters) {
        if (`${chapter.title} ${chapter.summary}`.toLocaleLowerCase("en-US").includes(needle)) {
          results.push(searchResult(video, chapter.startMs, "chapter", `${chapter.title} — ${chapter.summary}`));
        }
      }
    }
    return results.slice(0, limit);
  }

  async trashVideo(
    videoID: string,
    expectedRevision: number,
    deletedAt: Date,
    purgeAfter: Date
  ): Promise<VideoDetail | null> {
    const video = this.mutableVideo(videoID, expectedRevision);
    if (!video) return null;
    video.deletedAt = deletedAt;
    video.purgeAfter = purgeAfter;
    bump(video, deletedAt);
    return structuredClone(video);
  }

  async restoreVideo(videoID: string, expectedRevision: number, restoredAt: Date): Promise<VideoDetail | null> {
    const video = this.videos.get(videoID);
    if (!video || !video.deletedAt || video.contentRevision !== expectedRevision) return null;
    video.deletedAt = null;
    video.purgeAfter = null;
    bump(video, restoredAt);
    return structuredClone(video);
  }

  async permanentlyDeleteVideo(videoID: string, expectedRevision: number): Promise<string[] | null> {
    const video = this.videos.get(videoID);
    if (!video?.deletedAt || video.contentRevision !== expectedRevision) return null;
    this.videos.delete(videoID);
    this.videoOwners.delete(videoID);
    this.revisions.delete(videoID);
    const removedShareIDs = new Set<string>();
    for (const [id, share] of this.shares) {
      if (share.videoID !== videoID) continue;
      removedShareIDs.add(id);
      this.shares.delete(id);
    }
    for (const [tokenHash, grant] of this.playbackGrants) {
      if (removedShareIDs.has(grant.shareID)) this.playbackGrants.delete(tokenHash);
    }
    return this.revisionStorage.get(videoID) ?? [];
  }

  async insertShare(share: VideoShare): Promise<void> {
    this.shares.set(share.id, structuredClone(share));
  }

  async listShares(videoID: string): Promise<VideoShare[]> {
    return [...this.shares.values()]
      .filter((share) => share.videoID === videoID)
      .map((share) => structuredClone(share));
  }

  async findShareByTokenHash(tokenHash: string): Promise<PublicShareRecord | null> {
    const share = [...this.shares.values()].find((candidate) => candidate.tokenHash === tokenHash);
    if (!share) return null;
    const video = this.videos.get(share.videoID);
    return video ? { share: structuredClone(share), video: videoRecord(video) } : null;
  }

  async insertSharePlaybackGrant(grant: SharePlaybackGrant): Promise<void> {
    for (const [tokenHash, existing] of this.playbackGrants) {
      if (existing.expiresAt <= grant.createdAt) this.playbackGrants.delete(tokenHash);
    }
    while (this.playbackGrants.size >= 10_000) {
      const oldest = this.playbackGrants.keys().next().value as string | undefined;
      if (!oldest) break;
      this.playbackGrants.delete(oldest);
    }
    this.playbackGrants.set(grant.tokenHash, structuredClone(grant));
  }

  async findShareByPlaybackGrantHash(
    tokenHash: string,
    shareID: string,
    now: Date
  ): Promise<PublicShareRecord | null> {
    const grant = this.playbackGrants.get(tokenHash);
    if (!grant || grant.shareID !== shareID || grant.expiresAt <= now) {
      if (grant?.expiresAt && grant.expiresAt <= now) this.playbackGrants.delete(tokenHash);
      return null;
    }
    const share = this.shares.get(shareID);
    const video = share ? this.videos.get(share.videoID) : null;
    if (!share || share.revokedAt || share.expiresAt && share.expiresAt <= now || !video || video.deletedAt) {
      return null;
    }
    return { share: structuredClone(share), video: videoRecord(video) };
  }

  async revokeShare(shareID: string, revokedAt: Date): Promise<boolean> {
    const share = this.shares.get(shareID);
    if (!share) return false;
    share.revokedAt ??= revokedAt;
    return true;
  }

  private mutableVideo(videoID: string, expectedRevision: number): VideoDetail | null {
    const video = this.videos.get(videoID);
    return video && !video.deletedAt && video.contentRevision === expectedRevision ? video : null;
  }
}

function bump(video: VideoDetail, now: Date): void {
  video.contentRevision += 1;
  video.updatedAt = now;
}

function compareVideos(left: VideoDetail, right: VideoDetail): number {
  return right.updatedAt.getTime() - left.updatedAt.getTime() || left.videoID.localeCompare(right.videoID);
}

function videoRecord(video: VideoDetail): VideoRecord {
  const { transcript: _transcript, chapters: _chapters, ...record } = structuredClone(video);
  return record;
}

function searchResult(
  video: VideoDetail,
  startMs: number,
  matchType: VideoSearchResult["matchType"],
  excerpt: string
): VideoSearchResult {
  return {
    videoID: video.videoID,
    title: video.title,
    startMs,
    matchType,
    excerpt,
    deepLink: `/#/videos/${video.videoID}?t=${startMs / 1_000}`
  };
}
