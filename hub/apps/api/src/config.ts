import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
import { z } from "zod";

const booleanValue = z.enum(["true", "false"]).transform((value) => value === "true");
const positiveInteger = (fallback: number) => z.coerce.number().int().positive().max(Number.MAX_SAFE_INTEGER).default(fallback);
const schema = z.object({
  HUB_DEPLOYMENT_ENV: z.enum(["local", "test", "production"]).default("local"),
  HUB_DATABASE_URL: z.string().min(1),
  HUB_PUBLIC_ORIGIN: z.string().url(),
  HUB_COOKIE_SECURE: booleanValue.default(false),
  HUB_SESSION_TTL_SECONDS: positiveInteger(12 * 60 * 60),
  HUB_MEDIA_DIRECTORY: z.string().min(1),
  HUB_SETUP_TOKEN_FILE: z.string().min(1).optional(),
  HUB_MIN_MEDIA_FREE_BYTES: positiveInteger(1024 * 1024 * 1024),
  HUB_MIGRATIONS_DIRECTORY: z.string().min(1).optional(),
  HUB_PORT: positiveInteger(3000),
  HUB_TRUST_PROXY_HOPS: z.coerce.number().int().min(0).max(4).default(0),
  HUB_LOG_LEVEL: z.enum(["fatal", "error", "warn", "info", "debug", "trace", "silent"]).default("info"),
  HUB_REQUEST_TIMEOUT_MS: positiveInteger(15 * 60 * 1_000),
  HUB_PAIRING_TTL_SECONDS: positiveInteger(5 * 60),
  HUB_UPLOAD_TTL_SECONDS: positiveInteger(24 * 60 * 60),
  HUB_UPLOAD_MAX_BYTES: positiveInteger(20 * 1024 * 1024 * 1024),
  HUB_UPLOAD_MAX_CHUNK_BYTES: positiveInteger(64 * 1024 * 1024),
  HUB_UPLOAD_MAX_ACTIVE_SESSIONS: positiveInteger(64),
  HUB_UPLOAD_MAX_ACTIVE_SESSIONS_PER_OWNER: positiveInteger(4),
  HUB_UPLOAD_MAX_RESERVED_BYTES: positiveInteger(80 * 1024 * 1024 * 1024),
  HUB_UPLOAD_MAX_RESERVED_BYTES_PER_OWNER: positiveInteger(40 * 1024 * 1024 * 1024),
  HUB_UPLOAD_MAX_CONCURRENT_APPENDS: positiveInteger(16),
  HUB_UPLOAD_MAX_CONCURRENT_APPENDS_PER_OWNER: positiveInteger(2),
  HUB_UPLOAD_MAX_CONCURRENT_VALIDATIONS: positiveInteger(2),
  HUB_DPVIDEO_MAX_ENTRIES: positiveInteger(10_000),
  HUB_DPVIDEO_MAX_ENTRY_BYTES: positiveInteger(20 * 1024 * 1024 * 1024),
  HUB_DPVIDEO_MAX_UNPACKED_BYTES: positiveInteger(50 * 1024 * 1024 * 1024),
  HUB_DPVIDEO_MAX_COMPRESSION_RATIO: positiveInteger(200),
  HUB_DPVIDEO_MAX_METADATA_BYTES: positiveInteger(16 * 1024 * 1024),
  HUB_DPVIDEO_MAX_IMAGE_BYTES: positiveInteger(32 * 1024 * 1024),
  HUB_DPVIDEO_MAX_IMAGE_PIXELS: positiveInteger(40_000_000),
  HUB_DPVIDEO_MAX_IMAGE_DIMENSION: positiveInteger(16_384),
  HUB_DPVIDEO_MAX_CAPTION_TRACKS: positiveInteger(32),
  HUB_TRANSCRIPT_MAX_SEGMENTS: positiveInteger(50_000),
  HUB_CHAPTER_MAX_MARKERS: positiveInteger(2_000),
  HUB_TRASH_RETENTION_DAYS: positiveInteger(30),
  HUB_SWEEP_INTERVAL_SECONDS: positiveInteger(6 * 60 * 60),
  HUB_ORPHAN_GRACE_SECONDS: positiveInteger(24 * 60 * 60)
});

