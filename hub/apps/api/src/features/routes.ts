import type { FastifyInstance, FastifyReply, FastifyRequest, preHandlerHookHandler } from "fastify";
import { z } from "zod";
import type { HubConfig } from "../config.js";
import type { AdminSession } from "../contracts.js";
import { HubFeatureError } from "./errors.js";
import type { HubFeatureServices } from "./index.js";
import { sendMediaAsset } from "./media.js";
import type { UploadOwner, VideoDetail, VideoRecord } from "./types.js";

const uuid = z.string().uuid();
const pairingExchangeSchema = z.strictObject({
  code: z.string().trim().min(8).max(9),
  deviceIdentifier: uuid,
  displayName: z.string().trim().min(1).max(100),
  appBuild: z.string().trim().min(1).max(64),
  existingDeviceToken: z.string().min(40).max(128).optional()
});
const metadataPatchSchema = z.strictObject({
  title: z.string().trim().min(1).max(300).optional(),
  description: z.string().max(10_000).optional(),
  language: z.string().trim().min(2).max(35).optional()
}).refine((value) => Object.keys(value).length > 0, "At least one metadata field is required");
const transcriptSegmentSchema = z.strictObject({
  id: uuid,
  startMs: z.number().int().nonnegative(),
  endMs: z.number().int().positive(),
  text: z.string().trim().min(1).max(20_000),
  speaker: z.string().trim().min(1).max(200).optional(),
  confidence: z.number().min(0).max(1).optional()
});
const chapterSchema = z.strictObject({
  id: uuid,
  startMs: z.number().int().nonnegative(),
  endMs: z.number().int().positive(),
  title: z.string().trim().min(1).max(300),
  summary: z.string().max(10_000).default(""),
  keywords: z.array(z.string().trim().min(1).max(100)).max(100).optional()
});
const shareSchema = z.strictObject({
  password: z.string().min(12).max(256).optional(),
  expiresAt: z.iso.datetime({ offset: true }).optional()
});
const shareAccessSchema = z.strictObject({ password: z.string().max(256).optional() });
const permanentDeleteSchema = z.strictObject({ confirmVideoID: uuid });
export interface HubFeatureRouteGuards {
  requireAdmin: preHandlerHookHandler;
  requireAdminWrite: preHandlerHookHandler[];
  authenticateAdmin(request: FastifyRequest): Promise<AdminSession | null>;
  authenticateAdminWrite(request: FastifyRequest): Promise<AdminSession>;
}

