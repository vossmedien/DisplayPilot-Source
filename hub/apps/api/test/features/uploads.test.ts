import { createHash, randomUUID } from "node:crypto";
import { Readable } from "node:stream";
import { access, mkdtemp, readdir, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { DpvideoInspector } from "../../src/features/dpvideo.js";
import { HubMaintenanceService } from "../../src/features/maintenance.js";
import { MediaMutationLock } from "../../src/features/media-mutation-lock.js";
import { TusUploadService } from "../../src/features/uploads.js";
import type { TusUploadLimits } from "../../src/features/uploads.js";
import { VideoService } from "../../src/features/videos.js";
import { LocalMediaStorage } from "../../src/storage.js";
import { createDpvideoFixture } from "./dpvideo-fixture.js";
import { MemoryHubFeatureStore } from "./memory-store.js";

const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("TUS upload persistence and atomic promotion", () => {
  it("resumes from the persisted offset after an API service restart and promotes one revision", async () => {
    const fixture = await createDpvideoFixture();
    const { store, storage, service } = await harness(fixture.buffer.length);
    const deviceID = randomUUID();
    const metadata = uploadMetadata("training.dpvideo");
    const created = await service.create({
      deviceID,
      idempotencyKey: "restart-resume-key-0001",
      uploadLength: fixture.buffer.length,
      uploadMetadata: metadata
    });
    const split = Math.floor(fixture.buffer.length / 3);

    const partial = await service.append({
      uploadID: created.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([fixture.buffer.subarray(0, split)])
    });
    expect(partial.upload.uploadOffset).toBe(split);

    const restartedService = uploadService(store, storage, fixture.buffer.length);
    expect((await restartedService.head(created.upload.id, deviceID)).uploadOffset).toBe(split);
    const completed = await restartedService.append({
      uploadID: created.upload.id,
      deviceID,
      expectedOffset: split,
      body: Readable.from([fixture.buffer.subarray(split)])
    });

    expect(completed.upload.state).toBe("completed");
    expect(completed.video?.videoID).toBe(fixture.manifest.videoID);
    expect(store.videos.get(fixture.manifest.videoID)?.currentMediaRevision).toBe(1);
    expect(store.revisionStorage.get(fixture.manifest.videoID)).toHaveLength(1);
    const storageKey = store.revisionStorage.get(fixture.manifest.videoID)?.[0];
    await expect(access(storage.resolveObjectPath(`${storageKey}/manifest.json`))).resolves.toBeUndefined();
    await expect(access(storage.resolveObjectPath(created.upload.partKey))).rejects.toThrow();

    const replay = await restartedService.create({
      deviceID,
      idempotencyKey: "restart-resume-key-0001",
      uploadLength: fixture.buffer.length,
      uploadMetadata: metadata
    });
    expect(replay.created).toBe(false);
    expect(replay.upload.id).toBe(created.upload.id);
  });

  it("recovers a process stop during validation and safely retriggers promotion", async () => {
    const fixture = await createDpvideoFixture();
    const { store, storage, service } = await harness(fixture.buffer.length);
    const deviceID = randomUUID();
    const created = await service.create({
      deviceID,
      idempotencyKey: "validation-recovery-key-01",
      uploadLength: fixture.buffer.length,
      uploadMetadata: uploadMetadata("recovery.dpvideo")
    });
    const partPath = storage.resolveObjectPath(created.upload.partKey);
    await writeFile(partPath, fixture.buffer);
    expect(await store.compareAndSetUploadOffset(
      created.upload.id,
      0,
      fixture.buffer.length,
      new Date("2026-08-20T10:00:00Z")
    )).toBe(true);
    await store.setUploadState(created.upload.id, "validating", new Date("2026-08-20T10:00:01Z"));

    const restartedService = uploadService(store, storage, fixture.buffer.length);
    await expect(restartedService.recoverInterrupted(new Date("2026-08-20T10:00:02Z"))).resolves.toBe(1);
    const completed = await restartedService.append({
      uploadID: created.upload.id,
      deviceID,
      expectedOffset: fixture.buffer.length,
      body: Readable.from([])
    }, new Date("2026-08-20T10:00:03Z"));

    expect(completed.upload.state).toBe("completed");
    expect(completed.video?.videoID).toBe(fixture.manifest.videoID);
    expect(store.revisionStorage.get(fixture.manifest.videoID)).toHaveLength(1);
  });

  it("keeps a stable video ID bound to its originating device", async () => {
    const videoID = randomUUID();
    const first = await createDpvideoFixture({ videoID, revision: 1 });
    const second = await createDpvideoFixture({ videoID, revision: 2 });
    const { store, service } = await harness(Math.max(first.buffer.length, second.buffer.length));
    const owner = randomUUID();
    const otherDevice = randomUUID();

    const firstUpload = await service.create({
      deviceID: owner,
      idempotencyKey: "owner-first-upload-key-001",
      uploadLength: first.buffer.length,
      uploadMetadata: uploadMetadata("owner-first.dpvideo")
    });
    await service.append({
      uploadID: firstUpload.upload.id,
      deviceID: owner,
      expectedOffset: 0,
      body: Readable.from([first.buffer])
    });

    const hostileUpload = await service.create({
      deviceID: otherDevice,
      idempotencyKey: "other-device-upload-key-01",
      uploadLength: second.buffer.length,
      uploadMetadata: uploadMetadata("other-device.dpvideo")
    });
    await expect(service.append({
      uploadID: hostileUpload.upload.id,
      deviceID: otherDevice,
      expectedOffset: 0,
      body: Readable.from([second.buffer])
    })).rejects.toMatchObject({ code: "dpvideo_video_owner_mismatch" });
    expect(store.videos.get(videoID)?.currentMediaRevision).toBe(1);
    expect(store.uploads.get(hostileUpload.upload.id)?.state).toBe("failed");

    const ownerRevision = await service.create({
      deviceID: owner,
      idempotencyKey: "owner-second-upload-key-01",
      uploadLength: second.buffer.length,
      uploadMetadata: uploadMetadata("owner-second.dpvideo")
    });
    await service.append({
      uploadID: ownerRevision.upload.id,
      deviceID: owner,
      expectedOffset: 0,
      body: Readable.from([second.buffer])
    });
    expect(store.videos.get(videoID)?.currentMediaRevision).toBe(2);
  });

  it("serializes concurrent PATCH attempts and reports the persisted winning offset", async () => {
    const { service } = await harness(100);
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "concurrent-patch-key-01",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("concurrent.dpvideo")
    });
    const attempts = await Promise.allSettled([
      service.append({
        uploadID: upload.upload.id,
        deviceID,
        expectedOffset: 0,
        body: Readable.from([Buffer.from("first")])
      }),
      service.append({
        uploadID: upload.upload.id,
        deviceID,
        expectedOffset: 0,
        body: Readable.from([Buffer.from("other")])
      })
    ]);

    expect(attempts.filter((result) => result.status === "fulfilled")).toHaveLength(1);
    const rejected = attempts.find((result) => result.status === "rejected");
    expect(rejected?.status === "rejected" ? rejected.reason : null)
      .toMatchObject({ code: "tus_offset_mismatch", responseHeaders: { "Upload-Offset": "5" } });
  });

  it("rejects excess concurrent upload bodies without queueing sockets", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-upload-gate-test-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const store = new MemoryHubFeatureStore();
    const service = uploadService(store, storage, 100, {
      maximumConcurrentAppends: 1,
      maximumConcurrentAppendsPerOwner: 1
    });
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "bounded-body-gate-key-01",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("bounded.dpvideo")
    });
    let releaseBody!: () => void;
    let bodyEntered!: () => void;
    const entered = new Promise<void>((resolve) => { bodyEntered = resolve; });
    const wait = new Promise<void>((resolve) => { releaseBody = resolve; });
    const first = service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: {
        async *[Symbol.asyncIterator]() {
          bodyEntered();
          await wait;
          yield Buffer.from("first");
        }
      }
    });
    await entered;

    await expect(service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([Buffer.from("second")])
    })).rejects.toMatchObject({ code: "tus_upload_busy", statusCode: 429 });
    releaseBody();
    await expect(first).resolves.toMatchObject({ upload: { uploadOffset: 5 } });
  });

  it("does not hold the global capacity mutex while a remote upload body stalls", async () => {
    const { service } = await harness(100);
    const firstDevice = randomUUID();
    const secondDevice = randomUUID();
    const firstUpload = await service.create({
      deviceID: firstDevice,
      idempotencyKey: "stalled-capacity-lock-key-01",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("stalled.dpvideo")
    });
    let releaseBody!: () => void;
    const blocked = new Promise<void>((resolve) => { releaseBody = resolve; });
    let bodyEntered!: () => void;
    const entered = new Promise<void>((resolve) => { bodyEntered = resolve; });
    const firstAppend = service.append({
      uploadID: firstUpload.upload.id,
      deviceID: firstDevice,
      expectedOffset: 0,
      body: {
        async *[Symbol.asyncIterator]() {
          bodyEntered();
          await blocked;
          yield Buffer.from("first");
        }
      }
    });
    await entered;

    const secondCreate = service.create({
      deviceID: secondDevice,
      idempotencyKey: "stalled-capacity-lock-key-02",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("independent.dpvideo")
    });
    let outcome: "created" | "timed-out";
    try {
      outcome = await Promise.race([
        secondCreate.then(() => "created" as const),
        new Promise<"timed-out">((resolve) => setTimeout(() => resolve("timed-out"), 250))
      ]);
    } finally {
      releaseBody();
      await firstAppend;
    }
    expect(outcome).toBe("created");
    await expect(secondCreate).resolves.toMatchObject({ created: true });
  });

  it("enforces aggregate reservations and releases terminal and expired uploads", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-upload-quota-test-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const store = new MemoryHubFeatureStore();
    const service = uploadService(store, storage, 100, {
      maximumActiveSessions: 1,
      maximumActiveSessionsPerOwner: 1,
      uploadTTLSeconds: 1
    });
    const deviceID = randomUUID();
    const startedAt = new Date("2026-08-20T10:00:00Z");
    const first = await service.create({
      deviceID,
      idempotencyKey: "quota-reservation-key-001",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("quota.dpvideo")
    }, startedAt);
    await expect(service.create({
      deviceID,
      idempotencyKey: "quota-reservation-key-002",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("quota-two.dpvideo")
    }, startedAt)).rejects.toMatchObject({ code: "tus_upload_quota_exceeded", statusCode: 429 });

    const swept = await service.sweepExpired(new Date("2026-08-20T10:00:02Z"));
    expect(swept).toEqual({ removed: 1, failures: 0 });
    expect(store.uploads.has(first.upload.id)).toBe(false);
    await expect(access(storage.resolveObjectPath(first.upload.partKey))).rejects.toThrow();
    await expect(service.create({
      deviceID,
      idempotencyKey: "quota-reservation-key-003",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("quota-three.dpvideo")
    }, new Date("2026-08-20T10:00:03Z"))).resolves.toMatchObject({ created: true });
  });

  it("subtracts outstanding remaining reservations from the live media capacity", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-upload-capacity-test-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const store = new MemoryHubFeatureStore();
    const gibibyte = 1024 ** 3;
    const maximumBytes = 20 * gibibyte;
    const service = uploadService(store, storage, maximumBytes, {
      minimumMediaFreeBytes: gibibyte
    });
    const capacity = vi.spyOn(storage, "probe").mockResolvedValue({
      writable: true,
      freeBytes: 30 * gibibyte,
      totalBytes: 100 * gibibyte,
      minimumFreeBytes: gibibyte
    });
    const deviceID = randomUUID();
    const first = await service.create({
      deviceID,
      idempotencyKey: "capacity-first-upload-001",
      uploadLength: maximumBytes,
      uploadMetadata: uploadMetadata("capacity-first.dpvideo")
    });

    await expect(service.create({
      deviceID,
      idempotencyKey: "capacity-second-upload-01",
      uploadLength: maximumBytes,
      uploadMetadata: uploadMetadata("capacity-second.dpvideo")
    })).rejects.toMatchObject({ code: "upload_storage_capacity_exceeded", statusCode: 507 });

    expect(await store.compareAndSetUploadOffset(
      first.upload.id,
      0,
      10 * gibibyte,
      new Date("2026-08-20T10:00:00Z")
    )).toBe(true);
    capacity.mockResolvedValue({
      writable: true,
      freeBytes: 31 * gibibyte,
      totalBytes: 100 * gibibyte,
      minimumFreeBytes: gibibyte
    });
    await expect(service.create({
      deviceID,
      idempotencyKey: "capacity-third-upload-001",
      uploadLength: maximumBytes,
      uploadMetadata: uploadMetadata("capacity-third.dpvideo")
    })).resolves.toMatchObject({ created: true });
  });

  it("rejects an append before reading its body when external capacity loss would cross the floor", async () => {
    const { service, storage, store } = await harness(100);
    const probe = vi.spyOn(storage, "probe")
      .mockResolvedValueOnce({ writable: true, freeBytes: 1_000, totalBytes: 2_000, minimumFreeBytes: 1 })
      .mockResolvedValue({ writable: true, freeBytes: 200, totalBytes: 2_000, minimumFreeBytes: 1 });
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "capacity-append-upload-01",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("capacity-append.dpvideo")
    });
    let bodyRead = false;

    await expect(service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: {
        async *[Symbol.asyncIterator]() {
          bodyRead = true;
          yield Buffer.alloc(100);
        }
      }
    })).rejects.toMatchObject({ code: "upload_storage_capacity_exceeded", statusCode: 507 });
    expect(bodyRead).toBe(false);
    expect(store.uploads.get(upload.upload.id)?.uploadOffset).toBe(0);
    expect(probe).toHaveBeenCalledTimes(2);
  });

  it("reserves expanded package capacity before extraction", async () => {
    const fixture = await createDpvideoFixture();
    const { service, storage, store } = await harness(fixture.buffer.length);
    const high = {
      writable: true,
      freeBytes: fixture.buffer.length * 10 + 1_000_000,
      totalBytes: fixture.buffer.length * 20 + 2_000_000,
      minimumFreeBytes: 1
    };
    const low = { ...high, freeBytes: 1 };
    const probe = vi.spyOn(storage, "probe")
      .mockResolvedValueOnce(high)
      .mockResolvedValueOnce(high)
      .mockResolvedValueOnce(high)
      .mockResolvedValue(low);
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "expanded-capacity-key-001",
      uploadLength: fixture.buffer.length,
      uploadMetadata: uploadMetadata("expanded.dpvideo")
    });
    let bodyRead = false;

    await expect(service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: {
        async *[Symbol.asyncIterator]() {
          bodyRead = true;
          yield fixture.buffer;
        }
      }
    })).rejects.toMatchObject({ code: "upload_storage_capacity_exceeded", statusCode: 507 });

    expect(bodyRead).toBe(true);
    expect(probe).toHaveBeenCalledTimes(4);
    expect(store.uploads.get(upload.upload.id)).toMatchObject({ state: "failed", uploadOffset: fixture.buffer.length });
    expect(store.videos.size).toBe(0);
    expect(await readdir(storage.resolveObjectPath("staging"))).toEqual([]);
  });

  it("keeps a promoted revision visible while the orphan sweep waits for its DB hand-off", async () => {
    const fixture = await createDpvideoFixture();
    const root = await mkdtemp(join(tmpdir(), "displaypilot-promotion-lock-test-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const store = new MemoryHubFeatureStore();
    const lock = new MediaMutationLock();
    const service = uploadService(store, storage, fixture.buffer.length, {}, lock);
    const videos = new VideoService(store, storage, 30);
    const originalPromotion = store.promoteVideoRevision.bind(store);
    let releasePromotion!: () => void;
    const blocked = new Promise<void>((resolve) => { releasePromotion = resolve; });
    let promotionEntered!: () => void;
    const entered = new Promise<void>((resolve) => { promotionEntered = resolve; });
    let promotedStorageKey = "";
    vi.spyOn(store, "promoteVideoRevision").mockImplementation(async (input) => {
      promotedStorageKey = input.storageKey;
      promotionEntered();
      await blocked;
      return originalPromotion(input);
    });
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "promotion-sweep-lock-key-01",
      uploadLength: fixture.buffer.length,
      uploadMetadata: uploadMetadata("promotion.dpvideo")
    });
    const completion = service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([fixture.buffer])
    });
    await entered;
    await expect(access(storage.resolveObjectPath(promotedStorageKey))).resolves.toBeUndefined();

    const maintenance = new HubMaintenanceService(
      store,
      videos,
      service,
      storage,
      60_000,
      0,
      lock
    );
    const sweep = maintenance.sweep(new Date(Date.now() + 1_000));
    const beforeCommit = await Promise.race([
      sweep.then(() => "settled" as const),
      new Promise<"waiting">((resolve) => setTimeout(() => resolve("waiting"), 100))
    ]);
    expect(beforeCommit).toBe("waiting");

    releasePromotion();
    await expect(completion).resolves.toMatchObject({ upload: { state: "completed" } });
    await expect(sweep).resolves.toMatchObject({ removedOrphanRevisions: 0, failures: 0 });
    await expect(access(storage.resolveObjectPath(promotedStorageKey))).resolves.toBeUndefined();
  });

  it("bounds package validation and preserves a completed offset for retry", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-validation-gate-test-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const store = new MemoryHubFeatureStore();
    const firstFixture = await createDpvideoFixture();
    const secondFixture = await createDpvideoFixture();
    const realInspector = new DpvideoInspector({
      maximumEntries: 100,
      maximumEntryBytes: 4 * 1024 * 1024,
      maximumUncompressedBytes: 8 * 1024 * 1024,
      maximumCompressionRatio: 200,
      maximumMetadataBytes: 512 * 1024
    });
    let releaseValidation!: () => void;
    let validationEntered!: () => void;
    const blocked = new Promise<void>((resolve) => { releaseValidation = resolve; });
    const entered = new Promise<void>((resolve) => { validationEntered = resolve; });
    let firstInspection = true;
    const blockingInspector = {
      inspect: async (uploadPath: string, stagedDirectory: string) => {
        if (firstInspection) {
          firstInspection = false;
          validationEntered();
          await blocked;
        }
        return realInspector.inspect(uploadPath, stagedDirectory);
      }
    } as unknown as DpvideoInspector;
    const maximumBytes = Math.max(firstFixture.buffer.length, secondFixture.buffer.length);
    const service = new TusUploadService(store, storage, blockingInspector, {
      maximumUploadBytes: maximumBytes,
      maximumChunkBytes: maximumBytes,
      uploadTTLSeconds: 3_600,
      minimumMediaFreeBytes: 1,
      maximumActiveSessions: 8,
      maximumActiveSessionsPerOwner: 8,
      maximumReservedBytes: maximumBytes * 8,
      maximumReservedBytesPerOwner: maximumBytes * 8,
      maximumConcurrentAppends: 2,
      maximumConcurrentAppendsPerOwner: 2,
      maximumConcurrentValidations: 1
    });
    const deviceID = randomUUID();
    const firstUpload = await service.create({
      deviceID,
      idempotencyKey: "validation-gate-first-001",
      uploadLength: firstFixture.buffer.length,
      uploadMetadata: uploadMetadata("validation-first.dpvideo")
    });
    const secondUpload = await service.create({
      deviceID,
      idempotencyKey: "validation-gate-second-01",
      uploadLength: secondFixture.buffer.length,
      uploadMetadata: uploadMetadata("validation-second.dpvideo")
    });
    const firstCompletion = service.append({
      uploadID: firstUpload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([firstFixture.buffer])
    });
    await entered;

    await expect(service.append({
      uploadID: secondUpload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([secondFixture.buffer])
    })).rejects.toMatchObject({ code: "tus_validation_busy", statusCode: 503 });
    expect(store.uploads.get(secondUpload.upload.id)).toMatchObject({
      state: "uploading",
      uploadOffset: secondFixture.buffer.length
    });
    await expect(access(storage.resolveObjectPath(secondUpload.upload.partKey))).resolves.toBeUndefined();

    releaseValidation();
    await expect(firstCompletion).resolves.toMatchObject({ upload: { state: "completed" } });
    await expect(service.append({
      uploadID: secondUpload.upload.id,
      deviceID,
      expectedOffset: secondFixture.buffer.length,
      body: Readable.from([])
    })).resolves.toMatchObject({ upload: { state: "completed" } });
  });

  it("discards a chunk on checksum mismatch without advancing the offset", async () => {
    const { service, storage } = await harness(100);
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "checksum-patch-key-0001",
      uploadLength: 100,
      uploadMetadata: uploadMetadata("checksum.dpvideo")
    });

    await expect(service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([Buffer.from("payload")]),
      checksumHeader: `sha256 ${Buffer.alloc(32).toString("base64")}`
    })).rejects.toMatchObject({ statusCode: 460, code: "tus_checksum_mismatch" });
    expect((await service.head(upload.upload.id, deviceID)).uploadOffset).toBe(0);
    expect((await stat(storage.resolveObjectPath(upload.upload.partKey))).size).toBe(0);
  });

  it("rolls back files and DB-visible media when final package validation fails", async () => {
    const fixture = await createDpvideoFixture({ corruptChecksumFor: "video.mp4" });
    const { service, store } = await harness(fixture.buffer.length);
    const deviceID = randomUUID();
    const upload = await service.create({
      deviceID,
      idempotencyKey: "invalid-package-key-01",
      uploadLength: fixture.buffer.length,
      uploadMetadata: uploadMetadata("invalid.dpvideo")
    });

    await expect(service.append({
      uploadID: upload.upload.id,
      deviceID,
      expectedOffset: 0,
      body: Readable.from([fixture.buffer]),
      checksumHeader: `sha256 ${createHash("sha256").update(fixture.buffer).digest("base64")}`
    })).rejects.toMatchObject({ code: "dpvideo_checksum_mismatch" });
    expect(store.videos.size).toBe(0);
    expect(store.uploads.get(upload.upload.id)?.state).toBe("failed");
  });
});

