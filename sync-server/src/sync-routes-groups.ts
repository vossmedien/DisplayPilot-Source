import { randomUUID } from "node:crypto";
import type { FastifyInstance, FastifyReply } from "fastify";
import type { AppConfig } from "./config.js";
import { audit, type Database, withTransaction } from "./database.js";
import { requireRelayToken } from "./relay-token.js";
import { authenticateSyncDevice, lockActiveSyncActor, secureEqual, sha256 } from "./sync-auth.js";
import { createGroupSchema, recoveryJoinSchema, syncEmptySchema } from "./sync-schemas.js";
import type { SyncBlobStore } from "./sync-storage.js";
import { privacySafeErrorType } from "./privacy-logging.js";

export interface SyncRouteDependencies {
  config: AppConfig;
  database: Database;
  blobs: SyncBlobStore;
}

export function registerSyncGroupRoutes(app: FastifyInstance, dependencies: SyncRouteDependencies): void {
  const { config, database, blobs } = dependencies;
  const relayToken = { onRequest: requireRelayToken(config) };

  app.post("/v1/sync/bootstrap/check", relayToken, async (request, reply) => {
    syncEmptySchema.parse(request.body);
    return reply.send({ ok: true });
  });

  app.post("/v1/sync/groups/create", relayToken, async (request, reply) => {
    const input = createGroupSchema.parse(request.body);
    const incarnationID = randomUUID();
    try {
      await withTransaction(database, async (client) => {
        await client.query(
          `INSERT INTO sync_groups(
             id, incarnation_id, recovery_credential_hash, key_epoch, next_revision, quota_bytes
           ) VALUES($1, $2, $3, 1, 1, $4)`,
          [input.groupIdentifier, incarnationID, input.recoveryCredentialHash, config.SYNC_GROUP_QUOTA_BYTES]
        );
        await client.query(
          `INSERT INTO sync_devices(
             id, group_id, credential_hash, signing_public_key, agreement_public_key,
             encrypted_alias, app_version
           ) VALUES($1, $2, $3, $4, $5, $6, $7)`,
          [input.deviceIdentifier, input.groupIdentifier, input.deviceCredentialHash,
            input.signingPublicKeyDER, input.agreementPublicKeyDER, input.encryptedAlias, input.appVersion]
        );
        await audit(client, "sync.group_created", input.groupIdentifier);
      });
    } catch (error) {
      if (isUniqueViolation(error)) return reply.code(409).send({ error: "sync_group_exists" });
      throw error;
    }
    return reply.code(201).send({ groupIdentifier: input.groupIdentifier, keyEpoch: 1 });
  });

  app.post("/v1/sync/groups/recover", relayToken, async (request, reply) => {
    const input = recoveryJoinSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const result = await client.query(
        "SELECT recovery_credential_hash, key_epoch FROM sync_groups WHERE id = $1 FOR UPDATE",
        [input.groupIdentifier]
      );
      const group = result.rows[0] as Record<string, unknown> | undefined;
      if (!group || !secureEqual(String(group.recovery_credential_hash), sha256(input.recoveryCredential))) {
        return "invalid" as const;
      }
      if (Number(group.key_epoch) !== input.keyEpoch) return "stale" as const;
      try {
        await client.query(
          `INSERT INTO sync_devices(
             id, group_id, credential_hash, signing_public_key, agreement_public_key,
             encrypted_alias, app_version
           ) VALUES($1, $2, $3, $4, $5, $6, $7)`,
          [input.deviceIdentifier, input.groupIdentifier, input.deviceCredentialHash,
            input.signingPublicKeyDER, input.agreementPublicKeyDER, input.encryptedAlias, input.appVersion]
        );
      } catch (error) {
        if (isUniqueViolation(error)) return "exists" as const;
        throw error;
      }
      await audit(client, "sync.device_recovered", input.deviceIdentifier, { groupID: input.groupIdentifier });
      return "created" as const;
    });
    if (outcome === "invalid") return reply.code(403).send({ error: "recovery_invalid" });
    if (outcome === "stale") return reply.code(409).send({ error: "key_epoch_stale" });
    if (outcome === "exists") return reply.code(409).send({ error: "sync_device_exists" });
    return reply.code(201).send({ groupIdentifier: input.groupIdentifier, keyEpoch: input.keyEpoch });
  });

  app.post("/v1/sync/groups/leave", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    syncEmptySchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      await client.query(
        "UPDATE sync_devices SET status = 'revoked', revoked_at = now() WHERE id = $1 AND group_id = $2",
        [device.deviceID, device.groupID]
      );
      await client.query(
        "DELETE FROM sync_pairing_sessions WHERE inviter_device_id = $1 AND status <> 'approved'",
        [device.deviceID]
      );
      await audit(client, "sync.device_left", device.deviceID, { groupID: device.groupID });
      return "left" as const;
    });
    if (outcome !== "left") return sendActorFailure(reply, outcome);
    return reply.send({ ok: true });
  });

  app.post("/v1/sync/groups/delete", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    syncEmptySchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      await audit(client, "sync.group_deleted", device.groupID, { deviceID: device.deviceID });
      const deleted = await client.query(
        "DELETE FROM sync_groups WHERE id = $1 AND incarnation_id = $2 RETURNING incarnation_id",
        [device.groupID, actor.group.incarnationID]
      );
      if (!deleted.rows[0]) return "device_revoked" as const;
      return { status: "deleted" as const, incarnationID: String(deleted.rows[0].incarnation_id) };
    });
    if (typeof outcome === "string") return sendActorFailure(reply, outcome);
    try {
      await blobs.deleteGroup(outcome.incarnationID);
    } catch (error) {
      app.log.error({
        errorType: privacySafeErrorType(error),
        groupID: device.groupID,
        incarnationID: outcome.incarnationID
      },
        "deleted sync group left encrypted blob cleanup pending");
    }
    return reply.send({ ok: true });
  });
}

function sendActorFailure(reply: FastifyReply, failure: "device_revoked") {
  return reply.code(401).send({ error: failure });
}

function isUniqueViolation(error: unknown): boolean {
  return typeof error === "object" && error !== null && (error as { code?: string }).code === "23505";
}
