import { createHash, randomUUID } from "node:crypto";
import { createReadStream, createWriteStream } from "node:fs";
import { mkdir, open, rename, rm, stat, truncate } from "node:fs/promises";
import { dirname } from "node:path";
import { pipeline } from "node:stream/promises";
import type { LocalMediaStorage } from "../storage.js";
import { HubFeatureError, conflict, notFound } from "./errors.js";
import type { DpvideoInspector } from "./dpvideo.js";
import { MediaMutationLock } from "./media-mutation-lock.js";
import type {
  HubFeatureStore,
  TusUpload,
  UploadOwner,
  UploadReservationLimits,
  VideoRecord
} from "./types.js";

const acceptedPackageMediaTypes = new Set([
  "application/vnd.displaypilot.dpvideo+zip",
  "application/zip"
]);

export interface TusUploadLimits extends UploadReservationLimits {
  maximumUploadBytes: number;
  maximumChunkBytes: number;
  uploadTTLSeconds: number;
  minimumMediaFreeBytes: number;
  maximumConcurrentAppends: number;
  maximumConcurrentAppendsPerOwner: number;
  maximumConcurrentValidations: number;
}

export interface TusAppendResult {
  upload: TusUpload;
  video: VideoRecord | null;
}

export interface ExpiredUploadSweepResult {
  removed: number;
  failures: number;
}

export class TusUploadService {
  private readonly locks = new Map<string, Promise<void>>();
  private capacityTail: Promise<void> = Promise.resolve();
  private transientCapacityBytes = 0;
  private readonly appendGate: OwnerConcurrencyGate;
  private readonly validationGate: ConcurrencyGate;

  constructor(
    private readonly store: Pick<HubFeatureStore,
      "createUpload" | "findUpload" | "compareAndSetUploadOffset" | "recoverInterruptedUploadValidations" |
      "claimExpiredUploads" | "deleteExpiredUpload" | "setUploadState" | "promoteVideoRevision" |
      "activeUploadRemainingBytes">,
    private readonly mediaStorage: LocalMediaStorage,
    private readonly inspector: DpvideoInspector,
    private readonly limits: TusUploadLimits,
    private readonly mediaMutationLock = new MediaMutationLock()
  ) {
    this.appendGate = new OwnerConcurrencyGate(
      limits.maximumConcurrentAppends,
      limits.maximumConcurrentAppendsPerOwner
    );
    this.validationGate = new ConcurrencyGate(limits.maximumConcurrentValidations);
  }

  /**
   * A process can stop after the durable offset reaches Upload-Length but before
   * package promotion commits. Run this once before accepting requests so the
   * owning client can trigger validation again with a zero-byte final PATCH.
   */
  async recoverInterrupted(now = new Date()): Promise<number> {
    return this.store.recoverInterruptedUploadValidations(now);
  }

