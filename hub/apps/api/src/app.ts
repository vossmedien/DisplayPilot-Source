import Fastify, {
  LogController,
  type FastifyInstance,
  type FastifyReply,
  type FastifyRequest
} from "fastify";
import cookie from "@fastify/cookie";
import helmet from "@fastify/helmet";
import rateLimit from "@fastify/rate-limit";
import { z, ZodError } from "zod";
import type { HubConfig } from "./config.js";
import { csrfCookieName, sessionCookieName } from "./config.js";
import type { AdminAccount, AdminSession, HubStore, ReadinessProviding } from "./contracts.js";
import { hashAdminPassword, PasswordVerificationGate } from "./passwords.js";
import {
  hashOpaqueToken,
  normalizeAdminEmail,
  randomOpaqueToken,
  secureTokenEqual
} from "./security.js";
import type { HubFeatureServices } from "./features/index.js";
import { HubFeatureError } from "./features/errors.js";
import { registerHubFeatureRoutes } from "./features/routes.js";
import type { SetupBootstrap } from "./setup-bootstrap.js";
import { HUB_SOFTWARE_BUILD, HUB_SOFTWARE_VERSION } from "./version.js";
import { privacySafeErrorType, privacySafeRouteTemplate } from "./privacy-logging.js";

const adminCredentialsSchema = z.object({
  email: z.string().trim().email().max(254),
  password: z.string().min(12).max(256)
});
const setupCredentialsSchema = adminCredentialsSchema.extend({
  setupToken: z.string().min(32).max(256)
});

interface AppDependencies {
  config: HubConfig;
  store: HubStore;
  readiness: ReadinessProviding;
  setupBootstrap: SetupBootstrap;
  features?: HubFeatureServices;
  passwordVerificationGate?: PasswordVerificationGate;
  logger?: boolean;
}

interface AuthenticatedRequest {
  session: AdminSession;
  rawToken: string;
}

