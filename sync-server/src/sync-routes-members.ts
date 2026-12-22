import type { FastifyInstance, FastifyReply } from "fastify";
import { audit, withTransaction } from "./database.js";
import { authenticateSyncDevice, lockActiveSyncActor } from "./sync-auth.js";
import { renameSyncDeviceSchema, revokeSyncDeviceSchema, syncEmptySchema } from "./sync-schemas.js";
import type { SyncRouteDependencies } from "./sync-routes-groups.js";

export function registerSyncMemberRoutes(app: FastifyInstance, dependencies: SyncRouteDependencies): void {
  const { config, database } = dependencies;

  app.post("/v1/sync/devices/list", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    syncEmptySchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "read");
      if (actor.status !== "authorized") return actor.status;
      const members = await client.query(
        `SELECT id, encrypted_alias, signing_public_key, agreement_public_key,
                last_seen_at, app_version
         FROM sync_devices WHERE group_id = $1 AND status = 'active'
         ORDER BY created_at ASC`,
        [device.groupID]
      );
      return { status: "listed" as const, members: members.rows, keyEpoch: actor.group.keyEpoch };
    });
    if (typeof outcome === "string") return sendActorFailure(reply, outcome);
    return reply.send({
      members: outcome.members.map((row) => ({
        id: row.id,
        encryptedAlias: row.encrypted_alias,
        signingPublicKeyDER: row.signing_public_key,
        agreementPublicKeyDER: row.agreement_public_key,
        lastSeenAt: row.last_seen_at,
        appVersion: row.app_version,
        isLocal: row.id === device.deviceID
      })),
      keyEpoch: outcome.keyEpoch
    });
  });

  app.post("/v1/sync/devices/rename", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = renameSyncDeviceSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      await client.query(
        "UPDATE sync_devices SET encrypted_alias = $1, last_seen_at = now() WHERE id = $2 AND group_id = $3",
        [input.encryptedAlias, device.deviceID, device.groupID]
      );
      return "renamed" as const;
    });
    if (outcome !== "renamed") return sendActorFailure(reply, outcome);
    return reply.send({ ok: true });
  });

  app.post("/v1/sync/devices/revoke", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = revokeSyncDeviceSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      if (input.deviceIdentifier === device.deviceID) return "self" as const;
      if (input.nextKeyEpoch !== actor.group.keyEpoch + 1) return "epoch" as const;
      const members = await client.query(
        "SELECT id FROM sync_devices WHERE group_id = $1 AND status = 'active' ORDER BY id FOR UPDATE",
        [device.groupID]
      );
      const identifiers = members.rows.map((row) => String(row.id));
      if (!identifiers.includes(device.deviceID)) return "device_revoked" as const;
      if (!identifiers.includes(input.deviceIdentifier)) return "device" as const;
      const remaining = identifiers.filter((identifier) => identifier !== input.deviceIdentifier).sort();
      const supplied = input.envelopes.map((entry) => entry.deviceIdentifier).sort();
      if (new Set(supplied).size !== supplied.length || remaining.join("|") !== supplied.join("|")) {
        return "envelopes" as const;
      }
      await client.query(
        "UPDATE sync_devices SET status = 'revoked', revoked_at = now() WHERE id = $1 AND group_id = $2",
        [input.deviceIdentifier, device.groupID]
      );
      for (const entry of input.envelopes) {
        await client.query(
          `INSERT INTO sync_key_envelopes(group_id, device_id, key_epoch, envelope)
           VALUES($1, $2, $3, $4)
           ON CONFLICT(group_id, device_id, key_epoch) DO UPDATE SET envelope = EXCLUDED.envelope`,
          [device.groupID, entry.deviceIdentifier, input.nextKeyEpoch, JSON.stringify(entry.envelope)]
        );
      }
      await client.query(
        `UPDATE sync_groups
         SET key_epoch = $1, recovery_credential_hash = $2, updated_at = now()
         WHERE id = $3`,
        [input.nextKeyEpoch, input.nextRecoveryCredentialHash, device.groupID]
      );
      await client.query(
        `DELETE FROM sync_key_envelopes WHERE group_id = $1 AND key_epoch < $2`,
        [device.groupID, input.nextKeyEpoch - 1]
      );
      await client.query(
        `DELETE FROM sync_pairing_sessions WHERE inviter_device_id = $1 AND status <> 'approved'`,
        [input.deviceIdentifier]
      );
      await audit(client, "sync.device_revoked", input.deviceIdentifier, {
        groupID: device.groupID,
        keyEpoch: input.nextKeyEpoch
      });
      return "revoked" as const;
    });
    if (outcome === "device_revoked") {
      return sendActorFailure(reply, outcome);
    }
    if (outcome === "self") return reply.code(400).send({ error: "cannot_revoke_local_device" });
    if (outcome === "epoch") return reply.code(409).send({ error: "key_epoch_conflict" });
    if (outcome === "device") return reply.code(404).send({ error: "sync_device_not_found" });
    if (outcome === "envelopes") return reply.code(400).send({ error: "key_envelopes_incomplete" });
    return reply.send({ ok: true });
  });

  app.post("/v1/sync/keys/current", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    syncEmptySchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "read");
      if (actor.status !== "authorized") return actor.status;
      const result = await client.query(
        `SELECT envelope FROM sync_key_envelopes
         WHERE group_id = $1 AND device_id = $2 AND key_epoch = $3`,
        [device.groupID, device.deviceID, actor.group.keyEpoch]
      );
      return {
        status: "current" as const,
        keyEpoch: actor.group.keyEpoch,
        envelope: result.rows[0]?.envelope ?? null
      };
    });
    if (typeof outcome === "string") return sendActorFailure(reply, outcome);
    return reply.send({ keyEpoch: outcome.keyEpoch, envelope: outcome.envelope });
  });
}

function sendActorFailure(reply: FastifyReply, failure: "device_revoked") {
  return reply.code(401).send({ error: failure });
}
