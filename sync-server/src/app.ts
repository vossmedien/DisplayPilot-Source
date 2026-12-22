import Fastify, { LogController, type FastifyInstance } from "fastify";
import { ZodError } from "zod";
import type { AppConfig } from "./config.js";
import { type Database, migrate } from "./database.js";
import { validateRequestAuthority } from "./origin-policy.js";
import { privacySafeErrorType, privacySafeRouteTemplate } from "./privacy-logging.js";
import { boundedRateLimitRouteKey, FixedWindowRateLimiter } from "./rate-limit.js";
import { registerSyncRoutes } from "./sync-routes.js";
import { FileSyncBlobStore, type SyncBlobStore } from "./sync-storage.js";

declare module "fastify" {
  interface FastifyRequest {
    rawBody?: Buffer;
  }
}

interface Dependencies {
  config: AppConfig;
  database: Database;
  blobs?: SyncBlobStore;
}

export async function buildApp(dependencies: Dependencies): Promise<FastifyInstance> {
  const { config, database } = dependencies;
  const blobs = dependencies.blobs ?? new FileSyncBlobStore(config.SYNC_BLOB_DIRECTORY);
  await migrate(database);
  const app = Fastify({
    logController: new LogController({ disableRequestLogging: true }),
    logger: {
      base: null,
      level: process.env.LOG_LEVEL ?? "info",
      redact: {
        paths: [
          "req.url",
          "req.headers.authorization",
          "req.headers.cookie",
          "req.headers.x-displaypilot-relay-token",
          "request.url"
        ],
        censor: "[REDACTED]"
      }
    },
    bodyLimit: 1_048_576,
    trustProxy: [...config.TRUSTED_PROXIES],
    requestIdHeader: false
  });

  app.addHook("onResponse", async (request, reply) => {
    app.log.info({
      requestId: request.id,
      method: request.method,
      route: privacySafeRouteTemplate(request),
      statusCode: reply.statusCode,
      durationMilliseconds: Math.round(reply.elapsedTime * 1_000) / 1_000
    }, "relay request completed");
  });

  const rateLimiter = new FixedWindowRateLimiter(
    config.RATE_LIMIT_MAX,
    config.RATE_LIMIT_WINDOW_SECONDS * 1_000
  );
  const secureTransport = config.PUBLIC_URL.startsWith("https:");

  app.addHook("onRequest", async (request, reply) => {
    reply.headers({
      "Cache-Control": "no-store",
      "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
      "Cross-Origin-Resource-Policy": "same-origin",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
      "X-Frame-Options": "DENY",
      ...(secureTransport ? { "Strict-Transport-Security": "max-age=31536000" } : {})
    });
    const pathname = new URL(request.url, "http://displaypilot.invalid").pathname;
    if (pathname.startsWith("/health/")) return;
    const authority = validateRequestAuthority(
      {
        ...(request.headers.host ? { host: request.headers.host } : {}),
        ...(request.headers.origin ? { origin: request.headers.origin } : {})
      },
      { allowedHosts: config.ALLOWED_HOSTS, allowedOrigins: [config.PUBLIC_URL] }
    );
    if (!authority.allowed) {
      return reply.code(authority.error === "host_not_allowed" ? 421 : 403).send({ error: authority.error });
    }
    if (request.method === "POST" && pathname.startsWith("/v1/")) {
      const decision = rateLimiter.consume(
        `${request.ip}:${boundedRateLimitRouteKey(request.routeOptions.url)}`
      );
      reply.header("RateLimit-Limit", decision.limit);
      reply.header("RateLimit-Remaining", decision.remaining);
      reply.header("RateLimit-Reset", Math.ceil(decision.resetAt / 1_000));
      if (!decision.allowed) {
        reply.header("Retry-After", Math.max(Math.ceil((decision.resetAt - Date.now()) / 1_000), 1));
        return reply.code(429).send({ error: "rate_limit_exceeded" });
      }
    }
  });

  app.removeContentTypeParser("application/json");
  app.addContentTypeParser("application/json", { parseAs: "buffer" }, (request, body, done) => {
    const rawBody = Buffer.isBuffer(body) ? body : Buffer.from(body);
    request.rawBody = rawBody;
    try {
      done(null, JSON.parse(rawBody.toString("utf8")));
    } catch (error) {
      done(error as Error, undefined);
    }
  });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof ZodError) {
      return reply.code(400).send({ error: "invalid_request", issues: error.issues.map((issue) => issue.message) });
    }
    const status = (error as { statusCode?: number }).statusCode;
    if (status && status >= 400 && status < 500) {
      return reply.code(status).send({ error: status === 413 ? "request_too_large" : "invalid_request" });
    }
    app.log.error({
      requestId: request.id,
      method: request.method,
      route: privacySafeRouteTemplate(request),
      errorType: privacySafeErrorType(error)
    }, "relay request failed");
    return reply.code(500).send({ error: "internal_error" });
  });

  app.get("/health/live", async () => ({ status: "ok" }));
  app.get("/health/ready", async (_request, reply) => {
    await database.query("SELECT 1");
    return reply.send({ status: "ready" });
  });

  registerSyncRoutes(app, { config, database, blobs });

  app.addHook("onClose", async () => database.end());
  return app;
}