export async function buildApp(dependencies: AppDependencies): Promise<FastifyInstance> {
  const { config, store, readiness } = dependencies;
  const trustProxy: boolean | ((address: string, hop: number) => boolean) = config.trustProxyHops === 0
    ? false
    : (_address: string, hop: number) => hop < config.trustProxyHops;
  const app = Fastify({
    logController: new LogController({ disableRequestLogging: true }),
    logger: dependencies.logger === false ? false : {
      base: null,
      level: config.logLevel,
      redact: {
        paths: [
          "req.url",
          "req.originalUrl",
          "req.raw.url",
          "req.query",
          "req.headers.cookie",
          "req.headers.authorization",
          "req.headers.x-csrf-token",
          "req.headers.upload-metadata",
          "request.url",
          "request.originalUrl",
          "request.raw.url",
          "request.query",
          "password",
          "body.password",
          "body.setupToken",
          "body.code",
          "body.existingDeviceToken"
        ],
        censor: "[REDACTED]"
      }
    },
    bodyLimit: 64 * 1024,
    trustProxy,
    requestIdHeader: false,
    requestTimeout: config.requestTimeoutMilliseconds
  });

  await app.register(cookie, { hook: "onRequest" });
  await app.register(helmet, {
    global: true,
    crossOriginEmbedderPolicy: false,
    hsts: config.deploymentEnvironment === "production"
      ? { maxAge: 31_536_000, includeSubDomains: true, preload: false }
      : false,
    contentSecurityPolicy: {
      directives: {
        defaultSrc: ["'none'"],
        connectSrc: ["'self'"],
        frameAncestors: ["'none'"],
        baseUri: ["'none'"],
        formAction: ["'self'"]
      }
    },
    referrerPolicy: { policy: "no-referrer" }
  });
  await app.register(rateLimit, {
    global: true,
    max: 120,
    timeWindow: "1 minute",
    hook: "onRequest",
    keyGenerator: (request) => request.ip,
    errorResponseBuilder: () => ({ error: "rate_limit_exceeded" })
  });
  if (dependencies.features) {
    app.addContentTypeParser("application/offset+octet-stream", (_request, payload, done) => {
      done(null, payload);
    });
  }

  const sessionName = sessionCookieName(config);
  const csrfName = csrfCookieName(config);
  const baseCookie = {
    path: "/",
    secure: config.cookieSecure,
    sameSite: "strict" as const
  };
  const dummyPasswordHash = await hashAdminPassword(randomOpaqueToken());
  const passwordVerifications = dependencies.passwordVerificationGate ??
    dependencies.features?.passwordVerifications ?? new PasswordVerificationGate();

  app.addHook("onResponse", async (request, reply) => {
    app.log.info({
      requestId: request.id,
      method: request.method,
      route: privacySafeRouteTemplate(request),
      statusCode: reply.statusCode,
      durationMilliseconds: Math.round(reply.elapsedTime * 1_000) / 1_000
    }, "hub request completed");
  });

  app.addHook("onSend", async (request, reply, payload) => {
    if (request.url.startsWith("/api/") || request.url.startsWith("/health/")) {
      reply.header("Cache-Control", "no-store");
      reply.header("Pragma", "no-cache");
    }
    if (request.url.startsWith("/api/v1/uploads") && request.method !== "OPTIONS") {
      reply.header("Tus-Resumable", "1.0.0");
    }
    return payload;
  });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof HubFeatureError) {
      for (const [name, value] of Object.entries(error.responseHeaders)) reply.header(name, value);
      return reply.code(error.statusCode).send({ error: error.code });
    }
    if (error instanceof ZodError) {
      return reply.code(400).send({
        error: "invalid_request",
        fields: [...new Set(error.issues.map((issue) => String(issue.path[0] ?? "request")))]
      });
    }
    const statusCode = (error as { statusCode?: number }).statusCode;
    if (statusCode && statusCode >= 400 && statusCode < 500) {
      return reply.code(statusCode).send({
        error: (error as { code?: string }).code === "FST_ERR_CTP_BODY_TOO_LARGE"
          ? "request_too_large"
          : "request_rejected"
      });
    }
    app.log.error({
      requestId: request.id,
      method: request.method,
      route: privacySafeRouteTemplate(request),
      errorType: privacySafeErrorType(error)
    }, "hub request failed");
    return reply.code(500).send({ error: "internal_error" });
  });

  const assertStateChangeProtection = (request: FastifyRequest): void => {
    if (request.headers.origin !== config.publicOrigin) {
      throw new HubFeatureError(403, "origin_not_allowed");
    }
    const header = firstHeader(request.headers["x-csrf-token"]);
    const cookieValue = request.cookies[csrfName];
    if (!secureTokenEqual(header, cookieValue)) {
      throw new HubFeatureError(403, "csrf_invalid");
    }
  };
  const requireStateChangeProtection = async (request: FastifyRequest): Promise<void> => {
    assertStateChangeProtection(request);
  };

  const authenticate = async (request: FastifyRequest): Promise<AuthenticatedRequest | null> => {
    const rawToken = request.cookies[sessionName];
    if (!rawToken || rawToken.length < 32 || rawToken.length > 128) return null;
    const session = await store.findSession(hashOpaqueToken(rawToken), new Date());
    return session ? { session, rawToken } : null;
  };

  const requireAdmin = async (request: FastifyRequest): Promise<void> => {
    if (!await authenticate(request)) throw new HubFeatureError(401, "admin_session_required");
  };

  const issueSession = async (reply: FastifyReply, account: AdminAccount): Promise<AdminSession> => {
    const token = randomOpaqueToken();
    const expiresAt = new Date(Date.now() + config.sessionTTLSeconds * 1_000);
    const session = await store.createSession(account.id, hashOpaqueToken(token), expiresAt);
    reply.setCookie(sessionName, token, {
      ...baseCookie,
      httpOnly: true,
      maxAge: config.sessionTTLSeconds
    });
    return session;
  };

  app.get("/health/live", async () => ({ status: "ok" }));
  app.get("/health/ready", async (_request, reply) => {
    const snapshot = await readiness.probe();
    return reply
      .code(snapshot.ready ? 200 : 503)
      .send({ status: snapshot.ready ? "ready" : "not_ready" });
  });

  app.get("/api/v1/version", async () => ({
    name: "DisplayPilot Video Hub",
    version: HUB_SOFTWARE_VERSION,
    build: HUB_SOFTWARE_BUILD,
    apiVersion: "v1",
    stage: "release",
    capabilities: dependencies.features
      ? [
        "single-admin-setup",
        "admin-session",
        "device-pairing",
        "device-self-status",
        "tus-upload",
        "dpvideo-validation",
        "video-revisions",
        "http-range-player",
        "browser-upload-resume",
        "shares",
        "trash",
        "maintenance-sweeper",
        "local-media-storage"
      ]
      : ["single-admin-setup", "admin-session", "local-media-storage"]
  }));

  app.get("/api/v1/auth/csrf", {
    config: { rateLimit: { max: 60, timeWindow: "1 minute" } }
  }, async (_request, reply) => {
    const token = randomOpaqueToken();
    reply.setCookie(csrfName, token, {
      ...baseCookie,
      httpOnly: true,
      maxAge: 60 * 60
    });
    return reply.send({ csrfToken: token });
  });

  app.get("/api/v1/system/status", async (request) => {
    const [setupComplete, authenticated] = await Promise.all([
      store.isSetupComplete(),
      authenticate(request)
    ]);
    return {
      setupRequired: !setupComplete,
      authenticated: Boolean(authenticated),
      adminEmail: authenticated?.session.email ?? null
    };
  });

  app.get("/api/v1/auth/session", async (request, reply) => {
    const authenticated = await authenticate(request);
    if (!authenticated) return reply.code(401).send({ authenticated: false });
    return reply.send({
      authenticated: true,
      admin: { email: authenticated.session.email },
      expiresAt: authenticated.session.expiresAt.toISOString()
    });
  });

  app.get("/api/v1/system/readiness", { preHandler: requireAdmin }, async (_request, reply) => {
    const snapshot = await readiness.probe();
    return reply.code(snapshot.ready ? 200 : 503).send(snapshot);
  });

  app.post("/api/v1/setup", {
    preHandler: requireStateChangeProtection,
    config: { rateLimit: { max: 5, timeWindow: "1 hour" } }
  }, async (request, reply) => {
    const input = setupCredentialsSchema.parse(request.body);
    const email = normalizeAdminEmail(input.email);
    if (await store.isSetupComplete()) {
      return reply.code(409).send({ error: "setup_already_completed" });
    }
    if (!dependencies.setupBootstrap.verify(input.setupToken)) {
      throw new HubFeatureError(401, "setup_token_invalid");
    }
    const passwordHash = await hashAdminPassword(input.password);
    const result = await store.createAdminOnce(email, passwordHash);
    if (result.kind === "already_configured") {
      return reply.code(409).send({ error: "setup_already_completed" });
    }
    await dependencies.setupBootstrap.consume();
    await issueSession(reply, result.account);
    return reply.code(201).send({ setupComplete: true, admin: { email: result.account.email } });
  });

  app.post("/api/v1/auth/login", {
    preHandler: requireStateChangeProtection,
    config: { rateLimit: { max: 10, timeWindow: "1 minute", ban: 2 } }
  }, async (request, reply) => {
    const input = adminCredentialsSchema.parse(request.body);
    if (!await store.isSetupComplete()) {
      return reply.code(409).send({ error: "setup_required" });
    }
    const email = normalizeAdminEmail(input.email);
    const account = await store.findAdminByEmail(email);
    const valid = await passwordVerifications.verify(
      account?.passwordHash ?? dummyPasswordHash,
      input.password
    );
    if (!account || !valid) {
      return reply.code(401).send({ error: "invalid_credentials" });
    }
    const session = await issueSession(reply, account);
    return reply.send({
      authenticated: true,
      admin: { email: account.email },
      expiresAt: session.expiresAt.toISOString()
    });
  });

  app.post("/api/v1/auth/logout", {
    preHandler: requireStateChangeProtection,
    config: { rateLimit: { max: 30, timeWindow: "1 minute" } }
  }, async (request, reply) => {
    const rawToken = request.cookies[sessionName];
    if (rawToken) await store.deleteSession(hashOpaqueToken(rawToken));
    reply.clearCookie(sessionName, { ...baseCookie, httpOnly: true });
    return reply.code(204).send();
  });

  if (dependencies.features) {
    await registerHubFeatureRoutes(app, dependencies.features, {
      requireAdmin,
      requireAdminWrite: [requireStateChangeProtection, requireAdmin],
      authenticateAdmin: async (request) => (await authenticate(request))?.session ?? null,
      authenticateAdminWrite: async (request) => {
        assertStateChangeProtection(request);
        const authenticated = await authenticate(request);
        if (!authenticated) throw new HubFeatureError(401, "admin_session_required");
        return authenticated.session;
      }
    }, config);
    dependencies.features.maintenance?.start((error) => {
      app.log.warn({ code: error instanceof Error ? error.name : "maintenance_error" }, "hub maintenance sweep failed");
    });
  }

  app.addHook("onClose", async () => {
    dependencies.features?.maintenance?.stop();
    await store.close();
  });
  return app;
}

function firstHeader(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}