export async function registerHubFeatureRoutes(
  app: FastifyInstance,
  services: HubFeatureServices,
  guards: HubFeatureRouteGuards,
  config: HubConfig
): Promise<void> {
  app.options("/api/v1/uploads", async (_request, reply) => tusCapabilities(reply, config));

  app.post("/api/v1/pairing-codes", {
    preHandler: guards.requireAdminWrite,
    config: { rateLimit: { max: 10, timeWindow: "1 hour" } }
  }, async (_request, reply) => reply.code(201).send(await services.pairing.createCode()));

  app.post("/api/v1/pairing/exchange", {
    config: { rateLimit: { max: 10, timeWindow: "5 minutes", ban: 3 } }
  }, async (request, reply) => {
    const input = pairingExchangeSchema.parse(request.body);
    return reply.send(await services.pairing.exchange(input));
  });

  app.get("/api/v1/devices/self", {
    config: { rateLimit: { max: 120, timeWindow: "1 minute" } }
  }, async (request) => ({
    device: (await services.pairing.authenticateAuthorization(
      firstHeader(request.headers.authorization)
    )).device
  }));

  app.get("/api/v1/devices", { preHandler: guards.requireAdmin }, async () => ({
    devices: await services.pairing.list()
  }));

  app.delete<{ Params: { deviceID: string } }>("/api/v1/devices/:deviceID", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    await services.pairing.revoke(uuid.parse(request.params.deviceID));
    return reply.code(204).send();
  });

  app.post("/api/v1/uploads", {
    config: { rateLimit: { max: 60, timeWindow: "1 minute" } }
  }, async (request, reply) => {
    requireTusVersion(request);
    const owner = await uploadOwner(request, services, guards, true);
    const length = parseUnsignedHeader(request.headers["upload-length"], "tus_upload_length_invalid");
    const idempotencyKey = firstHeader(request.headers["idempotency-key"]);
    if (!idempotencyKey) throw new HubFeatureError(400, "idempotency_key_required");
    const result = await services.uploads.create({
      owner,
      idempotencyKey,
      uploadLength: length,
      uploadMetadata: firstHeader(request.headers["upload-metadata"]) ?? ""
    });
    return reply
      .code(201)
      .header("Location", `/api/v1/uploads/${result.upload.id}`)
      .header("Tus-Resumable", "1.0.0")
      .header("Upload-Offset", String(result.upload.uploadOffset))
      .header("Upload-Expires", result.upload.expiresAt.toUTCString())
      .send();
  });

  app.head<{ Params: { uploadID: string } }>("/api/v1/uploads/:uploadID", async (request, reply) => {
    requireTusVersion(request);
    const owner = await uploadOwner(request, services, guards, false);
    const upload = await services.uploads.head(uuid.parse(request.params.uploadID), owner);
    reply
      .header("Tus-Resumable", "1.0.0")
      .header("Upload-Offset", String(upload.uploadOffset))
      .header("Upload-Length", String(upload.uploadLength))
      .header("Upload-Metadata", upload.uploadMetadata)
      .header("Upload-Expires", upload.expiresAt.toUTCString())
      .header("Upload-State", upload.state);
    if (upload.state === "completed" && upload.videoID) {
      reply.header("Upload-Complete", "1").header("Video-ID", upload.videoID);
    }
    return reply.send();
  });

  app.patch<{ Params: { uploadID: string } }>("/api/v1/uploads/:uploadID", {
    bodyLimit: config.maximumUploadChunkBytes,
    config: { rateLimit: { max: 240, timeWindow: "1 minute" } }
  }, async (request, reply) => {
    requireTusVersion(request);
    if (request.headers["content-type"]?.split(";", 1)[0] !== "application/offset+octet-stream") {
      throw new HubFeatureError(415, "tus_content_type_invalid");
    }
    const owner = await uploadOwner(request, services, guards, true);
    const body = request.body as AsyncIterable<Uint8Array> | undefined;
    if (!body || !(Symbol.asyncIterator in Object(body))) throw new HubFeatureError(400, "tus_body_invalid");
    const result = await services.uploads.append({
      uploadID: uuid.parse(request.params.uploadID),
      owner,
      expectedOffset: parseUnsignedHeader(request.headers["upload-offset"], "tus_upload_offset_invalid"),
      body,
      ...(firstHeader(request.headers["upload-checksum"])
        ? { checksumHeader: firstHeader(request.headers["upload-checksum"])! }
        : {})
    });
    reply
      .header("Tus-Resumable", "1.0.0")
      .header("Upload-Offset", String(result.upload.uploadOffset));
    const completedVideoID = result.video?.videoID
      ?? (result.upload.state === "completed" ? result.upload.videoID : null);
    if (completedVideoID) {
      reply.header("Upload-Complete", "1").header("Video-ID", completedVideoID);
    }
    return reply.code(204).send();
  });

  app.delete<{ Params: { uploadID: string } }>("/api/v1/uploads/:uploadID", async (request, reply) => {
    requireTusVersion(request);
    const owner = await uploadOwner(request, services, guards, true);
    await services.uploads.terminate(uuid.parse(request.params.uploadID), owner);
    return reply.header("Tus-Resumable", "1.0.0").code(204).send();
  });

  app.get("/api/v1/videos", { preHandler: guards.requireAdmin }, async (request) => {
    const query = z.object({
      trash: z.enum(["true", "false"]).optional(),
      offset: z.coerce.number().int().nonnegative().default(0),
      limit: z.coerce.number().int().positive().max(100).default(24)
    }).parse(request.query);
    const trashOnly = query.trash === "true";
    const result = await services.videos.page(trashOnly, query.offset, query.limit);
    const page = result.videos.map((video) => ({
      ...safeVideo(video),
      posterURL: `/api/v1/videos/${video.videoID}/poster`
    }));
    return {
      videos: page,
      page: {
        offset: query.offset,
        limit: query.limit,
        total: result.total,
        hasMore: query.offset + page.length < result.total
      }
    };
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => {
    const video = await services.videos.get(uuid.parse(request.params.videoID), true);
    const assets = video.deletedAt ? null : await services.media.describeAuthorized(
      video,
      `/api/v1/videos/${video.videoID}`
    );
    return reply.header("ETag", video.etag).send({ ...safeVideo(video), transcript: video.transcript, chapters: video.chapters, assets });
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/revisions", {
    preHandler: guards.requireAdmin
  }, async (request) => {
    const query = z.object({
      offset: z.coerce.number().int().nonnegative().default(0),
      limit: z.coerce.number().int().positive().max(100).default(50)
    }).parse(request.query);
    const result = await services.videos.revisions(uuid.parse(request.params.videoID), query.offset, query.limit);
    return {
      revisions: result.revisions,
      page: {
        offset: query.offset,
        limit: query.limit,
        total: result.total,
        hasMore: query.offset + result.revisions.length < result.total
      }
    };
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/media", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => sendMediaAsset(
    request,
    reply,
    await services.media.open(uuid.parse(request.params.videoID), { kind: "video" })
  ));

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/export/video.mp4", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => {
    const videoID = uuid.parse(request.params.videoID);
    return sendMediaAsset(
      request,
      reply,
      await services.media.open(videoID, { kind: "video" }, true),
      { attachmentFileName: `displaypilot-${videoID}.mp4` }
    );
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/export/metadata.json", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => {
    const videoID = uuid.parse(request.params.videoID);
    const video = await services.videos.get(videoID, true);
    const shares = await services.shares.list(videoID);
    const payload = `${JSON.stringify({
      schemaVersion: 1,
      exportedAt: new Date().toISOString(),
      video: safeVideoDetail(video),
      shares
    }, null, 2)}\n`;
    return reply
      .header("Content-Type", "application/json; charset=utf-8")
      .header("Content-Disposition", `attachment; filename="displaypilot-${videoID}-metadata.json"`)
      .header("Content-Length", String(Buffer.byteLength(payload)))
      .send(payload);
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/poster", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => sendMediaAsset(
    request,
    reply,
    await services.media.open(uuid.parse(request.params.videoID), { kind: "poster" }, true)
  ));

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/chapters.vtt", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => sendMediaAsset(
    request,
    reply,
    await services.media.open(uuid.parse(request.params.videoID), { kind: "chapters" })
  ));

  app.get<{ Params: { videoID: string; language: string } }>("/api/v1/videos/:videoID/captions/:language", {
    preHandler: guards.requireAdmin
  }, async (request, reply) => sendMediaAsset(
    request,
    reply,
    await services.media.open(uuid.parse(request.params.videoID), {
      kind: "caption",
      language: z.string().min(2).max(35).parse(request.params.language)
    })
  ));

  app.patch<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/metadata", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    const video = await services.videos.updateMetadata(
      uuid.parse(request.params.videoID),
      firstHeader(request.headers["if-match"]),
      metadataPatchSchema.parse(request.body)
    );
    return reply.header("ETag", video.etag).send(safeVideoDetail(video));
  });

  app.put<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/transcript", {
    preHandler: guards.requireAdminWrite,
    bodyLimit: config.maximumDpvideoMetadataBytes
  }, async (request, reply) => {
    const body = z.strictObject({ segments: z.array(transcriptSegmentSchema).max(config.maximumTranscriptSegments) }).parse(request.body);
    const video = await services.videos.replaceTranscript(
      uuid.parse(request.params.videoID),
      firstHeader(request.headers["if-match"]),
      body.segments
    );
    return reply.header("ETag", video.etag).send(safeVideoDetail(video));
  });

  app.put<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/chapters", {
    preHandler: guards.requireAdminWrite,
    bodyLimit: config.maximumDpvideoMetadataBytes
  }, async (request, reply) => {
    const body = z.strictObject({ chapters: z.array(chapterSchema).max(config.maximumChapterMarkers) }).parse(request.body);
    const video = await services.videos.replaceChapters(
      uuid.parse(request.params.videoID),
      firstHeader(request.headers["if-match"]),
      body.chapters
    );
    return reply.header("ETag", video.etag).send(safeVideoDetail(video));
  });

  app.get("/api/v1/search", { preHandler: guards.requireAdmin }, async (request) => {
    const query = z.object({ q: z.string(), limit: z.coerce.number().int().positive().max(100).optional() }).parse(request.query);
    return { results: await services.videos.search(query.q, query.limit) };
  });

  app.delete<{ Params: { videoID: string } }>("/api/v1/videos/:videoID", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    const video = await services.videos.trash(
      uuid.parse(request.params.videoID),
      firstHeader(request.headers["if-match"])
    );
    return reply.header("ETag", video.etag).send(safeVideoDetail(video));
  });

  app.post<{ Params: { videoID: string } }>("/api/v1/trash/:videoID/restore", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    const video = await services.videos.restore(
      uuid.parse(request.params.videoID),
      firstHeader(request.headers["if-match"])
    );
    return reply.header("ETag", video.etag).send(safeVideoDetail(video));
  });

  app.delete<{ Params: { videoID: string } }>("/api/v1/trash/:videoID", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    const videoID = uuid.parse(request.params.videoID);
    const confirmation = permanentDeleteSchema.parse(request.body);
    await services.videos.permanentlyDelete(
      videoID,
      confirmation.confirmVideoID,
      firstHeader(request.headers["if-match"])
    );
    return reply.code(204).send();
  });

  app.post<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/shares", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    const videoID = uuid.parse(request.params.videoID);
    const input = shareSchema.parse(request.body);
    const result = await services.shares.create({
      videoID,
      ...(input.password ? { password: input.password } : {}),
      ...(input.expiresAt ? { expiresAt: new Date(input.expiresAt) } : {})
    });
    return reply.code(201).send({
      ...result,
      url: `/#/share/${result.shareToken}`
    });
  });

  app.get<{ Params: { videoID: string } }>("/api/v1/videos/:videoID/shares", {
    preHandler: guards.requireAdmin
  }, async (request) => ({ shares: await services.shares.list(uuid.parse(request.params.videoID)) }));

  app.delete<{ Params: { shareID: string } }>("/api/v1/shares/:shareID", {
    preHandler: guards.requireAdminWrite
  }, async (request, reply) => {
    await services.shares.revoke(uuid.parse(request.params.shareID));
    return reply.code(204).send();
  });

  app.post("/api/v1/public/shares/access", {
    config: { rateLimit: { max: 20, timeWindow: "1 minute", ban: 3 } }
  }, async (request, reply) => {
    const authorization = firstHeader(request.headers.authorization);
    if (!authorization?.startsWith("Share ")) throw new HubFeatureError(401, "share_invalid");
    const input = shareAccessSchema.parse(request.body ?? {});
    const result = await services.shares.createPlaybackGrant(
      authorization.slice("Share ".length),
      input.password
    );
    const { deepLinkBase: _deepLinkBase, ...publicAccess } = result.access;
    reply.setCookie(shareCookieName(result.access.shareID), result.rawGrant, {
      path: `/api/v1/public/shares/${result.access.shareID}`,
      secure: config.cookieSecure,
      httpOnly: true,
      sameSite: "strict",
      expires: result.expiresAt
    });
    return reply.send({
      ...publicAccess,
      assets: await services.media.describeAuthorized(
        result.video,
        `/api/v1/public/shares/${result.access.shareID}`
      )
    });
  });

  app.get<{ Params: { shareID: string } }>("/api/v1/public/shares/:shareID/media", async (request, reply) => {
    const shareID = uuid.parse(request.params.shareID);
    const access = await services.shares.authorizePlayback(request.cookies[shareCookieName(shareID)], shareID);
    return sendMediaAsset(request, reply, await services.media.openAuthorized(access.video, { kind: "video" }));
  });

  app.get<{ Params: { shareID: string } }>("/api/v1/public/shares/:shareID/poster", async (request, reply) => {
    const shareID = uuid.parse(request.params.shareID);
    const access = await services.shares.authorizePlayback(request.cookies[shareCookieName(shareID)], shareID);
    return sendMediaAsset(request, reply, await services.media.openAuthorized(access.video, { kind: "poster" }));
  });

  app.get<{ Params: { shareID: string } }>("/api/v1/public/shares/:shareID/chapters.vtt", async (request, reply) => {
    const shareID = uuid.parse(request.params.shareID);
    const access = await services.shares.authorizePlayback(request.cookies[shareCookieName(shareID)], shareID);
    return sendMediaAsset(request, reply, await services.media.openAuthorized(access.video, { kind: "chapters" }));
  });

  app.get<{ Params: { shareID: string; language: string } }>("/api/v1/public/shares/:shareID/captions/:language", async (request, reply) => {
    const shareID = uuid.parse(request.params.shareID);
    const access = await services.shares.authorizePlayback(request.cookies[shareCookieName(shareID)], shareID);
    return sendMediaAsset(request, reply, await services.media.openAuthorized(access.video, {
      kind: "caption",
      language: z.string().min(2).max(35).parse(request.params.language)
    }));
  });
}

