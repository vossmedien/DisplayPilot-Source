import { describe, expect, it } from "vitest";
import { csrfCookieName, readConfig, sessionCookieName } from "../src/config.js";

const baseEnvironment = {
  HUB_DEPLOYMENT_ENV: "test",
  HUB_DATABASE_URL: "postgres://hub:secret@localhost:5432/hub",
  HUB_PUBLIC_ORIGIN: "http://hub.test",
  HUB_COOKIE_SECURE: "false",
  HUB_MEDIA_DIRECTORY: "/tmp/displaypilot-hub-test-media"
};

describe("Hub configuration", () => {
  it("normalizes a valid test configuration and uses non-Host cookies", () => {
    const config = readConfig(baseEnvironment);

    expect(config.publicOrigin).toBe("http://hub.test");
    expect(config.sessionTTLSeconds).toBe(43_200);
    expect(config.setupTokenFile).toBe("/tmp/displaypilot-hub-test-media/.bootstrap/setup-token");
    expect(config.trustProxyHops).toBe(0);
    expect(sessionCookieName(config)).toBe("displaypilot_hub_session");
    expect(csrfCookieName(config)).toBe("displaypilot_hub_csrf");
  });

  it("requires HTTPS and Secure cookies in production", () => {
    expect(() => readConfig({
      ...baseEnvironment,
      HUB_DEPLOYMENT_ENV: "production"
    })).toThrow("Production HUB_PUBLIC_ORIGIN must use HTTPS");

    expect(() => readConfig({
      ...baseEnvironment,
      HUB_DEPLOYMENT_ENV: "production",
      HUB_PUBLIC_ORIGIN: "https://hub.example.test"
    })).toThrow("Production cookies must be Secure");

    const config = readConfig({
      ...baseEnvironment,
      HUB_DEPLOYMENT_ENV: "production",
      HUB_PUBLIC_ORIGIN: "https://hub.example.test",
      HUB_COOKIE_SECURE: "true"
    });
    expect(sessionCookieName(config)).toBe("__Host-displaypilot_hub_session");
    expect(csrfCookieName(config)).toBe("__Host-displaypilot_hub_csrf");
  });

  it("rejects non-canonical origins and sessions longer than seven days", () => {
    expect(() => readConfig({
      ...baseEnvironment,
      HUB_PUBLIC_ORIGIN: "http://hub.test/path"
    })).toThrow("canonical origin");

    expect(() => readConfig({
      ...baseEnvironment,
      HUB_SESSION_TTL_SECONDS: String(7 * 24 * 60 * 60 + 1)
    })).toThrow("must not exceed seven days");
  });

  it("starts with leftover activation settings from an older installation and ignores them", () => {
    const config = readConfig({
      ...baseEnvironment,
      HUB_COMMERCIAL_ACTIVATION_URL: "https://commercial.example.test/v2/",
      HUB_RECEIPT_PUBLIC_KEY_BASE64: "synthetic-receipt-public-key"
    });

    expect(Object.keys(config).join(" ")).not.toMatch(/commercial|receipt|release|update/i);
  });
});