  async create(input: {
    owner?: UploadOwner;
    deviceID?: string;
    idempotencyKey: string;
    uploadLength: number;
    uploadMetadata: string;
  }, now = new Date()): Promise<{ created: boolean; upload: TusUpload }> {
    if (!Number.isSafeInteger(input.uploadLength) || input.uploadLength <= 0) {
      throw new HubFeatureError(400, "tus_upload_length_invalid");
    }
    if (input.uploadLength > this.limits.maximumUploadBytes) {
      throw new HubFeatureError(413, "tus_upload_too_large");
    }
    if (!/^[A-Za-z0-9._:-]{16,128}$/.test(input.idempotencyKey)) {
      throw new HubFeatureError(400, "idempotency_key_invalid");
    }
    const metadata = parseTusMetadata(input.uploadMetadata);
    const fileName = metadata.filename;
    const mediaType = metadata.filetype;
    if (
      !fileName ||
      fileName.length > 255 ||
      !fileName.toLowerCase().endsWith(".dpvideo") ||
      /[\\/\0\r\n]/.test(fileName)
    ) {
      throw new HubFeatureError(415, "dpvideo_filename_invalid");
    }
    if (!mediaType || !acceptedPackageMediaTypes.has(mediaType.toLowerCase())) {
      throw new HubFeatureError(415, "dpvideo_media_type_invalid");
    }

    const owner = normalizeOwner(input.owner, input.deviceID);
    const uploadID = randomUUID();
    const upload: TusUpload = {
      id: uploadID,
      owner,
      deviceID: owner.kind === "device" ? owner.id : null,
      idempotencyKey: input.idempotencyKey,
      uploadLength: input.uploadLength,
      uploadOffset: 0,
      fileName,
      mediaType: mediaType.toLowerCase(),
      uploadMetadata: input.uploadMetadata,
      partKey: `uploads/${uploadID}.part`,
      state: "uploading",
      errorCode: null,
      videoID: null,
      revisionID: null,
      createdAt: now,
      updatedAt: now,
      expiresAt: new Date(now.getTime() + this.limits.uploadTTLSeconds * 1_000)
    };
    return this.withCapacityLock(async () => {
      const storage = await this.mediaStorage.probe(this.limits.minimumMediaFreeBytes).catch(() => null);
      if (!storage?.writable) throw new HubFeatureError(507, "upload_storage_capacity_exceeded");
      const result = await this.store.createUpload(upload, this.limits, {
        // Temporary request chunks may not yet be reflected in statfs. Keep
        // their bounded reservations visible to the transactional DB check.
        freeBytes: storage.freeBytes - this.transientCapacityBytes,
        minimumFreeBytes: this.limits.minimumMediaFreeBytes
      });
      if (!result.created && (
        result.upload.uploadLength !== upload.uploadLength ||
        result.upload.fileName !== upload.fileName ||
        result.upload.mediaType !== upload.mediaType ||
        result.upload.uploadMetadata !== upload.uploadMetadata
      )) {
        throw conflict("idempotency_key_conflict");
      }
      if (result.created) {
        const partPath = this.mediaStorage.resolveObjectPath(result.upload.partKey);
        try {
          await mkdir(dirname(partPath), { recursive: true, mode: 0o750 });
          const handle = await open(partPath, "wx", 0o600);
          await handle.close();
        } catch {
          await this.store.setUploadState(result.upload.id, "failed", now, { errorCode: "upload_storage_unavailable" });
          throw new HubFeatureError(507, "upload_storage_unavailable");
        }
      }
      return result;
    });
  }

  async head(uploadID: string, ownerInput: string | UploadOwner, now = new Date()): Promise<TusUpload> {
    const upload = await this.requireOwnedUpload(uploadID, ownerInput);
    if (upload.errorCode === "tus_upload_expired" ||
        upload.expiresAt <= now && (upload.state === "uploading" || upload.state === "validating")) {
      throw new HubFeatureError(410, "tus_upload_expired");
    }
    return upload;
  }

