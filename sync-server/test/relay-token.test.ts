import { describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { readConfig } from "../src/config.js";
import { relayTokenMatches } from "../src/relay-token.js";
import { MemorySyncBlobStore } from "../src/sync-storage.js";
import { fakeDatabase, testEnvironment, testToken } from "./fixtures.js";

const guardedRoutes = [
  "/v1/sync/bootstrap/check",
  "/v1/sync/groups/create",
  "/v1/sync/groups/recover",
  "/v1/sync/pairing/join"
];

async function relay(overrides: Record<string, string | undefined> = {}) {
  return buildApp({
    config: readConfig(testEnvironment(overrides)),
    database: fakeDatabase(),
    blobs: new MemorySyncBlobStore()
  });
}

function post(url: string, token?: string) {
  return {
    method: "POST" as const,
    url,
    headers: { host: "sync.example.test", ...(token === undefined ? {} : { "x-displaypilot-relay-token": token }) },
    payload: { ok: true }
  };
}

describe("relay access token", () => {
  it("is required by every request no device signature can authorise yet", async () => {
    const app = await relay();
    for (const route of guardedRoutes) {
      const missing = await app.inject(post(route));
      expect([missing.statusCode, missing.json()]).toEqual([401, { error: "relay_token_required" }]);
    }
    await app.close();
  });

  it("rejects a wrong token, including a prefix and an extension of the right one", async () => {
    const app = await relay();
    for (const wrong of ["", testToken.slice(0, -1), `${testToken}x`, "y".repeat(testToken.length)]) {
      const response = await app.inject(post("/v1/sync/groups/create", wrong));
      expect([response.statusCode, response.json()]).toEqual([401, { error: "relay_token_invalid" }]);
    }
    const accepted = await app.inject(post("/v1/sync/bootstrap/check", testToken));
    expect([accepted.statusCode, accepted.json()]).toEqual([200, { ok: true }]);
    await app.close();
  });

  it("does not replace a device signature", async () => {
    const app = await relay();
    const response = await app.inject(post("/v1/sync/devices/list", testToken));
    expect([response.statusCode, response.json()]).toEqual([401, { error: "device_auth_required" }]);
    await app.close();
  });

  it("refuses to start without a token unless open mode is explicit", () => {
    for (const RELAY_ALLOW_OPEN of [undefined, "", "0"]) {
      expect(() => readConfig(testEnvironment({ RELAY_ACCESS_TOKEN: "", RELAY_ALLOW_OPEN })))
        .toThrow(/RELAY_ACCESS_TOKEN is not set/);
    }
    expect(() => readConfig(testEnvironment({ RELAY_ACCESS_TOKEN: "", RELAY_ALLOW_OPEN: "true" }))).toThrow();
    expect(() => readConfig(testEnvironment({ RELAY_ACCESS_TOKEN: "too-short" }))).toThrow(/16 to 512/);
  });

  it("serves without a token only in explicit open mode", async () => {
    const app = await relay({ RELAY_ACCESS_TOKEN: "", RELAY_ALLOW_OPEN: "1" });
    expect((await app.inject(post("/v1/sync/bootstrap/check"))).statusCode).toBe(200);
    await app.close();
  });

  it("keeps enforcing a configured token when open mode is also set", async () => {
    const app = await relay({ RELAY_ALLOW_OPEN: "1" });
    expect((await app.inject(post("/v1/sync/bootstrap/check"))).statusCode).toBe(401);
    await app.close();
  });

  it("never matches repeated or absent headers", () => {
    expect(relayTokenMatches(undefined, testToken)).toBe(false);
    expect(relayTokenMatches([testToken], testToken)).toBe(false);
    expect(relayTokenMatches(testToken, testToken)).toBe(true);
  });
});