async function harness(maximumBytes: number): Promise<{
  store: MemoryHubFeatureStore;
  storage: LocalMediaStorage;
  service: TusUploadService;
}> {
  const root = await mkdtemp(join(tmpdir(), "displaypilot-upload-test-"));
  temporaryDirectories.push(root);
  const storage = new LocalMediaStorage(join(root, "media"));
  await storage.ensureReady();
  const store = new MemoryHubFeatureStore();
  return { store, storage, service: uploadService(store, storage, maximumBytes) };
}

function uploadService(
  store: MemoryHubFeatureStore,
  storage: LocalMediaStorage,
  maximumBytes: number,
  overrides: Partial<TusUploadLimits> = {},
  mediaMutationLock?: MediaMutationLock
): TusUploadService {
  return new TusUploadService(store, storage, new DpvideoInspector({
    maximumEntries: 100,
    maximumEntryBytes: Math.max(maximumBytes * 2, 1024 * 1024),
    maximumUncompressedBytes: Math.max(maximumBytes * 4, 4 * 1024 * 1024),
    maximumCompressionRatio: 200,
    maximumMetadataBytes: 512 * 1024
  }), {
    maximumUploadBytes: Math.max(maximumBytes, 100),
    maximumChunkBytes: Math.max(maximumBytes, 100),
    uploadTTLSeconds: 3_600,
    minimumMediaFreeBytes: 1,
    maximumActiveSessions: 32,
    maximumActiveSessionsPerOwner: 8,
    maximumReservedBytes: Math.max(maximumBytes * 64, 1024 * 1024),
    maximumReservedBytesPerOwner: Math.max(maximumBytes * 32, 512 * 1024),
    maximumConcurrentAppends: 2,
    maximumConcurrentAppendsPerOwner: 2,
    maximumConcurrentValidations: 2,
    ...overrides
  }, mediaMutationLock);
}

function uploadMetadata(fileName: string): string {
  return [
    `filename ${Buffer.from(fileName).toString("base64")}`,
    `filetype ${Buffer.from("application/vnd.displaypilot.dpvideo+zip").toString("base64")}`
  ].join(",");
}
