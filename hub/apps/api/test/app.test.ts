import { randomUUID } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import type { HubConfig } from "../src/config.js";
import type {
  AdminAccount,
  AdminSession,
  CreateAdminResult,
  HubStore,
  ReadinessProviding,
  ReadinessSnapshot
} from "../src/contracts.js";
import { setupBootstrapFromToken } from "../src/setup-bootstrap.js";
import { PasswordVerificationGate } from "../src/passwords.js";

const publicOrigin = "http://hub.test";
const setupToken = "synthetic-setup-bootstrap-token-000000000001";
const config: HubConfig = {
  deploymentEnvironment: "test",
  databaseURL: "postgres://unused-in-unit-tests",
  publicOrigin,
  cookieSecure: false,
  sessionTTLSeconds: 3_600,
  mediaDirectory: "/tmp/displaypilot-hub-test-media",
  setupTokenFile: "/tmp/displaypilot-hub-test-media/.bootstrap/setup-token",
  minimumMediaFreeBytes: 1,
  migrationsDirectory: "/tmp/displaypilot-hub-test-migrations",
  port: 3_000,
  trustProxyHops: 0,
  logLevel: "silent",
  requestTimeoutMilliseconds: 15 * 60 * 1_000,
  pairingTTLSeconds: 300,
  uploadTTLSeconds: 86_400,
  maximumUploadBytes: 20 * 1024 * 1024,
  maximumUploadChunkBytes: 4 * 1024 * 1024,
  maximumActiveUploadSessions: 64,
  maximumActiveUploadSessionsPerOwner: 4,
  maximumReservedUploadBytes: 80 * 1024 * 1024,
  maximumReservedUploadBytesPerOwner: 40 * 1024 * 1024,
  maximumConcurrentUploadAppends: 16,
  maximumConcurrentUploadAppendsPerOwner: 2,
  maximumConcurrentUploadValidations: 2,
  maximumDpvideoEntries: 1_000,
  maximumDpvideoEntryBytes: 20 * 1024 * 1024,
  maximumDpvideoUncompressedBytes: 50 * 1024 * 1024,
  maximumDpvideoCompressionRatio: 200,
  maximumDpvideoMetadataBytes: 4 * 1024 * 1024,
  maximumDpvideoImageBytes: 4 * 1024 * 1024,
  maximumDpvideoImagePixels: 40_000_000,
  maximumDpvideoImageDimension: 16_384,
  maximumDpvideoCaptionTracks: 32,
  maximumTranscriptSegments: 50_000,
  maximumChapterMarkers: 2_000,
  trashRetentionDays: 30,
  sweepIntervalSeconds: 21_600,
  orphanGraceSeconds: 86_400
};

const readySnapshot: ReadinessSnapshot = {
  ready: true,
  database: "ready",
  migrations: { status: "ready", appliedVersion: 6, expectedVersion: 6 },
  mediaStorage: { writable: true, freeBytes: 2_048, totalBytes: 4_096, minimumFreeBytes: 1 }
};

