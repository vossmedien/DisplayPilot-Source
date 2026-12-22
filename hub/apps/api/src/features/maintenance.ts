import { lstat, opendir, rm } from "node:fs/promises";
import { join } from "node:path";
import type { LocalMediaStorage } from "../storage.js";
import { MediaMutationLock } from "./media-mutation-lock.js";
import type { HubFeatureStore } from "./types.js";
import type { TusUploadService } from "./uploads.js";
import type { VideoService } from "./videos.js";

export interface MaintenanceSweepResult {
  purgedVideos: number;
  removedStagingEntries: number;
  removedChunkEntries: number;
  removedOrphanRevisions: number;
  removedExpiredUploads: number;
  failures: number;
}

export class HubMaintenanceService {
  private timer: NodeJS.Timeout | null = null;
  private running: Promise<MaintenanceSweepResult> | null = null;

  constructor(
    private readonly store: Pick<HubFeatureStore, "listExpiredTrashVideoIDs" | "isStorageKeyReferenced">,
    private readonly videos: Pick<VideoService, "purgeExpired">,
    private readonly uploads: Pick<TusUploadService, "sweepExpired">,
    private readonly storage: LocalMediaStorage,
    private readonly intervalMilliseconds: number,
    private readonly orphanGraceMilliseconds: number,
    private readonly mediaMutationLock = new MediaMutationLock()
  ) {}

  start(onError: (error: unknown) => void = () => undefined): void {
    if (this.timer) return;
    const run = () => { void this.sweep().catch(onError); };
    run();
    this.timer = setInterval(run, this.intervalMilliseconds);
    this.timer.unref();
  }

  stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }

  async sweep(now = new Date()): Promise<MaintenanceSweepResult> {
    if (this.running) return this.running;
    this.running = this.performSweep(now).finally(() => { this.running = null; });
    return this.running;
  }

  private async performSweep(now: Date): Promise<MaintenanceSweepResult> {
    const result: MaintenanceSweepResult = {
      purgedVideos: 0,
      removedStagingEntries: 0,
      removedChunkEntries: 0,
      removedOrphanRevisions: 0,
      removedExpiredUploads: 0,
      failures: 0
    };
    const expiredUploads = await this.uploads.sweepExpired(now).catch(() => null);
    if (expiredUploads) {
      result.removedExpiredUploads = expiredUploads.removed;
      result.failures += expiredUploads.failures;
    } else {
      result.failures += 1;
    }
    const videoIDs = await this.store.listExpiredTrashVideoIDs(now, 500);
    for (const videoID of videoIDs) {
      try {
        if (await this.videos.purgeExpired(videoID, now)) result.purgedVideos += 1;
      } catch {
        result.failures += 1;
      }
    }

    const cutoff = now.getTime() - this.orphanGraceMilliseconds;
    result.removedStagingEntries = await sweepChildren(
      this.storage.resolveObjectPath("staging"), cutoff
    ).catch(() => { result.failures += 1; return 0; });
    result.removedChunkEntries = await sweepChildren(
      this.storage.resolveObjectPath("upload-chunks"), cutoff
    ).catch(() => { result.failures += 1; return 0; });

    const videosRoot = this.storage.resolveObjectPath("videos");
    for await (const videoDirectory of safeDirectories(videosRoot)) {
      const revisionsRoot = join(videosRoot, videoDirectory, "revisions");
      for await (const revisionDirectory of safeDirectories(revisionsRoot)) {
        const storageKey = `videos/${videoDirectory}/revisions/${revisionDirectory}`;
        try {
          const removed = await this.mediaMutationLock.run(async () => {
            if (await this.store.isStorageKeyReferenced(storageKey)) return false;
            return removeIfOld(join(revisionsRoot, revisionDirectory), cutoff);
          });
          if (removed) {
            result.removedOrphanRevisions += 1;
          }
        } catch {
          result.failures += 1;
        }
      }
    }
    return result;
  }
}

async function sweepChildren(directory: string, cutoff: number): Promise<number> {
  let removed = 0;
  for await (const name of safeEntryNames(directory)) {
    if (await removeIfOld(join(directory, name), cutoff)) removed += 1;
  }
  return removed;
}

async function removeIfOld(path: string, cutoff: number): Promise<boolean> {
  const metadata = await lstat(path).catch(() => null);
  if (!metadata || metadata.mtimeMs > cutoff) return false;
  await rm(path, { recursive: true, force: true });
  return true;
}

async function* safeDirectories(directory: string): AsyncGenerator<string> {
  const handle = await opendir(directory).catch(() => null);
  if (!handle) return;
  for await (const entry of handle) {
    if (entry.isDirectory() && !entry.isSymbolicLink()) yield entry.name;
  }
}

async function* safeEntryNames(directory: string): AsyncGenerator<string> {
  const handle = await opendir(directory).catch(() => null);
  if (!handle) return;
  for await (const entry of handle) yield entry.name;
}