  async append(input: {
    uploadID: string;
    owner?: UploadOwner;
    deviceID?: string;
    expectedOffset: number;
    body: AsyncIterable<Uint8Array>;
    checksumHeader?: string;
  }, now = new Date()): Promise<TusAppendResult> {
    const owner = normalizeOwner(input.owner, input.deviceID);
    const releaseAppend = this.appendGate.tryAcquire(ownerKey(owner));
    if (!releaseAppend) {
      throw new HubFeatureError(429, "tus_upload_busy", { "Retry-After": "2" });
    }
    try {
      return await this.withUploadLock(input.uploadID, async () => {
      const upload = await this.requireOwnedUpload(input.uploadID, owner);
      if (upload.expiresAt <= now) throw new HubFeatureError(410, "tus_upload_expired");
      if (upload.state === "completed") return { upload, video: null };
      if (upload.state !== "uploading") throw conflict("tus_upload_not_writable");
      if (input.expectedOffset !== upload.uploadOffset) {
        throw conflict("tus_offset_mismatch", { "Upload-Offset": String(upload.uploadOffset) });
      }

      const partPath = this.mediaStorage.resolveObjectPath(upload.partKey);
      await reconcilePartFile(partPath, upload.uploadOffset);
      const maximumChunkBytes = Math.min(
        this.limits.maximumChunkBytes,
        upload.uploadLength - upload.uploadOffset
      );
      // Reserve the largest possible temporary chunk under the short capacity
      // mutex, then consume the attacker-paced request body outside it.
      const releaseCapacity = await this.reserveAdditionalCapacity(maximumChunkBytes, now);
      const chunkKey = `upload-chunks/${upload.id}-${randomUUID()}.chunk`;
      const chunkPath = this.mediaStorage.resolveObjectPath(chunkKey);

      let chunk: { bytes: number; checksums: Readonly<Record<"sha1" | "sha256", Buffer>> };
      try {
        await mkdir(dirname(chunkPath), { recursive: true, mode: 0o750 });
        chunk = await writeChunk(input.body, chunkPath, maximumChunkBytes);
        validateChunkChecksum(input.checksumHeader, chunk.checksums);
        if (chunk.bytes === 0 && upload.uploadOffset < upload.uploadLength) {
          throw new HubFeatureError(400, "tus_empty_chunk");
        }

        await this.withCapacityLock(async () => {
          // The staged chunk is now reflected by statfs, so replace its
          // abstract reservation with a fresh reservation for the brief second
          // copy made while appending to the durable part file.
          releaseCapacity();
          await this.assertAdditionalCapacity(chunk.bytes, now);
          if (chunk.bytes > 0) {
            await pipeline(
              createReadStream(chunkPath),
              createWriteStream(partPath, { flags: "a", mode: 0o600 })
            );
            const handle = await open(partPath, "r");
            await handle.sync();
            await handle.close();
          }
          const newOffset = upload.uploadOffset + chunk.bytes;
          if (!await this.store.compareAndSetUploadOffset(upload.id, upload.uploadOffset, newOffset, now)) {
            await truncate(partPath, upload.uploadOffset).catch(() => undefined);
            const current = await this.store.findUpload(upload.id);
            if (!current || current.errorCode === "tus_upload_expired" || current.expiresAt <= now) {
              throw new HubFeatureError(410, "tus_upload_expired");
            }
            throw conflict("tus_offset_mismatch", {
              "Upload-Offset": String(current.uploadOffset)
            });
          }
          upload.uploadOffset = newOffset;
          upload.updatedAt = now;
        });
      } catch (error) {
        await truncate(partPath, upload.uploadOffset).catch(() => undefined);
        if (error instanceof HubFeatureError) throw error;
        throw new HubFeatureError(507, "upload_storage_write_failed");
      } finally {
        releaseCapacity();
        await rm(chunkPath, { force: true }).catch(() => undefined);
      }

      if (upload.uploadOffset !== upload.uploadLength) return { upload, video: null };
      return this.finalize(upload, now);
      });
    } finally {
      releaseAppend();
    }
  }

  async terminate(uploadID: string, ownerInput: string | UploadOwner, now = new Date()): Promise<void> {
    await this.withUploadLock(uploadID, async () => {
      const upload = await this.requireOwnedUpload(uploadID, ownerInput);
      if (upload.state === "completed") throw conflict("tus_upload_already_completed");
      await this.store.setUploadState(upload.id, "terminated", now);
      await rm(this.mediaStorage.resolveObjectPath(upload.partKey), { force: true });
    });
  }

  async sweepExpired(now = new Date(), limit = 100): Promise<ExpiredUploadSweepResult> {
    const result: ExpiredUploadSweepResult = { removed: 0, failures: 0 };
    const uploads = await this.store.claimExpiredUploads(now, limit);
    for (const upload of uploads) {
      try {
        await this.withUploadLock(upload.id, async () => {
          await rm(this.mediaStorage.resolveObjectPath(upload.partKey), { force: true });
          if (!await this.store.deleteExpiredUpload(upload.id)) {
            throw new Error("Expired upload claim changed");
          }
        });
        result.removed += 1;
      } catch {
        result.failures += 1;
      }
    }
    return result;
  }