export interface HubConfig {
  deploymentEnvironment: "local" | "test" | "production";
  databaseURL: string;
  publicOrigin: string;
  cookieSecure: boolean;
  sessionTTLSeconds: number;
  mediaDirectory: string;
  setupTokenFile: string;
  minimumMediaFreeBytes: number;
  migrationsDirectory: string;
  port: number;
  trustProxyHops: number;
  logLevel: "fatal" | "error" | "warn" | "info" | "debug" | "trace" | "silent";
  requestTimeoutMilliseconds: number;
  pairingTTLSeconds: number;
  uploadTTLSeconds: number;
  maximumUploadBytes: number;
  maximumUploadChunkBytes: number;
  maximumActiveUploadSessions: number;
  maximumActiveUploadSessionsPerOwner: number;
  maximumReservedUploadBytes: number;
  maximumReservedUploadBytesPerOwner: number;
  maximumConcurrentUploadAppends: number;
  maximumConcurrentUploadAppendsPerOwner: number;
  maximumConcurrentUploadValidations: number;
  maximumDpvideoEntries: number;
  maximumDpvideoEntryBytes: number;
  maximumDpvideoUncompressedBytes: number;
  maximumDpvideoCompressionRatio: number;
  maximumDpvideoMetadataBytes: number;
  maximumDpvideoImageBytes: number;
  maximumDpvideoImagePixels: number;
  maximumDpvideoImageDimension: number;
  maximumDpvideoCaptionTracks: number;
  maximumTranscriptSegments: number;
  maximumChapterMarkers: number;
  trashRetentionDays: number;
  sweepIntervalSeconds: number;
  orphanGraceSeconds: number;
}