describe("Hub setup and admin session API", () => {
  it("requires CSRF, performs setup exactly once, and uses opaque HttpOnly sessions", async () => {
    const store = new InMemoryHubStore();
    const app = await createTestApp(store);
    try {
      const rejected = await app.inject({
        method: "POST",
        url: "/api/v1/setup",
        payload: { email: "admin@example.test", password: "correct horse battery staple", setupToken }
      });
      expect(rejected.statusCode).toBe(403);
      expect(rejected.json()).toEqual({ error: "origin_not_allowed" });

      const csrf = await fetchCsrf(app);
      const wrongBootstrap = await app.inject({
        method: "POST",
        url: "/api/v1/setup",
        headers: protectedHeaders(csrf),
        payload: {
          email: "attacker@example.test",
          password: "correct horse battery staple",
          setupToken: "synthetic-wrong-bootstrap-token-0000000001"
        }
      });
      expect(wrongBootstrap.statusCode).toBe(401);
      expect(wrongBootstrap.json()).toEqual({ error: "setup_token_invalid" });
      expect(store.account).toBeNull();

      const setup = await app.inject({
        method: "POST",
        url: "/api/v1/setup",
        headers: protectedHeaders(csrf),
        payload: { email: " Admin@Example.Test ", password: "correct horse battery staple", setupToken }
      });
      expect(setup.statusCode).toBe(201);
      expect(setup.json()).toEqual({
        setupComplete: true,
        admin: { email: "admin@example.test" }
      });
      expect(store.account?.passwordHash).toMatch(/^\$argon2id\$/);
      expect(store.account?.passwordHash).not.toContain("correct horse battery staple");

      const sessionCookie = cookieFrom(setup, "displaypilot_hub_session");
      const setCookie = headerValues(setup.headers["set-cookie"]).join("; ");
      expect(setCookie).toContain("HttpOnly");
      expect(setCookie).toContain("SameSite=Strict");
      expect(setCookie).not.toContain("correct horse battery staple");
      expect(sessionCookie).not.toContain(store.sessions.keys().next().value ?? "impossible-hash");

      const duplicate = await app.inject({
        method: "POST",
        url: "/api/v1/setup",
        headers: protectedHeaders(csrf),
        payload: { email: "other@example.test", password: "another very strong password", setupToken }
      });
      expect(duplicate.statusCode).toBe(409);
      expect(store.account?.email).toBe("admin@example.test");

      const authenticated = await app.inject({
        method: "GET",
        url: "/api/v1/auth/session",
        headers: { cookie: [csrf.cookie, sessionCookie].join("; ") }
      });
      expect(authenticated.statusCode).toBe(200);
      expect(authenticated.json().admin.email).toBe("admin@example.test");

      const logout = await app.inject({
        method: "POST",
        url: "/api/v1/auth/logout",
        headers: protectedHeaders(csrf, sessionCookie)
      });
      expect(logout.statusCode).toBe(204);

      const expiredSession = await app.inject({
        method: "GET",
        url: "/api/v1/auth/session",
        headers: { cookie: sessionCookie }
      });
      expect(expiredSession.statusCode).toBe(401);

      const invalidLogin = await app.inject({
        method: "POST",
        url: "/api/v1/auth/login",
        headers: protectedHeaders(csrf),
        payload: { email: "admin@example.test", password: "this password is wrong" }
      });
      expect(invalidLogin.statusCode).toBe(401);
      expect(invalidLogin.json()).toEqual({ error: "invalid_credentials" });

      const validLogin = await app.inject({
        method: "POST",
        url: "/api/v1/auth/login",
        headers: protectedHeaders(csrf),
        payload: { email: "ADMIN@example.test", password: "correct horse battery staple" }
      });
      expect(validLogin.statusCode).toBe(200);
      expect(cookieFrom(validLogin, "displaypilot_hub_session")).toMatch(/^displaypilot_hub_session=/);
    } finally {
      await app.close();
    }
  });

  it("allows only one winner when setup requests race", async () => {
    const store = new InMemoryHubStore();
    const app = await createTestApp(store);
    try {
      const csrf = await fetchCsrf(app);
      const requests = ["first@example.test", "second@example.test"].map((email) => app.inject({
        method: "POST",
        url: "/api/v1/setup",
        headers: protectedHeaders(csrf),
        payload: { email, password: "a sufficiently long setup password", setupToken }
      }));
      const responses = await Promise.all(requests);

      expect(responses.map((response) => response.statusCode).sort()).toEqual([201, 409]);
      expect(store.createdAdminCount).toBe(1);
    } finally {
      await app.close();
    }
  });

  it("fails fast when the shared Argon2 verification budget is occupied", async () => {
    const store = new InMemoryHubStore();
    const gate = new PasswordVerificationGate(1);
    const app = await createTestApp(store, readySnapshot, gate);
    let release!: () => void;
    const blocked = new Promise<void>((resolve) => { release = resolve; });
    try {
      const csrf = await fetchCsrf(app);
      const setup = await app.inject({
        method: "POST",
        url: "/api/v1/setup",
        headers: protectedHeaders(csrf),
        payload: { email: "admin@example.test", password: "correct horse battery staple", setupToken }
      });
      expect(setup.statusCode).toBe(201);

      let entered!: () => void;
      const active = new Promise<void>((resolve) => { entered = resolve; });
      const occupied = gate.execute(async () => {
        entered();
        await blocked;
      });
      await active;
      const login = await app.inject({
        method: "POST",
        url: "/api/v1/auth/login",
        headers: protectedHeaders(csrf),
        payload: { email: "admin@example.test", password: "correct horse battery staple" }
      });
      expect(login.statusCode).toBe(429);
      expect(login.json()).toEqual({ error: "password_verification_busy" });
      expect(login.headers["retry-after"]).toBe("1");
      release();
      await occupied;
    } finally {
      release?.();
      await app.close();
    }
  });

  it("reports degraded readiness and applies security and cache headers", async () => {
    const degraded: ReadinessSnapshot = {
      ...readySnapshot,
      ready: false,
      mediaStorage: { ...readySnapshot.mediaStorage, writable: false, freeBytes: 0 }
    };
    const app = await createTestApp(new InMemoryHubStore(), degraded);
    try {
      const readiness = await app.inject({ method: "GET", url: "/health/ready" });
      expect(readiness.statusCode).toBe(503);
      expect(readiness.json()).toEqual({ status: "not_ready" });
      expect(readiness.headers["cache-control"]).toBe("no-store");
      const detailedReadiness = await app.inject({ method: "GET", url: "/api/v1/system/readiness" });
      expect(detailedReadiness.statusCode).toBe(401);

      const version = await app.inject({ method: "GET", url: "/api/v1/version" });
      expect(version.statusCode).toBe(200);
      expect(version.json()).toMatchObject({ stage: "release" });
      expect(version.body).not.toMatch(/receipt|activation|update/i);
      expect(version.headers["content-security-policy"]).toContain("default-src 'none'");
      expect(version.headers["x-content-type-options"]).toBe("nosniff");
      expect(version.headers["x-frame-options"]).toBe("SAMEORIGIN");
      expect(version.headers["cache-control"]).toBe("no-store");
    } finally {
      await app.close();
    }
  });
});

