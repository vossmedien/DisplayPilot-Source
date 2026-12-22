import { randomUUID } from "node:crypto";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it, vi } from "vitest";
import { buildApp } from "../../src/app.js";
import { readConfig } from "../../src/config.js";
import type {
  AdminAccount,
  AdminSession,
  CreateAdminResult,
  HubStore,
  ReadinessSnapshot
} from "../../src/contracts.js";
import { DpvideoInspector } from "../../src/features/dpvideo.js";
import type { HubFeatureServices } from "../../src/features/index.js";
import { MediaService } from "../../src/features/media.js";
import { PairingService } from "../../src/features/pairing.js";
import { TusUploadService } from "../../src/features/uploads.js";
import { ShareService, VideoService } from "../../src/features/videos.js";
import { PasswordVerificationGate } from "../../src/passwords.js";
import { LocalMediaStorage } from "../../src/storage.js";
import { setupBootstrapFromToken } from "../../src/setup-bootstrap.js";
import { createDpvideoFixture } from "./dpvideo-fixture.js";
import { MemoryHubFeatureStore } from "./memory-store.js";

const temporaryDirectories: string[] = [];
const setupToken = "synthetic-feature-setup-token-000000000001";

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("Fastify Hub feature API", () => {
  it("enforces admin/CSRF boundaries and needs no activation after setup for pairing, TUS, video, and share flows", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-feature-api-"));
    temporaryDirectories.push(root);
    const storage = new LocalMediaStorage(join(root, "media"));
    await storage.ensureReady();
    const featureStore = new MemoryHubFeatureStore();
    const fixture = await createDpvideoFixture();
    const pairing = new PairingService(featureStore, 300);
    const passwordVerifications = new PasswordVerificationGate();
    const services: HubFeatureServices = {
      pairing,
      uploads: new TusUploadService(featureStore, storage, new DpvideoInspector({
        maximumEntries: 100,
        maximumEntryBytes: 4 * 1024 * 1024,
        maximumUncompressedBytes: 8 * 1024 * 1024,
        maximumCompressionRatio: 200,
        maximumMetadataBytes: 512 * 1024
      }), {
        maximumUploadBytes: 4 * 1024 * 1024,
        maximumChunkBytes: 4 * 1024 * 1024,
        uploadTTLSeconds: 3_600,
        minimumMediaFreeBytes: 1,
        maximumActiveSessions: 32,
        maximumActiveSessionsPerOwner: 8,
        maximumReservedBytes: 128 * 1024 * 1024,
        maximumReservedBytesPerOwner: 64 * 1024 * 1024,
        maximumConcurrentAppends: 4,
        maximumConcurrentAppendsPerOwner: 2,
        maximumConcurrentValidations: 2
      }),
      videos: new VideoService(featureStore, storage, 30),
      shares: new ShareService(featureStore, passwordVerifications),
      media: new MediaService(featureStore, storage),
      passwordVerifications
    };
    const config = readConfig({
      HUB_DEPLOYMENT_ENV: "test",
      HUB_DATABASE_URL: "postgres://unused-in-route-tests",
      HUB_PUBLIC_ORIGIN: "http://hub.test",
      HUB_COOKIE_SECURE: "false",
      HUB_MEDIA_DIRECTORY: storage.rootDirectory,
      HUB_TRUST_PROXY_HOPS: "0",
      HUB_UPLOAD_MAX_BYTES: String(4 * 1024 * 1024),
      HUB_UPLOAD_MAX_CHUNK_BYTES: String(4 * 1024 * 1024),
      HUB_DPVIDEO_MAX_ENTRY_BYTES: String(4 * 1024 * 1024),
      HUB_DPVIDEO_MAX_UNPACKED_BYTES: String(8 * 1024 * 1024),
      HUB_DPVIDEO_MAX_METADATA_BYTES: String(512 * 1024),
      HUB_DPVIDEO_MAX_IMAGE_BYTES: String(4 * 1024 * 1024)
    });
    const app = await buildApp({
      config,
      store: new MemoryAdminStore(),
      readiness: { probe: async () => readySnapshot },
      features: services,
      setupBootstrap: setupBootstrapFromToken(setupToken),
      logger: false
    });

    try {
      const noAdmin = await app.inject({ method: "GET", url: "/api/v1/devices" });
      expect(noAdmin.statusCode).toBe(401);

      const auth = await setupAdmin(app);
      const detailedReadiness = await app.inject({
        method: "GET",
        url: "/api/v1/system/readiness",
        headers: { cookie: auth.sessionCookie }
      });
      expect(detailedReadiness.statusCode).toBe(200);
      expect(detailedReadiness.json()).toMatchObject({ ready: true, database: "ready" });
      for (const [method, url] of [
        ["GET", "/api/v1/activation"],
        ["POST", "/api/v1/activation"],
        ["POST", "/api/v1/activation/deactivate"],
        ["GET", "/api/v1/updates/status"],
        ["POST", "/api/v1/updates/check"],
        ["POST", "/api/v1/updates/downloads"]
      ] as const) {
        const removed = await app.inject({ method, url, headers: protectedHeaders(auth) });
        expect(removed.statusCode, `${method} ${url}`).toBe(404);
      }
      const missingCsrf = await app.inject({
        method: "POST",
        url: "/api/v1/pairing-codes",
        headers: { cookie: auth.sessionCookie }
      });
      expect(missingCsrf.statusCode).toBe(403);

      const pairingCode = await app.inject({
        method: "POST",
        url: "/api/v1/pairing-codes",
        headers: protectedHeaders(auth)
      });
      expect(pairingCode.statusCode).toBe(201);
      const exchange = await app.inject({
        method: "POST",
        url: "/api/v1/pairing/exchange",
        payload: {
          code: pairingCode.json().code,
          deviceIdentifier: randomUUID(),
          displayName: "API Test Mac",
          appBuild: "500"
        }
      });
      expect(exchange.statusCode).toBe(200);
      const deviceToken = String(exchange.json().deviceToken);
      expect(JSON.stringify([...featureStore.tokenHashes.keys()])).not.toContain(deviceToken);

      const currentDevice = await app.inject({
        method: "GET",
        url: "/api/v1/devices/self",
        headers: { authorization: `Bearer ${deviceToken}` }
      });
      expect(currentDevice.statusCode).toBe(200);
      expect(currentDevice.json().device.id).toBe(exchange.json().device.id);

      const capabilities = await app.inject({ method: "OPTIONS", url: "/api/v1/uploads" });
      expect(capabilities.statusCode).toBe(204);
      expect(capabilities.headers["tus-extension"]).toContain("creation");

      const missingVersion = await app.inject({
        method: "POST",
        url: "/api/v1/uploads",
        headers: { authorization: `Bearer ${deviceToken}` }
      });
      expect(missingVersion.statusCode).toBe(412);

      const upload = await app.inject({
        method: "POST",
        url: "/api/v1/uploads",
        headers: {
          authorization: `Bearer ${deviceToken}`,
          "tus-resumable": "1.0.0",
          "upload-length": String(fixture.buffer.length),
          "upload-metadata": uploadMetadata("route-test.dpvideo"),
          "idempotency-key": "feature-route-upload-0001"
        }
      });
      expect(upload.statusCode).toBe(201);
      const location = String(upload.headers.location);
      const initialHead = await app.inject({
        method: "HEAD",
        url: location,
        headers: { authorization: `Bearer ${deviceToken}`, "tus-resumable": "1.0.0" }
      });
      expect(initialHead.statusCode).toBe(200);
      expect(initialHead.headers["upload-offset"]).toBe("0");

      const patch = await app.inject({
        method: "PATCH",
        url: location,
        headers: {
          authorization: `Bearer ${deviceToken}`,
          "tus-resumable": "1.0.0",
          "upload-offset": "0",
          "content-type": "application/offset+octet-stream"
        },
        payload: fixture.buffer
      });
      expect(patch.statusCode).toBe(204);
      expect(patch.headers["upload-offset"]).toBe(String(fixture.buffer.length));
      expect(patch.headers["video-id"]).toBe(fixture.manifest.videoID);
      const completedHead = await app.inject({
        method: "HEAD",
        url: location,
        headers: { authorization: `Bearer ${deviceToken}`, "tus-resumable": "1.0.0" }
      });
      expect(completedHead.headers["upload-state"]).toBe("completed");
      expect(completedHead.headers["upload-complete"]).toBe("1");
      expect(completedHead.headers["video-id"]).toBe(fixture.manifest.videoID);

      const recoveryUpload = await app.inject({
        method: "POST",
        url: "/api/v1/uploads",
        headers: {
          authorization: `Bearer ${deviceToken}`,
          "tus-resumable": "1.0.0",
          "upload-length": String(fixture.buffer.length),
          "upload-metadata": uploadMetadata("route-recovery.dpvideo"),
          "idempotency-key": "feature-recovery-upload-01"
        }
      });
      const recoveryLocation = String(recoveryUpload.headers.location);
      const recoveryID = recoveryLocation.split("/").at(-1)!;
      const recoveryRecord = await featureStore.findUpload(recoveryID);
      await writeFile(storage.resolveObjectPath(recoveryRecord!.partKey), fixture.buffer);
      expect(await featureStore.compareAndSetUploadOffset(
        recoveryID,
        0,
        fixture.buffer.length,
        new Date("2026-08-20T10:00:00Z")
      )).toBe(true);
      await featureStore.setUploadState(recoveryID, "validating", new Date("2026-08-20T10:00:01Z"));
      await services.uploads.recoverInterrupted(new Date("2026-08-20T10:00:02Z"));
      const recoveredPatch = await app.inject({
        method: "PATCH",
        url: recoveryLocation,
        headers: {
          authorization: `Bearer ${deviceToken}`,
          "tus-resumable": "1.0.0",
          "upload-offset": String(fixture.buffer.length),
          "content-type": "application/offset+octet-stream",
          "content-length": "0"
        },
        payload: Buffer.alloc(0)
      });
      expect(recoveredPatch.statusCode).toBe(204);
      expect(recoveredPatch.headers["upload-complete"]).toBe("1");
      expect(recoveredPatch.headers["video-id"]).toBe(fixture.manifest.videoID);

      const browserUpload = await app.inject({
        method: "POST",
        url: "/api/v1/uploads",
        headers: {
          ...protectedHeaders(auth),
          "tus-resumable": "1.0.0",
          "upload-length": String(fixture.buffer.length),
          "upload-metadata": uploadMetadata("browser-resume.dpvideo"),
          "idempotency-key": "feature-browser-upload-0001"
        }
      });
      expect(browserUpload.statusCode).toBe(201);
      const browserLocation = String(browserUpload.headers.location);
      const browserHead = await app.inject({
        method: "HEAD",
        url: browserLocation,
        headers: { cookie: auth.sessionCookie, "tus-resumable": "1.0.0" }
      });
      expect(browserHead.statusCode).toBe(200);
      const browserTerminate = await app.inject({
        method: "DELETE",
        url: browserLocation,
        headers: { ...protectedHeaders(auth), "tus-resumable": "1.0.0" }
      });
      expect(browserTerminate.statusCode).toBe(204);

      const videos = await app.inject({
        method: "GET",
        url: "/api/v1/videos",
        headers: { cookie: auth.sessionCookie }
      });
      expect(videos.statusCode).toBe(200);
      expect(videos.json().videos).toHaveLength(1);
      const video = videos.json().videos[0];
      expect(videos.json().page).toMatchObject({ total: 1, hasMore: false });
      const revisions = await app.inject({
        method: "GET",
        url: `/api/v1/videos/${fixture.manifest.videoID}/revisions`,
        headers: { cookie: auth.sessionCookie }
      });
      expect(revisions.statusCode).toBe(200);
      expect(revisions.json().revisions).toHaveLength(1);
      expect(revisions.json().page).toMatchObject({ total: 1, hasMore: false });
      const media = await app.inject({
        method: "GET",
        url: `/api/v1/videos/${fixture.manifest.videoID}/media`,
        headers: { cookie: auth.sessionCookie, range: "bytes=0-7" }
      });
      expect(media.statusCode).toBe(206);
      expect(media.headers["content-range"]).toMatch(/^bytes 0-7\//);
      expect(media.rawPayload).toHaveLength(8);

      const share = await app.inject({
        method: "POST",
        url: `/api/v1/videos/${fixture.manifest.videoID}/shares`,
        headers: protectedHeaders(auth),
        payload: { password: "route share password" }
      });
      expect(share.statusCode).toBe(201);
      const rawShareToken = String(share.json().shareToken);
      expect(JSON.stringify([...featureStore.shares.values()])).not.toContain(rawShareToken);
      const access = await app.inject({
        method: "POST",
        url: "/api/v1/public/shares/access",
        headers: { authorization: `Share ${rawShareToken}` },
        payload: { password: "route share password" }
      });
      expect(access.statusCode).toBe(200);
      expect(access.json()).toMatchObject({ videoID: fixture.manifest.videoID, mediaRevision: 1 });
      expect(access.json()).not.toHaveProperty("deepLinkBase");
      expect(access.body).not.toContain(rawShareToken);
      const shareID = String(access.json().shareID);
      const grantCookie = cookieFrom(access, `displaypilot_hub_share_${shareID.replaceAll("-", "")}`);
      const fullMetadataReads = vi.spyOn(featureStore, "getVideo");
      const recordReads = vi.spyOn(featureStore, "getVideoRecord");
      const publicMedia = await app.inject({
        method: "GET",
        url: `/api/v1/public/shares/${shareID}/media`,
        headers: { cookie: grantCookie, range: "bytes=-4" }
      });
      expect(publicMedia.statusCode).toBe(206);
      expect(publicMedia.rawPayload).toHaveLength(4);
      expect(fullMetadataReads).not.toHaveBeenCalled();
      expect(recordReads).not.toHaveBeenCalled();
      expect(video.videoID).toBe(fixture.manifest.videoID);

      const preservedVideo = await app.inject({
        method: "GET",
        url: `/api/v1/videos/${fixture.manifest.videoID}`,
        headers: { cookie: auth.sessionCookie }
      });
      expect(preservedVideo.statusCode).toBe(200);
      const preservedExport = await app.inject({
        method: "GET",
        url: `/api/v1/videos/${fixture.manifest.videoID}/export/video.mp4`,
        headers: { cookie: auth.sessionCookie, range: "bytes=0-7" }
      });
      expect(preservedExport.statusCode).toBe(206);
      expect(preservedExport.headers["content-disposition"]).toContain("attachment");
      const preservedMetadataExport = await app.inject({
        method: "GET",
        url: `/api/v1/videos/${fixture.manifest.videoID}/export/metadata.json`,
        headers: { cookie: auth.sessionCookie }
      });
      expect(preservedMetadataExport.statusCode).toBe(200);
      expect(preservedMetadataExport.json()).toMatchObject({
        schemaVersion: 1,
        video: { videoID: fixture.manifest.videoID },
        shares: [{ id: shareID, passwordProtected: true }]
      });
      expect(JSON.stringify(preservedMetadataExport.json())).not.toContain(rawShareToken);
      const preservedSharePlayback = await app.inject({
        method: "GET",
        url: `/api/v1/public/shares/${shareID}/media`,
        headers: { cookie: grantCookie, range: "bytes=0-3" }
      });
      expect(preservedSharePlayback.statusCode).toBe(206);
    } finally {
      await app.close();
    }
  });
});