export function readConfig(values: Record<string, string | undefined> = process.env): HubConfig {
  const parsed = schema.parse(values);
  const origin = new URL(parsed.HUB_PUBLIC_ORIGIN);
  if (origin.username || origin.password || origin.search || origin.hash || origin.pathname !== "/") {
    throw new Error("HUB_PUBLIC_ORIGIN must be a canonical origin without credentials, path, query, or fragment");
  }
  if (parsed.HUB_DEPLOYMENT_ENV === "production") {
    if (origin.protocol !== "https:") throw new Error("Production HUB_PUBLIC_ORIGIN must use HTTPS");
    if (!parsed.HUB_COOKIE_SECURE) throw new Error("Production cookies must be Secure");
  } else if (origin.protocol !== "http:" && origin.protocol !== "https:") {
    throw new Error("HUB_PUBLIC_ORIGIN must use HTTP or HTTPS");
  }
  if (parsed.HUB_SESSION_TTL_SECONDS > 7 * 24 * 60 * 60) {
    throw new Error("Admin session TTL must not exceed seven days");
  }
  if (parsed.HUB_PAIRING_TTL_SECONDS > 15 * 60) throw new Error("Pairing code TTL must not exceed 15 minutes");
  if (parsed.HUB_UPLOAD_TTL_SECONDS > 7 * 24 * 60 * 60) throw new Error("Upload TTL must not exceed seven days");
  if (parsed.HUB_UPLOAD_MAX_CHUNK_BYTES > parsed.HUB_UPLOAD_MAX_BYTES) {
    throw new Error("Upload chunk limit must not exceed upload limit");
  }
  if (parsed.HUB_REQUEST_TIMEOUT_MS > 60 * 60 * 1_000) {
    throw new Error("Request timeout must not exceed one hour");
  }
  if (parsed.HUB_UPLOAD_MAX_ACTIVE_SESSIONS_PER_OWNER > parsed.HUB_UPLOAD_MAX_ACTIVE_SESSIONS) {
    throw new Error("Per-owner upload session limit must not exceed global limit");
  }
  if (parsed.HUB_UPLOAD_MAX_RESERVED_BYTES < parsed.HUB_UPLOAD_MAX_BYTES ||
      parsed.HUB_UPLOAD_MAX_RESERVED_BYTES_PER_OWNER < parsed.HUB_UPLOAD_MAX_BYTES ||
      parsed.HUB_UPLOAD_MAX_RESERVED_BYTES_PER_OWNER > parsed.HUB_UPLOAD_MAX_RESERVED_BYTES) {
    throw new Error("Upload reservation limits must admit one maximum upload and fit within the global limit");
  }
  if (parsed.HUB_UPLOAD_MAX_CONCURRENT_APPENDS_PER_OWNER > parsed.HUB_UPLOAD_MAX_CONCURRENT_APPENDS) {
    throw new Error("Per-owner concurrent append limit must not exceed global limit");
  }
  if (parsed.HUB_DPVIDEO_MAX_ENTRY_BYTES > parsed.HUB_DPVIDEO_MAX_UNPACKED_BYTES) {
    throw new Error("dpvideo entry limit must not exceed total uncompressed limit");
  }
  if (parsed.HUB_DPVIDEO_MAX_IMAGE_BYTES > parsed.HUB_DPVIDEO_MAX_ENTRY_BYTES) {
    throw new Error("dpvideo image limit must not exceed entry limit");
  }
  if (parsed.HUB_DPVIDEO_MAX_CAPTION_TRACKS > 128) throw new Error("dpvideo caption track limit must not exceed 128");
  if (parsed.HUB_TRANSCRIPT_MAX_SEGMENTS > 200_000) throw new Error("Transcript segment limit must not exceed 200000");
  if (parsed.HUB_CHAPTER_MAX_MARKERS > 10_000) throw new Error("Chapter marker limit must not exceed 10000");
  if (parsed.HUB_TRASH_RETENTION_DAYS > 90) throw new Error("Trash retention must not exceed 90 days");
  if (parsed.HUB_SWEEP_INTERVAL_SECONDS > 24 * 60 * 60) throw new Error("Sweep interval must not exceed one day");
  if (parsed.HUB_ORPHAN_GRACE_SECONDS > 30 * 24 * 60 * 60) throw new Error("Orphan grace must not exceed 30 days");

  const mediaDirectory = resolve(parsed.HUB_MEDIA_DIRECTORY);
  return {
    deploymentEnvironment: parsed.HUB_DEPLOYMENT_ENV,
    databaseURL: parsed.HUB_DATABASE_URL,
    publicOrigin: origin.origin,
    cookieSecure: parsed.HUB_COOKIE_SECURE,
    sessionTTLSeconds: parsed.HUB_SESSION_TTL_SECONDS,
    mediaDirectory,
    setupTokenFile: parsed.HUB_SETUP_TOKEN_FILE
      ? resolve(parsed.HUB_SETUP_TOKEN_FILE)
      : resolve(mediaDirectory, ".bootstrap/setup-token"),
    minimumMediaFreeBytes: parsed.HUB_MIN_MEDIA_FREE_BYTES,
    migrationsDirectory: parsed.HUB_MIGRATIONS_DIRECTORY
      ? resolve(parsed.HUB_MIGRATIONS_DIRECTORY)
      : fileURLToPath(new URL("../migrations/", import.meta.url)),
    port: parsed.HUB_PORT,
    trustProxyHops: parsed.HUB_TRUST_PROXY_HOPS,
    logLevel: parsed.HUB_LOG_LEVEL,
    requestTimeoutMilliseconds: parsed.HUB_REQUEST_TIMEOUT_MS,
    pairingTTLSeconds: parsed.HUB_PAIRING_TTL_SECONDS,
    uploadTTLSeconds: parsed.HUB_UPLOAD_TTL_SECONDS,
    maximumUploadBytes: parsed.HUB_UPLOAD_MAX_BYTES,
    maximumUploadChunkBytes: parsed.HUB_UPLOAD_MAX_CHUNK_BYTES,
    maximumActiveUploadSessions: parsed.HUB_UPLOAD_MAX_ACTIVE_SESSIONS,
    maximumActiveUploadSessionsPerOwner: parsed.HUB_UPLOAD_MAX_ACTIVE_SESSIONS_PER_OWNER,
    maximumReservedUploadBytes: parsed.HUB_UPLOAD_MAX_RESERVED_BYTES,
    maximumReservedUploadBytesPerOwner: parsed.HUB_UPLOAD_MAX_RESERVED_BYTES_PER_OWNER,
    maximumConcurrentUploadAppends: parsed.HUB_UPLOAD_MAX_CONCURRENT_APPENDS,
    maximumConcurrentUploadAppendsPerOwner: parsed.HUB_UPLOAD_MAX_CONCURRENT_APPENDS_PER_OWNER,
    maximumConcurrentUploadValidations: parsed.HUB_UPLOAD_MAX_CONCURRENT_VALIDATIONS,
    maximumDpvideoEntries: parsed.HUB_DPVIDEO_MAX_ENTRIES,
    maximumDpvideoEntryBytes: parsed.HUB_DPVIDEO_MAX_ENTRY_BYTES,
    maximumDpvideoUncompressedBytes: parsed.HUB_DPVIDEO_MAX_UNPACKED_BYTES,
    maximumDpvideoCompressionRatio: parsed.HUB_DPVIDEO_MAX_COMPRESSION_RATIO,
    maximumDpvideoMetadataBytes: parsed.HUB_DPVIDEO_MAX_METADATA_BYTES,
    maximumDpvideoImageBytes: parsed.HUB_DPVIDEO_MAX_IMAGE_BYTES,
    maximumDpvideoImagePixels: parsed.HUB_DPVIDEO_MAX_IMAGE_PIXELS,
    maximumDpvideoImageDimension: parsed.HUB_DPVIDEO_MAX_IMAGE_DIMENSION,
    maximumDpvideoCaptionTracks: parsed.HUB_DPVIDEO_MAX_CAPTION_TRACKS,
    maximumTranscriptSegments: parsed.HUB_TRANSCRIPT_MAX_SEGMENTS,
    maximumChapterMarkers: parsed.HUB_CHAPTER_MAX_MARKERS,
    trashRetentionDays: parsed.HUB_TRASH_RETENTION_DAYS,
    sweepIntervalSeconds: parsed.HUB_SWEEP_INTERVAL_SECONDS,
    orphanGraceSeconds: parsed.HUB_ORPHAN_GRACE_SECONDS
  };
}

export function sessionCookieName(config: Pick<HubConfig, "cookieSecure">): string {
  return config.cookieSecure ? "__Host-displaypilot_hub_session" : "displaypilot_hub_session";
}

export function csrfCookieName(config: Pick<HubConfig, "cookieSecure">): string {
  return config.cookieSecure ? "__Host-displaypilot_hub_csrf" : "displaypilot_hub_csrf";
}
