import Fastify from "fastify";
import { describe, expect, it } from "vitest";
import { privacySafeErrorType, privacySafeRouteTemplate } from "../src/privacy-logging.js";

describe("privacy-bounded operational logging", () => {
  it("uses the registered route template instead of raw query values", async () => {
    const app = Fastify({ logger: false });
    let observedRoute = "";
    app.get("/v2/releases/catalog", async (request) => {
      observedRoute = privacySafeRouteTemplate(request);
      return { ok: true };
    });

    try {
      await app.inject({ url: "/v2/releases/catalog?licenseKey=not-a-real-license" });
      expect(observedRoute).toBe("/v2/releases/catalog");
    } finally {
      await app.close();
    }
  });

  it("collapses unmatched URLs and untrusted error names", async () => {
    const app = Fastify({ logger: false });
    let observedRoute = "";
    app.setNotFoundHandler(async (request, reply) => {
      observedRoute = privacySafeRouteTemplate(request);
      return reply.code(404).send({ error: "not_found" });
    });
    const untrusted = new Error("synthetic private path");
    untrusted.name = "Error with private detail";

    try {
      await app.inject({ url: "/synthetic-private-name?token=not-a-real-token" });
      expect(observedRoute).toBe("unmatched");
      expect(privacySafeErrorType(new TypeError("ignored detail"))).toBe("TypeError");
      expect(privacySafeErrorType(untrusted)).toBe("Error");
      expect(privacySafeErrorType("ignored detail")).toBe("UnknownError");
    } finally {
      await app.close();
    }
  });
});
