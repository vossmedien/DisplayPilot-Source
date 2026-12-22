import type pg from "pg";
import type { HubConfig } from "../config.js";
import type { LocalMediaStorage } from "../storage.js";
import { DpvideoInspector } from "./dpvideo.js";
import { HubMaintenanceService } from "./maintenance.js";
import { MediaService } from "./media.js";
import { MediaMutationLock } from "./media-mutation-lock.js";
import { PairingService } from "./pairing.js";
import { PostgresHubFeatureStore } from "./postgres-store.js";
import { ShareService, VideoService } from "./videos.js";
import { TusUploadService } from "./uploads.js";
import { PasswordVerificationGate } from "../passwords.js";

export interface HubFeatureServices {
  pairing: PairingService;
  uploads: TusUploadService;
  videos: VideoService;
  shares: ShareService;
  media: MediaService;
  passwordVerifications: PasswordVerificationGate;
  maintenance?: HubMaintenanceService;
}

export function createHubFeatureServices(
  config: HubConfig,
  pool: pg.Pool,
  mediaStorage: LocalMediaStorage
): HubFeatureServices {
  const store = new PostgresHubFeatureStore(pool);
  const pairing = new PairingService(store, config.pairingTTLSeconds);
  const mediaMutationLock = new MediaMutationLock();
  const passwordVerifications = new PasswordVerificationGate();
  const inspector = new DpvideoInspector({
    maximumEntries: config.maximumDpvideoEntries,
    maximumEntryBytes: config.maximumDpvideoEntryBytes,
    maximumUncompressedBytes: config.maximumDpvideoUncompressedBytes,
    maximumCompressionRatio: config.maximumDpvideoCompressionRatio,
    maximumMetadataBytes: config.maximumDpvideoMetadataBytes,
    maximumImageBytes: config.maximumDpvideoImageBytes,
    maximumImagePixels: config.maximumDpvideoImagePixels,
    maximumImageDimension: config.maximumDpvideoImageDimension,
    maximumCaptionTracks: config.maximumDpvideoCaptionTracks,
    maximumTranscriptSegments: config.maximumTranscriptSegments,
    maximumChapterMarkers: config.maximumChapterMarkers
  });
  const uploads = new TusUploadService(store, mediaStorage, inspector, {
    maximumUploadBytes: config.maximumUploadBytes,
    maximumChunkBytes: config.maximumUploadChunkBytes,
    uploadTTLSeconds: config.uploadTTLSeconds,
    minimumMediaFreeBytes: config.minimumMediaFreeBytes,
    maximumActiveSessions: config.maximumActiveUploadSessions,
    maximumActiveSessionsPerOwner: config.maximumActiveUploadSessionsPerOwner,
    maximumReservedBytes: config.maximumReservedUploadBytes,
    maximumReservedBytesPerOwner: config.maximumReservedUploadBytesPerOwner,
    maximumConcurrentAppends: config.maximumConcurrentUploadAppends,
    maximumConcurrentAppendsPerOwner: config.maximumConcurrentUploadAppendsPerOwner,
    maximumConcurrentValidations: config.maximumConcurrentUploadValidations
  }, mediaMutationLock);
  const videos = new VideoService(store, mediaStorage, config.trashRetentionDays, mediaMutationLock);
  return {
    pairing,
    uploads,
    videos,
    shares: new ShareService(store, passwordVerifications),
    media: new MediaService(store, mediaStorage),
    passwordVerifications,
    maintenance: new HubMaintenanceService(
      store,
      videos,
      uploads,
      mediaStorage,
      config.sweepIntervalSeconds * 1_000,
      config.orphanGraceSeconds * 1_000,
      mediaMutationLock
    )
  };
}

export type { HubFeatureStore } from "./types.js";
