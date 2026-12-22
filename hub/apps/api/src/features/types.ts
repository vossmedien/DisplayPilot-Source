export interface PairingCodeRecord {
  id: string;
  codeHash: string;
  createdAt: Date;
  expiresAt: Date;
}

export interface HubDevice {
  id: string;
  deviceIdentifier: string;
  displayName: string;
  appBuild: string;
  pairedAt: Date;
  lastSeenAt: Date;
  revokedAt: Date | null;
}

export interface DeviceAuthentication {
  device: HubDevice;
  tokenID: string;
}

export interface PairingExchangeInput {
  codeHash: string;
  consumedAt: Date;
  device: HubDevice;
  continuityTokenHash: string | null;
  tokenID: string;
  tokenHash: string;
}

export type PairingExchangeResult =
  | { kind: "paired"; device: HubDevice }
  | { kind: "invalid" };

export type UploadState = "uploading" | "validating" | "completed" | "failed" | "terminated";

export interface UploadOwner {
  kind: "device" | "admin";
  id: string;
}

export interface TusUpload {
  id: string;
  owner: UploadOwner;
  deviceID: string | null;
  idempotencyKey: string;
  uploadLength: number;
  uploadOffset: number;
  fileName: string;
  mediaType: string;
  uploadMetadata: string;
  partKey: string;
  state: UploadState;
  errorCode: string | null;
  videoID: string | null;
  revisionID: string | null;
  createdAt: Date;
  updatedAt: Date;
  expiresAt: Date;
}

export interface UploadReservationLimits {
  maximumActiveSessions: number;
  maximumActiveSessionsPerOwner: number;
  maximumReservedBytes: number;
  maximumReservedBytesPerOwner: number;
}

export interface UploadCapacitySnapshot {
  freeBytes: number;
  minimumFreeBytes: number;
}

export interface TranscriptSegment {
  id: string;
  startMs: number;
  endMs: number;
  text: string;
  speaker?: string | undefined;
  confidence?: number | undefined;
}

export interface ChapterMarker {
  id: string;
  startMs: number;
  endMs: number;
  title: string;
  summary: string;
  keywords?: string[] | undefined;
}

export interface DpvideoManifest {
  schemaVersion: 1;
  videoID: string;
  revision: number;
  title: string;
  description: string;
  language: string;
  durationMs: number;
  exportedAt: string;
  appVersion: string;
  appBuild: string;
  sourceCommit: string;
  files: {
    video: string;
    transcript: string;
    chapters: string;
    captions: Record<string, string>;
    chaptersVTT?: string;
    poster?: string;
    thumbnails: string[];
  };
}

export interface ValidatedDpvideoPackage {
  manifest: DpvideoManifest;
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
  packageChecksum: string;
  stagedDirectory: string;
}

export interface VideoRecord {
  videoID: string;
  title: string;
  description: string;
  language: string;
  durationMs: number;
  contentRevision: number;
  currentRevisionID: string;
  currentMediaRevision: number;
  storageKey: string;
  createdAt: Date;
  updatedAt: Date;
  deletedAt: Date | null;
  purgeAfter: Date | null;
}

export interface VideoDetail extends VideoRecord {
  transcript: TranscriptSegment[];
  chapters: ChapterMarker[];
}

export interface VideoRevisionRecord {
  id: string;
  videoID: string;
  revisionNumber: number;
  sourceRevision: number;
  packageChecksum: string;
  storageKey: string;
  createdAt: Date;
}

export interface PromoteVideoInput {
  uploadID: string;
  owner: UploadOwner;
  revisionID: string;
  storageKey: string;
  validated: ValidatedDpvideoPackage;
  now: Date;
}

export type PromoteVideoResult =
  | { kind: "created"; video: VideoRecord }
  | { kind: "duplicate"; video: VideoRecord };

export interface VideoMetadataPatch {
  title?: string | undefined;
  description?: string | undefined;
  language?: string | undefined;
}

export interface VideoSearchResult {
  videoID: string;
  title: string;
  startMs: number;
  matchType: "metadata" | "transcript" | "chapter";
  excerpt: string;
  deepLink: string;
}

