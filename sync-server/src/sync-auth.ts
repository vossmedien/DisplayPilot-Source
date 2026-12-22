import { createHash, createPublicKey, timingSafeEqual, verify } from "node:crypto";
import type { FastifyReply, FastifyRequest } from "fastify";
import type { Database } from "./database.js";

export interface SyncDeviceContext {
  deviceID: string;
  groupID: string;
  groupIncarnationID: string;
  signingPublicKey: string;
}

declare module "fastify" {
  interface FastifyRequest {
    syncDeviceContext?: SyncDeviceContext;
  }
}

export type SyncQueryable = Pick<Database, "query">;

export type SyncActorLockMode = "read" | "write";

export interface LockedSyncGroupContext {
  groupID: string;
  incarnationID: string;
  keyEpoch: number;
  nextRevision: number;
  quotaBytes: number;
  usedBytes: number;
}

export type SyncActorRevalidation =
  | { status: "authorized"; group: LockedSyncGroupContext }
  | { status: "device_revoked" };

export async function authenticateSyncDevice(
  request: FastifyRequest,
  reply: FastifyReply,
  database: Database
): Promise<SyncDeviceContext | null> {
  const device = request.syncDeviceContext
    ?? await preAuthenticateSyncDevice(request, reply, database);
  if (!device) return null;
  const timestamp = String(request.headers["x-displaypilot-timestamp"] ?? "");
  const nonce = String(request.headers["x-displaypilot-nonce"] ?? "");
  const signature = String(request.headers["x-displaypilot-signature"] ?? "");
  if (!/^\d{10}$/.test(timestamp) || !isCanonicalUUID(nonce) || signature.length > 256) {
    return reject(reply, 401, "request_signature_invalid");
  }
  if (Math.abs(Date.now() / 1_000 - Number(timestamp)) > 300) {
    return reject(reply, 401, "request_timestamp_invalid");
  }
  const rawBody = request.rawBody ?? Buffer.alloc(0);
  const pathname = new URL(request.url, "http://displaypilot.invalid").pathname;
  const canonical = Buffer.from([
    request.method,
    pathname,
    timestamp,
    nonce.toLowerCase(),
    createHash("sha256").update(rawBody).digest("hex")
  ].join("\n"));
  try {
    const key = createPublicKey({
      key: Buffer.from(device.signingPublicKey, "base64"),
      format: "der",
      type: "spki"
    });
    if (!verify("sha256", canonical, key, Buffer.from(signature, "base64url"))) {
      return reject(reply, 401, "request_signature_invalid");
    }
  } catch {
    return reject(reply, 401, "request_signature_invalid");
  }
  try {
    await database.query(
      `INSERT INTO sync_request_nonces(device_id, nonce) VALUES($1, $2)`,
      [device.deviceID, nonce.toLowerCase()]
    );
  } catch (error) {
    if (isUniqueViolation(error)) return reject(reply, 409, "request_replayed");
    throw error;
  }
  const updated = await database.query(
    `UPDATE sync_devices d SET last_seen_at = now()
     FROM sync_groups g
     WHERE d.id = $1 AND d.status = 'active' AND g.id = d.group_id AND g.incarnation_id = $2`,
    [device.deviceID, device.groupIncarnationID]
  );
  if (updated.rowCount !== 1) return reject(reply, 401, "device_revoked");
  await database.query(
    `DELETE FROM sync_request_nonces
     WHERE device_id = $1 AND observed_at < now() - interval '10 minutes'`,
    [device.deviceID]
  );
  return device;
}

export async function preAuthenticateSyncDevice(
  request: FastifyRequest,
  reply: FastifyReply,
  database: Database
): Promise<SyncDeviceContext | null> {
  const authorization = request.headers.authorization ?? "";
  const match = /^Device ([0-9a-f-]{36})\.([A-Za-z0-9_-]{32,128})$/i.exec(authorization);
  if (!match) return reject(reply, 401, "device_auth_required");
  const deviceID = match[1]!.toLowerCase();
  if (!isCanonicalUUID(deviceID)) return reject(reply, 401, "device_auth_required");
  const credentialHash = sha256(match[2]!);
  const result = await database.query(
    `SELECT d.id, d.group_id, d.credential_hash, d.signing_public_key, d.status, g.incarnation_id
     FROM sync_devices d JOIN sync_groups g ON g.id = d.group_id WHERE d.id = $1`,
    [deviceID]
  );
  const device = result.rows[0] as Record<string, unknown> | undefined;
  if (!device || device.status !== "active" || !secureEqual(String(device.credential_hash), credentialHash)) {
    return reject(reply, 401, "device_revoked");
  }
  return {
    deviceID,
    groupID: String(device.group_id),
    groupIncarnationID: String(device.incarnation_id),
    signingPublicKey: String(device.signing_public_key)
  };
}

// The credential and signature checks above establish cryptographic identity, but
// authorization can change before a route reaches its database operation. Every
// protected route must call this helper inside its transaction. The group is
// always locked before the actor so revoke/delete and ordinary requests have one
// consistent linearization order.
export async function lockActiveSyncActor(
  database: SyncQueryable,
  actor: SyncDeviceContext,
  mode: SyncActorLockMode
): Promise<SyncActorRevalidation> {
  const groupLock = mode === "write" ? "FOR UPDATE" : "FOR KEY SHARE";
  const actorLock = mode === "write" ? "FOR UPDATE" : "FOR SHARE";
  const groupResult = await database.query(
    `SELECT id, incarnation_id, key_epoch, next_revision, quota_bytes, used_bytes
     FROM sync_groups
     WHERE id = $1 AND incarnation_id = $2
     ${groupLock}`,
    [actor.groupID, actor.groupIncarnationID]
  );
  const group = groupResult.rows[0] as Record<string, unknown> | undefined;
  if (!group) return { status: "device_revoked" };

  const deviceResult = await database.query(
    `SELECT status, signing_public_key
     FROM sync_devices
     WHERE id = $1 AND group_id = $2
     ${actorLock}`,
    [actor.deviceID, actor.groupID]
  );
  const device = deviceResult.rows[0] as Record<string, unknown> | undefined;
  if (!device || device.status !== "active"
      || String(device.signing_public_key) !== actor.signingPublicKey) {
    return { status: "device_revoked" };
  }
  return {
    status: "authorized",
    group: {
      groupID: String(group.id),
      incarnationID: String(group.incarnation_id),
      keyEpoch: Number(group.key_epoch),
      nextRevision: Number(group.next_revision),
      quotaBytes: Number(group.quota_bytes),
      usedBytes: Number(group.used_bytes)
    }
  };
}

export function isCanonicalUUID(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

export function sha256(value: string | Buffer): string {
  return createHash("sha256").update(value).digest("hex");
}

export function secureEqual(first: string, second: string): boolean {
  const a = Buffer.from(first);
  const b = Buffer.from(second);
  return a.length === b.length && timingSafeEqual(a, b);
}

async function reject(reply: FastifyReply, status: number, error: string): Promise<null> {
  await reply.code(status).send({ error });
  return null;
}

function isUniqueViolation(error: unknown): boolean {
  return typeof error === "object" && error !== null && (error as { code?: string }).code === "23505";
}
