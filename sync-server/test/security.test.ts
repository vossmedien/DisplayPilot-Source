import { describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { readConfig } from "../src/config.js";
import { MemorySyncBlobStore } from "../src/sync-storage.js";
import { fakeDatabase, testEnvironment } from "./fixtures.js";

const headers = { host: "sync.example.test" };

async function relay(overrides: Record<string, string | undefined> = {}, onQuery?: (statement: string) => void) {
  return buildApp({
    config: readConfig(testEnvironment(overrides)),
    database: fakeDatabase(onQuery),
    blobs: new MemorySyncBlobStore()
  });
}

describe("relay edge policy", () => {
  it("sends security headers on answers and rejections", async () => {
    const app = await relay();
    for (const url of ["/health/live", "/v1/unknown"]) {
      const response = await app.inject({ url, headers });
      expect(response.headers).toMatchObject({
        "cache-control": "no-store",
        "content-security-policy": "default-src 'none'; frame-ancestors 'none'",
        "referrer-policy": "no-referrer",
        "strict-transport-security": "max-age=31536000",
        "x-content-type-options": "nosniff",
        "x-frame-options": "DENY"
      });
    }
    await app.close();
  });

  it("rejects host and origin confusion but answers health probes", async () => {
    const app = await relay();
    const status = async (extra: Record<string, string>) =>
      (await app.inject({ url: "/v1/unknown", headers: { ...headers, ...extra } })).statusCode;
    expect(await status({})).toBe(404);
    expect(await status({ host: "sync.example.test.evil" })).toBe(421);
    expect(await status({ origin: "https://evil.example" })).toBe(403);
    expect((await app.inject({ url: "/health/ready", headers: { host: "127.0.0.1:3000" } })).statusCode).toBe(200);
    await app.close();
  });

  it("rate-limits token attempts per client and does not bucket unknown paths separately", async () => {
    const app = await relay({ RATE_LIMIT_MAX: "2" });
    const attempt = (url: string) => app.inject({
      method: "POST", url, headers: { ...headers, "x-displaypilot-relay-token": "guess" }, payload: { ok: true }
    });
    expect((await attempt("/v1/sync/groups/create")).statusCode).toBe(401);
    expect((await attempt("/v1/sync/groups/create")).statusCode).toBe(401);
    expect((await attempt("/v1/sync/groups/create")).json()).toEqual({ error: "rate_limit_exceeded" });
    expect((await attempt("/v1/unmatched-a")).statusCode).toBe(404);
    expect((await attempt("/v1/unmatched-b")).statusCode).toBe(404);
    expect((await attempt("/v1/unmatched-c")).statusCode).toBe(429);
    await app.close();
  });

  it("limits ordinary request bodies", async () => {
    const app = await relay();
    const response = await app.inject({
      method: "POST",
      url: "/v1/sync/pairing/lookup",
      headers: { ...headers, "content-type": "application/json" },
      payload: Buffer.alloc(2 * 1024 * 1024, 0x78)
    });
    expect(response.statusCode).toBe(413);
    await app.close();
  });

  it("rejects unauthenticated large sync bodies before buffering or JSON parsing", async () => {
    let deviceQueries = 0;
    // The schema migration also mentions sync_devices; only count device authentication lookups.
    const app = await relay({}, (statement) => {
      if (statement.includes("FROM sync_devices") && !statement.includes("CREATE TABLE")) deviceQueries += 1;
    });
    const invalidJSON = Buffer.alloc(2 * 1024 * 1024, 0x78);
    for (const authorization of [undefined, `Device ${"a".repeat(36)}.${"b".repeat(32)}`]) {
      const response = await app.inject({
        method: "POST",
        url: "/v1/sync/records/push",
        headers: { ...headers, "content-type": "application/json", ...(authorization ? { authorization } : {}) },
        payload: invalidJSON
      });
      expect([response.statusCode, response.json()]).toEqual([401, { error: "device_auth_required" }]);
    }
    expect(deviceQueries).toBe(0);
    const unknown = await app.inject({
      method: "POST",
      url: "/v1/sync/devices/list",
      headers: { ...headers, authorization: `Device 1ec63b64-8ef7-4809-84fb-5a6604f587cc.${"b".repeat(32)}` },
      payload: { ok: true }
    });
    expect([unknown.statusCode, unknown.json()]).toEqual([401, { error: "device_revoked" }]);
    expect(deviceQueries).toBe(1);
    await app.close();
  });

  it("rejects unsafe relay size relationships and pairing lifetimes", () => {
    for (const overrides of [
      { SYNC_MAX_RECORD_BYTES: "100", SYNC_REQUEST_MAX_BYTES: "50" },
      { SYNC_REQUEST_MAX_BYTES: String(65 * 1024 * 1024) },
      { SYNC_PAIRING_TTL_SECONDS: "30" },
      { SYNC_PAIRING_TTL_SECONDS: "7200" }
    ]) {
      expect(() => readConfig(testEnvironment(overrides))).toThrow(/safety bounds/);
    }
  });
});