  private async finalize(upload: TusUpload, now: Date): Promise<TusAppendResult> {
    const releaseValidation = this.validationGate.tryAcquire();
    if (!releaseValidation) {
      throw new HubFeatureError(503, "tus_validation_busy", { "Retry-After": "5" });
    }
    const stageKey = `staging/${upload.id}-${randomUUID()}`;
    const stagePath = this.mediaStorage.resolveObjectPath(stageKey);
    const partPath = this.mediaStorage.resolveObjectPath(upload.partKey);
    let promotedPath: string | null = null;
    try {
      await this.store.setUploadState(upload.id, "validating", now);
      upload.state = "validating";
      const validated = await this.inspector.inspect(partPath, stagePath, {
        reserve: (bytes) => this.reserveAdditionalCapacity(bytes, now)
      });
      const revisionID = randomUUID();
      const storageKey = `videos/${validated.manifest.videoID}/revisions/${revisionID}`;
      promotedPath = this.mediaStorage.resolveObjectPath(storageKey);
      await mkdir(dirname(promotedPath), { recursive: true, mode: 0o750 });
      const promotion = await this.mediaMutationLock.run(async () => {
        await rename(stagePath, promotedPath!);
        const result = await this.store.promoteVideoRevision({
          uploadID: upload.id,
          owner: upload.owner,
          revisionID,
          storageKey,
          validated,
          now
        });
        if (result.kind === "duplicate") {
          await rm(promotedPath!, { recursive: true, force: true });
        }
        return result;
      });
      // From this point the DB transaction owns either this directory or the
      // already-existing duplicate revision. Never roll committed media back.
      promotedPath = null;
      const video = promotion.video;
      await rm(partPath, { force: true }).catch(() => undefined);
      return {
        upload: {
          ...upload,
          state: "completed",
          videoID: video.videoID,
          revisionID: video.currentRevisionID,
          updatedAt: now
        },
        video
      };
    } catch (error) {
      if (promotedPath) await rm(promotedPath, { recursive: true, force: true }).catch(() => undefined);
      await rm(stagePath, { recursive: true, force: true }).catch(() => undefined);
      await rm(partPath, { force: true }).catch(() => undefined);
      const errorCode = error instanceof HubFeatureError ? error.code : "dpvideo_promotion_failed";
      await this.store.setUploadState(upload.id, "failed", now, { errorCode });
      if (error instanceof HubFeatureError) throw error;
      throw new HubFeatureError(500, "dpvideo_promotion_failed");
    } finally {
      releaseValidation();
    }
  }

  private async requireOwnedUpload(uploadID: string, ownerInput: string | UploadOwner): Promise<TusUpload> {
    const owner = typeof ownerInput === "string" ? { kind: "device" as const, id: ownerInput } : ownerInput;
    const upload = await this.store.findUpload(uploadID);
    if (!upload || upload.owner.kind !== owner.kind || upload.owner.id !== owner.id) {
      throw notFound("tus_upload_not_found");
    }
    return upload;
  }

  private async withUploadLock<T>(uploadID: string, operation: () => Promise<T>): Promise<T> {
    const previous = this.locks.get(uploadID) ?? Promise.resolve();
    let release: () => void = () => {};
    const current = new Promise<void>((resolve) => { release = resolve; });
    const queued = previous.then(() => current);
    this.locks.set(uploadID, queued);
    await previous;
    try {
      return await operation();
    } finally {
      release();
      if (this.locks.get(uploadID) === queued) this.locks.delete(uploadID);
    }
  }

  private async withCapacityLock<T>(operation: () => Promise<T>): Promise<T> {
    const previous = this.capacityTail;
    let release: () => void = () => {};
    const current = new Promise<void>((resolve) => { release = resolve; });
    const queued = previous.then(() => current);
    this.capacityTail = queued;
    await previous;
    try {
      return await operation();
    } finally {
      release();
      if (this.capacityTail === queued) this.capacityTail = Promise.resolve();
    }
  }

  private async reserveAdditionalCapacity(requiredBytes: number, now: Date): Promise<() => void> {
    if (!Number.isSafeInteger(requiredBytes) || requiredBytes < 0) {
      throw new HubFeatureError(500, "upload_capacity_invalid");
    }
    return this.withCapacityLock(async () => {
      await this.assertAdditionalCapacity(requiredBytes, now);
      this.transientCapacityBytes += requiredBytes;
      let released = false;
      return () => {
        if (released) return;
        released = true;
        this.transientCapacityBytes -= requiredBytes;
      };
    });
  }

  private async assertAdditionalCapacity(requiredBytes: number, now: Date): Promise<void> {
    const storage = await this.mediaStorage.probe(this.limits.minimumMediaFreeBytes).catch(() => null);
    if (!storage?.writable) throw new HubFeatureError(507, "upload_storage_capacity_exceeded");
    const remainingBytes = await this.store.activeUploadRemainingBytes(now);
    if (
      storage.freeBytes - remainingBytes - this.transientCapacityBytes - requiredBytes <
      this.limits.minimumMediaFreeBytes
    ) {
      throw new HubFeatureError(507, "upload_storage_capacity_exceeded");
    }
  }
}

function ownerKey(owner: UploadOwner): string {
  return `${owner.kind}:${owner.id}`;
}

class ConcurrencyGate {
  private active = 0;

  constructor(private readonly maximum: number) {}

  tryAcquire(): (() => void) | null {
    if (this.active >= this.maximum) return null;
    this.active += 1;
    let released = false;
    return () => {
      if (released) return;
      released = true;
      this.active -= 1;
    };
  }
}