const readySnapshot: ReadinessSnapshot = {
  ready: true,
  database: "ready",
  migrations: { status: "ready", appliedVersion: 5, expectedVersion: 5 },
  mediaStorage: { writable: true, freeBytes: 4_096, totalBytes: 8_192, minimumFreeBytes: 1 }
};

class MemoryAdminStore implements HubStore {
  account: AdminAccount | null = null;
  readonly sessions = new Map<string, AdminSession>();

  async isSetupComplete(): Promise<boolean> { return this.account !== null; }

  async createAdminOnce(email: string, passwordHash: string): Promise<CreateAdminResult> {
    if (this.account) return { kind: "already_configured" };
    this.account = { id: randomUUID(), email, passwordHash };
    return { kind: "created", account: this.account };
  }

  async findAdminByEmail(email: string): Promise<AdminAccount | null> {
    return this.account?.email === email ? this.account : null;
  }

  async createSession(adminID: string, tokenHash: string, expiresAt: Date): Promise<AdminSession> {
    if (!this.account || this.account.id !== adminID) throw new Error("Unknown admin");
    const session = { id: randomUUID(), adminID, email: this.account.email, expiresAt };
    this.sessions.set(tokenHash, session);
    return session;
  }

  async findSession(tokenHash: string, now: Date): Promise<AdminSession | null> {
    const session = this.sessions.get(tokenHash);
    return session && session.expiresAt > now ? session : null;
  }

