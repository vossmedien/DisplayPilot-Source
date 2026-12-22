import { randomUUID } from "node:crypto";
import { access, mkdir, mkdtemp, rm, utimes, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { HubMaintenanceService } from "../../src/features/maintenance.js";
import { MediaService, parseByteRange } from "../../src/features/media.js";
import type { PromoteVideoInput } from "../../src/features/types.js";
import { VideoService } from "../../src/features/videos.js";
import { LocalMediaStorage } from "../../src/storage.js";
import { MemoryHubFeatureStore } from "./memory-store.js";

const roots: string[] = [];

afterEach(async () => {
  await Promise.all(roots.splice(0).map((root) => rm(root, { recursive: true, force: true })));
});

describe("published media and maintenance", () => {
  it("resolves validated current assets and parses bounded HTTP ranges", async () => {
    const { store, storage, videos, videoID } = await harness();
    const media = new MediaService(store, storage);
    const descriptor = await media.describe(videoID, `/api/v1/videos/${videoID}`);
    expect(descriptor).toMatchObject({
      videoURL: `/api/v1/videos/${videoID}/media?mediaRevision=1`,
      chaptersVTTURL: `/api/v1/videos/${videoID}/chapters.vtt?contentRevision=1`,
      captions: [{
        language: "de",
        url: `/api/v1/videos/${videoID}/captions/de?contentRevision=1`
      }]
    });
    const asset = await media.open(videoID, { kind: "video" });
    expect(asset).toMatchObject({ contentType: "video/mp4", size: 16 });
    expect(parseByteRange("bytes=2-7", asset.size)).toEqual({ start: 2, end: 7 });
    expect(parseByteRange("bytes=-4", asset.size)).toEqual({ start: 12, end: 15 });
    expect(parseByteRange("bytes=99-", asset.size)).toBeNull();
    expect(parseByteRange("bytes=0-1,4-5", asset.size)).toBeNull();

    const initial = await videos.get(videoID);
    const transcript = await videos.replaceTranscript(videoID, initial.etag, [{
      id: randomUUID(), startMs: 1_000, endMs: 2_000, text: "Aktueller <Untertitel>"
    }]);
    await videos.replaceChapters(videoID, transcript.etag, [{
      id: randomUUID(), startMs: 0, endMs: 5_000, title: "Aktuelles Kapitel", summary: ""
    }]);
    const currentDescriptor = await media.describe(videoID, `/api/v1/videos/${videoID}`);
    expect(currentDescriptor.chaptersVTTURL).toContain("contentRevision=3");
    const caption = await media.open(videoID, { kind: "caption", language: "de" });
    const chapters = await media.open(videoID, { kind: "chapters" });
    expect(caption.source).toBe("memory");
    expect(chapters.source).toBe("memory");
    if (caption.source === "memory") {
      expect(caption.data.toString("utf8")).toContain("Aktueller &lt;Untertitel&gt;");
    }
    if (chapters.source === "memory") {
      expect(chapters.data.toString("utf8")).toContain("Aktuelles Kapitel");
    }
  });

  it("purges expired trash and old staging/chunk/revision orphans but preserves referenced media", async () => {
    const { store, storage, videos, videoID, storageKey } = await harness();
    const initial = await videos.get(videoID);
    await videos.trash(videoID, initial.etag, new Date("2026-01-01T00:00:00Z"));
    const staging = storage.resolveObjectPath("staging/orphan");
    const chunk = storage.resolveObjectPath("upload-chunks/orphan.chunk");
    const orphanRevision = storage.resolveObjectPath(`videos/${videoID}/revisions/${randomUUID()}`);
    await mkdir(staging, { recursive: true });
    await mkdir(orphanRevision, { recursive: true });
    await mkdir(join(chunk, ".."), { recursive: true });
    await writeFile(chunk, "orphan");
    const old = new Date("2025-01-01T00:00:00Z");
    await Promise.all([utimes(staging, old, old), utimes(chunk, old, old), utimes(orphanRevision, old, old)]);

    const maintenance = new HubMaintenanceService(
      store,
      videos,
      { sweepExpired: async () => ({ removed: 0, failures: 0 }) },
      storage,
      60_000,
      60 * 60 * 1_000
    );
    const result = await maintenance.sweep(new Date("2026-02-15T00:00:00Z"));
    expect(result).toMatchObject({
      purgedVideos: 1,
      removedStagingEntries: 1,
      removedChunkEntries: 1,
      removedOrphanRevisions: 1,
      removedExpiredUploads: 0,
      failures: 0
    });
    await expect(videos.get(videoID, true)).rejects.toMatchObject({ code: "video_not_found" });
    await expect(access(storage.resolveObjectPath(storageKey))).rejects.toThrow();
  });
});

async function harness(): Promise<{
  store: MemoryHubFeatureStore;
  storage: LocalMediaStorage;
  videos: VideoService;
  videoID: string;
  storageKey: string;
}> {
  const root = await mkdtemp(join(tmpdir(), "displaypilot-media-maintenance-"));
  roots.push(root);
  const storage = new LocalMediaStorage(join(root, "media"));
  await storage.ensureReady();
  const store = new MemoryHubFeatureStore();
  const videos = new VideoService(store, storage, 30);
  const videoID = randomUUID();
  const revisionID = randomUUID();
  const storageKey = `videos/${videoID}/revisions/${revisionID}`;
  const revisionRoot = storage.resolveObjectPath(storageKey);
  await mkdir(join(revisionRoot, "thumbnails"), { recursive: true });
  const manifest = {
    schemaVersion: 1 as const,
    videoID,
    revision: 1,
    title: "Range-Test",
    description: "Medienbeschreibung",
    language: "de",
    durationMs: 5_000,
    exportedAt: "2026-01-01T00:00:00.000Z",
    appVersion: "1.0.0",
    appBuild: "500",
    sourceCommit: "a".repeat(40),
    files: {
      video: "video.mp4",
      transcript: "transcript.json",
      chapters: "chapters.json",
      captions: { de: "captions.de.vtt" },
      chaptersVTT: "chapters.vtt",
      poster: "poster.jpg",
      thumbnails: ["thumbnails/0001.jpg"]
    }
  };
  await Promise.all([
    writeFile(join(revisionRoot, "manifest.json"), JSON.stringify(manifest)),
    writeFile(join(revisionRoot, "video.mp4"), Buffer.from("0000ftyp00000000")),
    writeFile(join(revisionRoot, "poster.jpg"), Buffer.from([0xff, 0xd8, 0xff, 0xd9])),
    writeFile(join(revisionRoot, "captions.de.vtt"), "WEBVTT\n"),
    writeFile(join(revisionRoot, "chapters.vtt"), "WEBVTT\n")
  ]);
  const input: PromoteVideoInput = {
    uploadID: randomUUID(),
    owner: { kind: "admin", id: randomUUID() },
    revisionID,
    storageKey,
    now: new Date("2026-01-01T00:00:00Z"),
    validated: {
      manifest,
      transcript: [{ id: randomUUID(), startMs: 0, endMs: 1_000, text: "Einführung" }],
      chapters: [{ id: randomUUID(), startMs: 0, endMs: 5_000, title: "Start", summary: "" }],
      packageChecksum: "a".repeat(64),
      stagedDirectory: "/unused"
    }
  };
  await store.promoteVideoRevision(input);
  return { store, storage, videos, videoID, storageKey };
}
