import { randomUUID } from "node:crypto";
import type { FastifyInstance, FastifyReply } from "fastify";
import { audit, withTransaction } from "./database.js";
import { requireRelayToken } from "./relay-token.js";
import { authenticateSyncDevice, lockActiveSyncActor, sha256 } from "./sync-auth.js";
import {
  pairingApprovalSchema,
  pairingJoinSchema,
  pairingLookupSchema,
  pairingSessionSchema,
  pairingStartSchema,
  pairingStatusSchema
} from "./sync-schemas.js";
import type { SyncRouteDependencies } from "./sync-routes-groups.js";

export const maximumLivePairingsPerGroup = 16;

export function registerSyncPairingRoutes(app: FastifyInstance, dependencies: SyncRouteDependencies): void {
  const { config, database } = dependencies;

  app.post("/v1/sync/pairing/start", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = pairingStartSchema.parse(request.body);
    const id = randomUUID();
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      await client.query(
        `DELETE FROM sync_pairing_sessions
         WHERE group_id = $1 AND status IN ('open', 'joined') AND expires_at <= now()`,
        [device.groupID]
      );
      const counts = (await client.query(
        `SELECT count(*)::integer AS group_count,
                count(*) FILTER (WHERE inviter_device_id = $2)::integer AS inviter_count
         FROM sync_pairing_sessions
         WHERE group_id = $1 AND status IN ('open', 'joined') AND expires_at > now()`,
        [device.groupID, device.deviceID]
      )).rows[0] as Record<string, unknown>;
      const violation = syncPairingLimitViolation(
        Number(counts.group_count),
        Number(counts.inviter_count)
      );
      if (violation) return violation;
      try {
        const inserted = await client.query(
          `INSERT INTO sync_pairing_sessions(id, group_id, inviter_device_id, secret_hash, expires_at)
           VALUES($1, $2, $3, $4, now() + ($5::integer * interval '1 second'))
           RETURNING expires_at`,
          [id, device.groupID, device.deviceID, input.pairingSecretHash, config.SYNC_PAIRING_TTL_SECONDS]
        );
        return { status: "started" as const, expiresAt: inserted.rows[0]!.expires_at };
      } catch (error) {
        if (isUniqueViolation(error)) return "pairing_inviter_limit" as const;
        throw error;
      }
    });
    if (outcome === "device_revoked") {
      return sendActorFailure(reply, outcome);
    }
    if (outcome === "pairing_inviter_limit") {
      return reply.code(409).send({ error: "pairing_already_active" });
    }
    if (outcome === "pairing_group_limit") {
      return reply.code(429).send({ error: "pairing_capacity_reached" });
    }
    return reply.code(201).send({ sessionIdentifier: id, expiresAt: outcome.expiresAt });
  });

  app.post("/v1/sync/pairing/lookup", async (request, reply) => {
    const input = pairingLookupSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const result = await client.query(
        `SELECT p.*, d.agreement_public_key, g.key_epoch
         FROM sync_pairing_sessions p
         JOIN sync_devices d ON d.id = p.inviter_device_id AND d.status = 'active'
         JOIN sync_groups g ON g.id = p.group_id
         WHERE p.id = $1
         FOR SHARE OF p, d, g`,
        [input.sessionIdentifier]
      );
      const session = result.rows[0] as Record<string, unknown> | undefined;
      if (!session) return "missing" as const;
      if (new Date(String(session.expires_at)).getTime() <= Date.now()) return "expired" as const;
      if (session.status !== "open") return "used" as const;
      if (String(session.secret_hash) !== sha256(input.pairingSecret)) return "invalid" as const;
      return { status: "found" as const, session };
    });
    if (outcome === "missing") return reply.code(404).send({ error: "pairing_not_found" });
    if (outcome === "expired") return expired(reply);
    if (outcome === "used") return reply.code(409).send({ error: "pairing_used" });
    if (outcome === "invalid") return reply.code(401).send({ error: "pairing_secret_invalid" });
    const session = outcome.session;
    return reply.send({
      groupIdentifier: session.group_id,
      inviterAgreementPublicKeyDER: session.agreement_public_key,
      keyEpoch: Number(session.key_epoch),
      expiresAt: session.expires_at
    });
  });

  app.post("/v1/sync/pairing/join", { onRequest: requireRelayToken(config) }, async (request, reply) => {
    const input = pairingJoinSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const location = await client.query(
        "SELECT group_id FROM sync_pairing_sessions WHERE id = $1",
        [input.sessionIdentifier]
      );
      if (!location.rows[0]) return "missing" as const;
      const groupResult = await client.query(
        "SELECT 1 FROM sync_groups WHERE id = $1 FOR SHARE",
        [location.rows[0].group_id]
      );
      if (!groupResult.rows[0]) return "missing" as const;
      const result = await client.query(
        "SELECT * FROM sync_pairing_sessions WHERE id = $1 AND group_id = $2 FOR UPDATE",
        [input.sessionIdentifier, location.rows[0].group_id]
      );
      const session = result.rows[0] as Record<string, unknown> | undefined;
      if (!session) return "missing" as const;
      if (new Date(String(session.expires_at)).getTime() <= Date.now()) return "expired" as const;
      if (session.status !== "open") return "used" as const;
      if (String(session.secret_hash) !== sha256(input.pairingSecret)) return "invalid" as const;
      await client.query(
        `UPDATE sync_pairing_sessions SET
           status = 'joined', join_receipt_hash = $2, proposed_device_id = $3,
           proposed_credential_hash = $4, signing_public_key = $5, agreement_public_key = $6,
           encrypted_alias = $7, proof = $8, safety_fingerprint = $9, app_version = $10, joined_at = now()
         WHERE id = $1`,
        [input.sessionIdentifier, input.joinReceiptHash, input.proposedDeviceIdentifier,
          input.proposedDeviceCredentialHash, input.signingPublicKeyDER, input.agreementPublicKeyDER,
          input.encryptedAlias, input.proof, input.safetyFingerprint, input.appVersion]
      );
      return "joined" as const;
    });
    if (outcome === "missing") return reply.code(404).send({ error: "pairing_not_found" });
    if (outcome === "expired") return expired(reply);
    if (outcome === "used") return reply.code(409).send({ error: "pairing_used" });
    if (outcome === "invalid") return reply.code(401).send({ error: "pairing_secret_invalid" });
    return reply.code(201).send({ ok: true });
  });

  app.post("/v1/sync/pairing/poll", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = pairingSessionSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "read");
      if (actor.status !== "authorized") return actor.status;
      const result = await client.query(
        `SELECT * FROM sync_pairing_sessions
         WHERE id = $1 AND group_id = $2 AND inviter_device_id = $3`,
        [input.sessionIdentifier, device.groupID, device.deviceID]
      );
      return { status: "polled" as const, session: result.rows[0] as Record<string, unknown> | undefined };
    });
    if (typeof outcome === "string") return sendActorFailure(reply, outcome);
    const session = outcome.session;
    if (!session) return reply.code(404).send({ error: "pairing_not_found" });
    if (new Date(String(session.expires_at)).getTime() <= Date.now()) return expired(reply);
    return reply.send({
      request: session.status === "joined" ? pairingRequest(session) : null,
      expiresAt: session.expires_at
    });
  });

  app.post("/v1/sync/pairing/approve", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = pairingApprovalSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      const result = await client.query(
        `SELECT p.* FROM sync_pairing_sessions p
         WHERE p.id = $1 AND p.group_id = $2 AND p.inviter_device_id = $3 FOR UPDATE OF p`,
        [input.sessionIdentifier, device.groupID, device.deviceID]
      );
      const session = result.rows[0] as Record<string, unknown> | undefined;
      if (!session) return "missing" as const;
      if (new Date(String(session.expires_at)).getTime() <= Date.now()) return "expired" as const;
      if (session.status !== "joined" || session.proposed_device_id !== input.proposedDeviceIdentifier) {
        return "used" as const;
      }
      try {
        await client.query(
          `INSERT INTO sync_devices(
             id, group_id, credential_hash, signing_public_key, agreement_public_key,
             encrypted_alias, app_version
          ) VALUES($1, $2, $3, $4, $5, $6, $7)`,
          [session.proposed_device_id, session.group_id, session.proposed_credential_hash,
            session.signing_public_key, session.agreement_public_key, input.encryptedAlias, session.app_version]
        );
      } catch (error) {
        if (isUniqueViolation(error)) return "used" as const;
        throw error;
      }
      await client.query(
        `INSERT INTO sync_key_envelopes(group_id, device_id, key_epoch, envelope)
         VALUES($1, $2, $3, $4)`,
        [session.group_id, session.proposed_device_id, actor.group.keyEpoch, JSON.stringify(input.keyEnvelope)]
      );
      await client.query(
        "UPDATE sync_pairing_sessions SET status = 'approved', key_envelope = $2, approved_at = now() WHERE id = $1",
        [input.sessionIdentifier, JSON.stringify(input.keyEnvelope)]
      );
      await audit(client, "sync.device_paired", String(session.proposed_device_id), { groupID: device.groupID });
      return "approved" as const;
    });
    if (outcome === "device_revoked") {
      return sendActorFailure(reply, outcome);
    }
    if (outcome === "missing") return reply.code(404).send({ error: "pairing_not_found" });
    if (outcome === "expired") return expired(reply);
    if (outcome === "used") return reply.code(409).send({ error: "pairing_used" });
    return reply.send({ ok: true });
  });

  app.post("/v1/sync/pairing/status", async (request, reply) => {
    const input = pairingStatusSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const result = await client.query(
        `SELECT p.*, g.key_epoch AS current_key_epoch,
                e.envelope AS current_key_envelope
         FROM sync_pairing_sessions p
         JOIN sync_groups g ON g.id = p.group_id
         LEFT JOIN sync_key_envelopes e
           ON e.group_id = p.group_id AND e.device_id = p.proposed_device_id AND e.key_epoch = g.key_epoch
         WHERE p.id = $1
         FOR SHARE OF p, g`,
        [input.sessionIdentifier]
      );
      const session = result.rows[0] as Record<string, unknown> | undefined;
      if (!session) return "missing" as const;
      if (new Date(String(session.expires_at)).getTime() <= Date.now()) return "expired" as const;
      if (!session.join_receipt_hash || String(session.join_receipt_hash) !== sha256(input.joinReceipt)) {
        return "invalid" as const;
      }
      if (session.status !== "approved") return "pending" as const;
      return { status: "approved" as const, session };
    });
    if (outcome === "missing") return reply.code(404).send({ error: "pairing_not_found" });
    if (outcome === "expired") return expired(reply);
    if (outcome === "invalid") return reply.code(401).send({ error: "pairing_receipt_invalid" });
    if (outcome === "pending") return reply.send({ status: "pending" });
    const session = outcome.session;
    return reply.send({
      status: "approved",
      groupIdentifier: session.group_id,
      keyEpoch: Number(session.current_key_epoch),
      keyEnvelope: session.current_key_envelope ?? session.key_envelope
    });
  });
}

export function syncPairingLimitViolation(
  groupLiveCount: number,
  inviterLiveCount: number
): "pairing_group_limit" | "pairing_inviter_limit" | null {
  if (inviterLiveCount >= 1) return "pairing_inviter_limit";
  if (groupLiveCount >= maximumLivePairingsPerGroup) return "pairing_group_limit";
  return null;
}

function pairingRequest(row: Record<string, unknown>) {
  return {
    sessionIdentifier: row.id,
    proposedDeviceIdentifier: row.proposed_device_id,
    signingPublicKeyDER: row.signing_public_key,
    agreementPublicKeyDER: row.agreement_public_key,
    encryptedAlias: row.encrypted_alias,
    proof: row.proof,
    safetyFingerprint: row.safety_fingerprint
  };
}

function expired(reply: FastifyReply) {
  return reply.code(410).send({ error: "pairing_expired" });
}

function sendActorFailure(reply: FastifyReply, failure: "device_revoked") {
  return reply.code(401).send({ error: failure });
}

function isUniqueViolation(error: unknown): boolean {
  return typeof error === "object" && error !== null && (error as { code?: string }).code === "23505";
}