  async deleteSession(tokenHash: string): Promise<void> { this.sessions.delete(tokenHash); }
  async ping(): Promise<void> {}
  async close(): Promise<void> {}
}

async function setupAdmin(app: FastifyInstance): Promise<{
  csrfToken: string;
  csrfCookie: string;
  sessionCookie: string;
}> {
  const csrf = await app.inject({ method: "GET", url: "/api/v1/auth/csrf" });
  const csrfToken = String(csrf.json().csrfToken);
  const csrfCookie = cookieFrom(csrf, "displaypilot_hub_csrf");
  const setup = await app.inject({
    method: "POST",
    url: "/api/v1/setup",
    headers: { origin: "http://hub.test", "x-csrf-token": csrfToken, cookie: csrfCookie },
    payload: { email: "admin@example.test", password: "correct horse battery staple", setupToken }
  });
  expect(setup.statusCode).toBe(201);
  return {
    csrfToken,
    csrfCookie,
    sessionCookie: cookieFrom(setup, "displaypilot_hub_session")
  };
}

function protectedHeaders(auth: { csrfToken: string; csrfCookie: string; sessionCookie: string }) {
  return {
    origin: "http://hub.test",
    "x-csrf-token": auth.csrfToken,
    cookie: `${auth.csrfCookie}; ${auth.sessionCookie}`
  };
}

function cookieFrom(
  response: { headers: Record<string, string | string[] | number | undefined> },
  name: string
): string {
  const raw = response.headers["set-cookie"];
  const values = Array.isArray(raw) ? raw : raw ? [String(raw)] : [];
  const cookie = values.map((value) => value.split(";", 1)[0]!).find((value) => value.startsWith(`${name}=`));
  if (!cookie) throw new Error(`Expected ${name} cookie`);
  return cookie;
}

function uploadMetadata(fileName: string): string {
  return [
    `filename ${Buffer.from(fileName).toString("base64")}`,
    `filetype ${Buffer.from("application/vnd.displaypilot.dpvideo+zip").toString("base64")}`
  ].join(",");
}