export interface VideoShare {
  id: string;
  videoID: string;
  tokenHash: string;
  passwordHash: string | null;
  createdAt: Date;
  expiresAt: Date | null;
  revokedAt: Date | null;
}

export interface SharePlaybackGrant {
  tokenHash: string;
  shareID: string;
  createdAt: Date;
  expiresAt: Date;
}

export interface PublicShareRecord {
  share: VideoShare;
  video: VideoRecord;
}

export interface HubFeatureStore {
  insertPairingCode(record: PairingCodeRecord): Promise<boolean>;
  exchangePairingCode(input: PairingExchangeInput): Promise<PairingExchangeResult>;
  authenticateDeviceToken(tokenHash: string, seenAt: Date): Promise<DeviceAuthentication | null>;
  listDevices(): Promise<HubDevice[]>;
  revokeDevice(deviceID: string, revokedAt: Date): Promise<boolean>;

  createUpload(
    upload: TusUpload,
    limits: UploadReservationLimits,
    capacity: UploadCapacitySnapshot
  ): Promise<{ created: boolean; upload: TusUpload }>;
  activeUploadRemainingBytes(now: Date): Promise<number>;
  findUpload(uploadID: string): Promise<TusUpload | null>;
  compareAndSetUploadOffset(uploadID: string, expectedOffset: number, newOffset: number, updatedAt: Date): Promise<boolean>;
  recoverInterruptedUploadValidations(updatedAt: Date): Promise<number>;
  claimExpiredUploads(expiredAt: Date, limit: number): Promise<TusUpload[]>;
  deleteExpiredUpload(uploadID: string): Promise<boolean>;
  setUploadState(
    uploadID: string,
    state: UploadState,
    updatedAt: Date,
    result?: { errorCode?: string; videoID?: string; revisionID?: string }
  ): Promise<void>;

  promoteVideoRevision(input: PromoteVideoInput): Promise<PromoteVideoResult>;
  listVideoRevisions(
    videoID: string,
    offset: number,
    limit: number
  ): Promise<{ revisions: VideoRevisionRecord[]; total: number }>;
  isStorageKeyReferenced(storageKey: string): Promise<boolean>;
  listVideos(includeDeleted: boolean): Promise<VideoRecord[]>;
  listVideoPage(trashOnly: boolean, offset: number, limit: number): Promise<{ videos: VideoRecord[]; total: number }>;
  listExpiredTrashVideoIDs(now: Date, limit: number): Promise<string[]>;
  getVideoRecord(videoID: string, includeDeleted: boolean): Promise<VideoRecord | null>;
  getVideo(videoID: string, includeDeleted: boolean): Promise<VideoDetail | null>;
  updateVideoMetadata(videoID: string, expectedRevision: number, patch: VideoMetadataPatch, now: Date): Promise<VideoDetail | null>;
  replaceTranscript(videoID: string, expectedRevision: number, segments: TranscriptSegment[], now: Date): Promise<VideoDetail | null>;
  replaceChapters(videoID: string, expectedRevision: number, chapters: ChapterMarker[], now: Date): Promise<VideoDetail | null>;
  searchVideos(query: string, limit: number): Promise<VideoSearchResult[]>;
  trashVideo(videoID: string, expectedRevision: number, deletedAt: Date, purgeAfter: Date): Promise<VideoDetail | null>;
  restoreVideo(videoID: string, expectedRevision: number, restoredAt: Date): Promise<VideoDetail | null>;
  permanentlyDeleteVideo(videoID: string, expectedRevision: number): Promise<string[] | null>;

  insertShare(share: VideoShare): Promise<void>;
  listShares(videoID: string): Promise<VideoShare[]>;
  findShareByTokenHash(tokenHash: string): Promise<PublicShareRecord | null>;
  insertSharePlaybackGrant(grant: SharePlaybackGrant): Promise<void>;
  findShareByPlaybackGrantHash(tokenHash: string, shareID: string, now: Date): Promise<PublicShareRecord | null>;
  revokeShare(shareID: string, revokedAt: Date): Promise<boolean>;
}