async function createTestApp(
  store: HubStore,
  snapshot: ReadinessSnapshot = readySnapshot,
  passwordVerificationGate?: PasswordVerificationGate
): Promise<FastifyInstance> {
  const readiness: ReadinessProviding = { probe: async () => snapshot };
  return buildApp({
    config,
    store,
    readiness,
    setupBootstrap: setupBootstrapFromToken(setupToken),
    ...(passwordVerificationGate ? { passwordVerificationGate } : {}),
    logger: false
  });
}

async function fetchCsrf(app: FastifyInstance): Promise<{ token: string; cookie: string }> {
  const response = await app.inject({ method: "GET", url: "/api/v1/auth/csrf" });
  expect(response.statusCode).toBe(200);
  return {
    token: response.json<{ csrfToken: string }>().csrfToken,
    cookie: cookieFrom(response, "displaypilot_hub_csrf")
  };
}

function protectedHeaders(csrf: { token: string; cookie: string }, sessionCookie?: string) {
  return {
    origin: publicOrigin,
    "x-csrf-token": csrf.token,
    cookie: [csrf.cookie, sessionCookie].filter(Boolean).join("; ")
  };
}

function cookieFrom(
  response: { headers: Record<string, string | string[] | number | undefined> },
  name: string
): string {
  const cookie = headerValues(response.headers["set-cookie"])
    .map((value) => value.split(";", 1)[0]!)
    .find((value) => value.startsWith(`${name}=`));
  if (!cookie) throw new Error(`Expected ${name} response cookie`);
  return cookie;
}

function headerValues(value: string | string[] | number | undefined): string[] {
  if (!value) return [];
  return Array.isArray(value) ? value : [String(value)];
}

class InMemoryHubStore implements HubStore {
  account: AdminAccount | null = null;
  readonly sessions = new Map<string, AdminSession>();
  createdAdminCount = 0;

  async isSetupComplete(): Promise<boolean> {
    return this.account !== null;
  }

  async createAdminOnce(email: string, passwordHash: string): Promise<CreateAdminResult> {
    if (this.account) return { kind: "already_configured" };
    const account = { id: randomUUID(), email, passwordHash };
    this.account = account;
    this.createdAdminCount += 1;
    return { kind: "created", account };
  }

  async findAdminByEmail(email: string): Promise<AdminAccount | null> {
    return this.account?.email === email ? this.account : null;
  }

  async createSession(adminID: string, tokenHash: string, expiresAt: Date): Promise<AdminSession> {
    const account = this.account;
    if (!account || account.id !== adminID) throw new Error("Unknown test admin");
    const session = { id: randomUUID(), adminID, email: account.email, expiresAt };
    this.sessions.set(tokenHash, session);
    return session;
  }

  async findSession(tokenHash: string, now: Date): Promise<AdminSession | null> {
    const session = this.sessions.get(tokenHash);
    return session && session.expiresAt > now ? session : null;
  }

  async deleteSession(tokenHash: string): Promise<void> {
    this.sessions.delete(tokenHash);
  }

  async ping(): Promise<void> {}

  async close(): Promise<void> {}
}