async function uploadOwner(
  request: FastifyRequest,
  services: HubFeatureServices,
  guards: HubFeatureRouteGuards,
  write: boolean
): Promise<UploadOwner> {
  const authorization = firstHeader(request.headers.authorization);
  if (authorization) {
    const authentication = await services.pairing.authenticateAuthorization(authorization);
    return { kind: "device", id: authentication.device.id };
  }
  const session = write
    ? await guards.authenticateAdminWrite(request)
    : await guards.authenticateAdmin(request);
  if (!session) throw new HubFeatureError(401, "admin_session_required");
  return { kind: "admin", id: session.adminID };
}

function safeVideo<T extends VideoRecord>(video: T): Omit<T, "storageKey"> {
  const { storageKey: _storageKey, ...safe } = video;
  return safe;
}

function safeVideoDetail<T extends VideoDetail & { etag?: string }>(video: T): Omit<T, "storageKey"> {
  return safeVideo(video);
}

function shareCookieName(shareID: string): string {
  return `displaypilot_hub_share_${shareID.replaceAll("-", "")}`;
}

function tusCapabilities(reply: FastifyReply, config: HubConfig): FastifyReply {
  return reply
    .header("Tus-Resumable", "1.0.0")
    .header("Tus-Version", "1.0.0")
    .header("Tus-Extension", "creation,expiration,checksum,termination")
    .header("Tus-Checksum-Algorithm", "sha1,sha256")
    .header("Tus-Max-Size", String(config.maximumUploadBytes))
    .code(204)
    .send();
}

function requireTusVersion(request: FastifyRequest): void {
  if (firstHeader(request.headers["tus-resumable"]) !== "1.0.0") {
    throw new HubFeatureError(412, "tus_version_unsupported", { "Tus-Version": "1.0.0" });
  }
}

function parseUnsignedHeader(value: string | string[] | undefined, errorCode: string): number {
  const text = firstHeader(value);
  if (!text || !/^(?:0|[1-9][0-9]*)$/.test(text)) throw new HubFeatureError(400, errorCode);
  const parsed = Number(text);
  if (!Number.isSafeInteger(parsed)) throw new HubFeatureError(400, errorCode);
  return parsed;
}

function firstHeader(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}