class OwnerConcurrencyGate {
  private active = 0;
  private readonly byOwner = new Map<string, number>();

  constructor(
    private readonly maximum: number,
    private readonly maximumPerOwner: number
  ) {}

  tryAcquire(owner: string): (() => void) | null {
    const ownerActive = this.byOwner.get(owner) ?? 0;
    if (this.active >= this.maximum || ownerActive >= this.maximumPerOwner) return null;
    this.active += 1;
    this.byOwner.set(owner, ownerActive + 1);
    let released = false;
    return () => {
      if (released) return;
      released = true;
      this.active -= 1;
      const remaining = (this.byOwner.get(owner) ?? 1) - 1;
      if (remaining === 0) this.byOwner.delete(owner);
      else this.byOwner.set(owner, remaining);
    };
  }
}

function normalizeOwner(owner: UploadOwner | undefined, deviceID: string | undefined): UploadOwner {
  if (owner) return owner;
  if (deviceID) return { kind: "device", id: deviceID };
  throw new HubFeatureError(500, "upload_owner_missing");
}

export function parseTusMetadata(raw: string): Record<string, string> {
  if (raw.length > 4096) throw new HubFeatureError(400, "tus_metadata_too_large");
  const values: Record<string, string> = {};
  for (const item of raw.split(",")) {
    const trimmed = item.trim();
    if (!trimmed) continue;
    const separator = trimmed.indexOf(" ");
    const key = separator === -1 ? trimmed : trimmed.slice(0, separator);
    const encoded = separator === -1 ? "" : trimmed.slice(separator + 1);
    if (!/^[A-Za-z0-9._-]{1,64}$/.test(key) || key in values) {
      throw new HubFeatureError(400, "tus_metadata_invalid");
    }
    let decoded: Buffer;
    try {
      decoded = Buffer.from(encoded, "base64");
    } catch {
      throw new HubFeatureError(400, "tus_metadata_invalid");
    }
    if (decoded.toString("base64").replace(/=+$/, "") !== encoded.replace(/=+$/, "")) {
      throw new HubFeatureError(400, "tus_metadata_invalid");
    }
    const value = decoded.toString("utf8");
    if (Buffer.from(value, "utf8").compare(decoded) !== 0 || /[\0\r\n]/.test(value)) {
      throw new HubFeatureError(400, "tus_metadata_invalid");
    }
    values[key] = value;
  }
  return values;
}

async function reconcilePartFile(path: string, databaseOffset: number): Promise<void> {
  const file = await stat(path).catch(() => null);
  if (!file) throw new HubFeatureError(507, "upload_part_missing");
  if (file.size < databaseOffset) throw new HubFeatureError(507, "upload_part_truncated");
  if (file.size > databaseOffset) await truncate(path, databaseOffset);
}

async function writeChunk(
  body: AsyncIterable<Uint8Array>,
  path: string,
  maximumBytes: number
): Promise<{ bytes: number; checksums: Readonly<Record<"sha1" | "sha256", Buffer>> }> {
  const sha1 = createHash("sha1");
  const sha256 = createHash("sha256");
  const handle = await open(path, "wx", 0o600);
  let bytes = 0;
  try {
    for await (const value of body) {
      const chunk = Buffer.from(value);
      bytes += chunk.length;
      if (bytes > maximumBytes) throw new HubFeatureError(413, "tus_chunk_too_large");
      sha1.update(chunk);
      sha256.update(chunk);
      let written = 0;
      while (written < chunk.length) {
        const result = await handle.write(chunk, written, chunk.length - written);
        written += result.bytesWritten;
      }
    }
    await handle.sync();
    return { bytes, checksums: { sha1: sha1.digest(), sha256: sha256.digest() } };
  } finally {
    await handle.close();
  }
}

function validateChunkChecksum(
  header: string | undefined,
  actual: Readonly<Record<"sha1" | "sha256", Buffer>>
): void {
  if (!header) return;
  const [algorithm, encoded, extra] = header.split(" ");
  if (extra || algorithm !== "sha1" && algorithm !== "sha256" || !encoded) {
    throw new HubFeatureError(400, "tus_checksum_invalid");
  }
  const expected = Buffer.from(encoded, "base64");
  if (expected.length !== actual[algorithm].length || !expected.equals(actual[algorithm])) {
    throw new HubFeatureError(460, "tus_checksum_mismatch");
  }
}
