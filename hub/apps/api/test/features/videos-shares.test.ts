import { randomUUID } from "node:crypto";
import { access, mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { hashOpaqueToken } from "../../src/security.js";
import type { PromoteVideoInput } from "../../src/features/types.js";
import { ShareService, VideoService } from "../../src/features/videos.js";
import { LocalMediaStorage } from "../../src/storage.js";
import { MemoryHubFeatureStore } from "./memory-store.js";
import { PasswordVerificationGate } from "../../src/passwords.js";

const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("stable video revisions, optimistic edits, shares, and trash", () => {
  it("keeps a stable videoID while exactly one concurrent ETag mutation wins", async () => {
    const { store, videos } = await harness();
    const videoID = randomUUID();
    await seedVideo(store, videoID, 1, "a".repeat(64));
    const initial = await videos.get(videoID);

    const attempts = await Promise.allSettled([
      videos.updateMetadata(videoID, initial.etag, { title: "Erster Titel" }),
      videos.updateMetadata(videoID, initial.etag, { description: "Zweite Änderung" })
    ]);

    expect(attempts.filter((result) => result.status === "fulfilled")).toHaveLength(1);
    const rejected = attempts.find((result) => result.status === "rejected");
    expect(rejected?.status === "rejected" ? rejected.reason : null)
      .toMatchObject({ code: "video_revision_conflict" });
    const current = await videos.get(videoID);
    expect(current.contentRevision).toBe(2);

    await seedVideo(store, videoID, 2, "b".repeat(64));
    const reuploaded = await videos.get(videoID);
    expect(reuploaded.videoID).toBe(videoID);
    expect(reuploaded.currentMediaRevision).toBe(2);
    expect(reuploaded.currentRevisionID).not.toBe(initial.currentRevisionID);
    const search = await videos.search("zweite revision");
    expect(search[0]).toMatchObject({
      videoID,
      matchType: "transcript",
      startMs: 1_234,
      deepLink: `/#/videos/${videoID}?t=1.234`
    });
  });

  it("stores only share token hashes and enforces password, expiry, revocation, and latest revision", async () => {
    const { store } = await harness();
    const shares = new ShareService(store);
    const videoID = randomUUID();
    await seedVideo(store, videoID, 1, "c".repeat(64));
    const created = await shares.create({
      videoID,
      password: "a strong share password",
      expiresAt: new Date("2026-08-21T10:00:00Z")
    }, new Date("2026-08-20T10:00:00Z"));

    expect(store.shares.get(created.shareID)?.tokenHash).toBe(hashOpaqueToken(created.shareToken));
    expect(JSON.stringify([...store.shares.values()])).not.toContain(created.shareToken);
    expect(store.shares.get(created.shareID)?.passwordHash).toMatch(/^\$argon2id\$/);
    const detailReads = vi.spyOn(store, "getVideo");
    await expect(shares.access(created.shareToken, "wrong password", new Date("2026-08-20T11:00:00Z")))
      .rejects.toMatchObject({ code: "share_password_invalid" });
    expect(detailReads).not.toHaveBeenCalled();
    await expect(shares.access(`dps_${"x".repeat(50)}`, undefined, new Date("2026-08-20T11:00:00Z")))
      .rejects.toMatchObject({ code: "share_invalid" });
    expect(detailReads).not.toHaveBeenCalled();

    const firstAccess = await shares.access(
      created.shareToken,
      "a strong share password",
      new Date("2026-08-20T11:00:00Z")
    );
    expect(firstAccess.mediaRevision).toBe(1);
    expect(detailReads).toHaveBeenCalledTimes(1);
    await seedVideo(store, videoID, 2, "d".repeat(64));
    const secondAccess = await shares.access(
      created.shareToken,
      "a strong share password",
      new Date("2026-08-20T12:00:00Z")
    );
    expect(secondAccess.videoID).toBe(videoID);
    expect(secondAccess.mediaRevision).toBe(2);

    const grant = await shares.createPlaybackGrant(
      created.shareToken,
      "a strong share password",
      new Date("2026-08-20T12:30:00Z")
    );
    expect(JSON.stringify([...store.playbackGrants.values()])).not.toContain(grant.rawGrant);
    const readsBeforePlayback = detailReads.mock.calls.length;
    // A new service instance models an API-process restart while the Hub DB
    // and the browser's path-scoped HttpOnly cookie remain intact.
    const restartedShares = new ShareService(store);
    const playback = await restartedShares.authorizePlayback(
      grant.rawGrant,
      grant.access.shareID,
      new Date("2026-08-20T12:31:00Z")
    );
    expect(playback.video.currentMediaRevision).toBe(2);
    expect(detailReads).toHaveBeenCalledTimes(readsBeforePlayback);

    await expect(shares.access(
      created.shareToken,
      "a strong share password",
      new Date("2026-08-21T10:00:00Z")
    )).rejects.toMatchObject({ code: "share_invalid" });
    await expect(restartedShares.authorizePlayback(
      grant.rawGrant,
      grant.access.shareID,
      new Date("2026-08-21T10:00:00Z")
    )).rejects.toMatchObject({ code: "share_invalid" });

    const revocable = await shares.create({ videoID });
    await shares.revoke(revocable.shareID);
    await expect(shares.access(revocable.shareToken, undefined))
      .rejects.toMatchObject({ code: "share_invalid" });
  });

  it("shares use the same fail-fast password verification budget", async () => {
    const { store } = await harness();
    const gate = new PasswordVerificationGate(1);
    const shares = new ShareService(store, gate);
    const videoID = randomUUID();
    await seedVideo(store, videoID, 1, "f".repeat(64));
    const created = await shares.create({ videoID, password: "a strong share password" });
    let release!: () => void;
    const blocked = new Promise<void>((resolve) => { release = resolve; });
    let entered!: () => void;
    const active = new Promise<void>((resolve) => { entered = resolve; });
    const occupied = gate.execute(async () => {
      entered();
      await blocked;
    });
    await active;
    try {
      await expect(shares.access(created.shareToken, "a strong share password"))
        .rejects.toMatchObject({
          code: "password_verification_busy",
          statusCode: 429,
          responseHeaders: { "Retry-After": "1" }
        });
    } finally {
      release();
      await occupied;
    }
  });

  it("paginates revision history without loading the full transcript", async () => {
    const { store, videos } = await harness();
    const videoID = randomUUID();
    for (let revision = 1; revision <= 125; revision += 1) {
      await seedVideo(store, videoID, revision, revision.toString(16).padStart(64, "0"));
    }
    const detailReads = vi.spyOn(store, "getVideo");

    const page = await videos.revisions(videoID, 50, 25);

    expect(page.total).toBe(125);
    expect(page.revisions).toHaveLength(25);
    expect(page.revisions[0]?.revisionNumber).toBe(75);
    expect(page.revisions.at(-1)?.revisionNumber).toBe(51);
    expect(detailReads).not.toHaveBeenCalled();
  });

  it("hides trashed videos, restores within retention, and requires exact permanent-delete confirmation", async () => {
    const { store, storage, videos } = await harness();
    const videoID = randomUUID();
    const storageKey = await seedVideo(store, videoID, 1, "e".repeat(64));
    const mediaPath = storage.resolveObjectPath(storageKey);
    await mkdir(mediaPath, { recursive: true });
    const initial = await videos.get(videoID);
    const deletedAt = new Date("2026-08-20T10:00:00Z");

    const trashed = await videos.trash(videoID, initial.etag, deletedAt);
    expect(trashed.deletedAt?.toISOString()).toBe(deletedAt.toISOString());
    expect(trashed.purgeAfter?.toISOString()).toBe("2026-09-19T10:00:00.000Z");
    expect(await videos.list()).toHaveLength(0);
    expect(await videos.list(true)).toHaveLength(1);

    const restored = await videos.restore(videoID, trashed.etag, new Date("2026-08-21T10:00:00Z"));
    expect(restored.deletedAt).toBeNull();
    expect(await videos.list()).toHaveLength(1);

    const trashedAgain = await videos.trash(videoID, restored.etag);
    await expect(videos.permanentlyDelete(videoID, randomUUID()))
      .rejects.toMatchObject({ code: "permanent_delete_confirmation_invalid" });
    expect(await videos.get(videoID, true)).toMatchObject({ contentRevision: trashedAgain.contentRevision });
    const restoredAgain = await videos.restore(videoID, trashedAgain.etag);
    const newestTrash = await videos.trash(videoID, restoredAgain.etag);
    await expect(videos.permanentlyDelete(videoID, videoID, trashedAgain.etag))
      .rejects.toMatchObject({ code: "video_revision_conflict" });
    await videos.permanentlyDelete(videoID, videoID, newestTrash.etag);
    await expect(videos.get(videoID, true)).rejects.toMatchObject({ code: "video_not_found" });
    await expect(access(mediaPath)).rejects.toThrow();
  });
});

async function harness(): Promise<{
  store: MemoryHubFeatureStore;
  storage: LocalMediaStorage;
  videos: VideoService;
}> {
  const root = await mkdtemp(join(tmpdir(), "displaypilot-video-test-"));
  temporaryDirectories.push(root);
  const storage = new LocalMediaStorage(join(root, "media"));
  await storage.ensureReady();
  const store = new MemoryHubFeatureStore();
  return { store, storage, videos: new VideoService(store, storage, 30) };
}

async function seedVideo(
  store: MemoryHubFeatureStore,
  videoID: string,
  sourceRevision: number,
  packageChecksum: string
): Promise<string> {
  const revisionID = randomUUID();
  const storageKey = `videos/${videoID}/revisions/${revisionID}`;
  const input: PromoteVideoInput = {
    uploadID: randomUUID(),
    owner: { kind: "admin", id: randomUUID() },
    revisionID,
    storageKey,
    now: new Date(Date.UTC(2026, 7, 19 + sourceRevision, 10, 0, 0)),
    validated: {
      manifest: {
        schemaVersion: 1,
        videoID,
        revision: sourceRevision,
        title: `Schulung Revision ${sourceRevision}`,
        description: "Metadaten für die Suche",
        language: "de",
        durationMs: 5_000,
        exportedAt: "2026-08-20T10:00:00.000Z",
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
      },
      transcript: [{
        id: randomUUID(),
        startMs: 1_234,
        endMs: 2_234,
        text: `${sourceRevision === 2 ? "zweite revision" : "erste revision"} im Transkript`
      }],
      chapters: [{
        id: randomUUID(),
        startMs: 0,
        endMs: 5_000,
        title: "Einführung",
        summary: "Kapitelinhalt"
      }],
      packageChecksum,
      stagedDirectory: "/unused-in-memory-test"
    }
  };
  await store.promoteVideoRevision(input);
  return storageKey;
}
