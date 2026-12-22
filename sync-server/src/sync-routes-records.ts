import { createHash } from "node:crypto";
import type { FastifyInstance, FastifyReply } from "fastify";
import { audit, withTransaction } from "./database.js";
import {
  authenticateSyncDevice,
  lockActiveSyncActor,
  preAuthenticateSyncDevice,
  sha256
} from "./sync-auth.js";
import {
  decodePayload,
  isIncomingNewer,
  signedModifiedAtMilliseconds,
  verifyRelayRecord,
  wireRecord
} from "./sync-record-codec.js";
import {
  acknowledgeSyncRecordsSchema,
  pullSyncRecordsSchema,
  pushSyncRecordsSchema,
  type RelayRecordInput,
  type SyncRecordChannel
} from "./sync-schemas.js";
import type { SyncRouteDependencies } from "./sync-routes-groups.js";

const inlinePayloadLimit = 700 * 1_024;

export function registerSyncRecordRoutes(app: FastifyInstance, dependencies: SyncRouteDependencies): void {
  const { config, database, blobs } = dependencies;

  app.post("/v1/sync/records/push", {
    bodyLimit: config.SYNC_REQUEST_MAX_BYTES,
    onRequest: async (request, reply) => {
      const device = await preAuthenticateSyncDevice(request, reply, database);
      if (!device) return reply;
      request.syncDeviceContext = device;
    }
  }, async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = pushSyncRecordsSchema.parse(request.body);
    const decoded = input.records.map((record) => ({ record, payload: decodePayload(record) }));
    const totalBytes = decoded.reduce((sum, value) => sum + value.payload.length, 0);
    if (totalBytes > config.SYNC_REQUEST_MAX_BYTES || decoded.some((value) => value.payload.length > config.SYNC_MAX_RECORD_BYTES)) {
      return reply.code(413).send({ error: "sync_payload_too_large" });
    }
    if (decoded.some(({ record }) => !verifyRelayRecord(record, device.deviceID, device.signingPublicKey))) {
      return reply.code(401).send({ error: "record_signature_invalid" });
    }
    const requestHash = sha256(request.rawBody ?? Buffer.alloc(0));
    const newBlobKeys: string[] = [];
    const oldBlobKeys: string[] = [];
    let committed = false;
    try {
      const outcome = await withTransaction(database, async (client) => {
        const actor = await lockActiveSyncActor(client, device, "write");
        if (actor.status !== "authorized") return actor.status;
        const group = actor.group;
        await client.query(
          `DELETE FROM sync_idempotency_keys
           WHERE device_id = $1 AND created_at < now() - ($2::integer * interval '1 hour')`,
          [device.deviceID, config.SYNC_IDEMPOTENCY_TTL_HOURS]
        );
        const idempotent = await client.query(
          "SELECT request_hash, response FROM sync_idempotency_keys WHERE device_id = $1 AND idempotency_key = $2",
          [device.deviceID, input.idempotencyKey]
        );
        if (idempotent.rows[0]) {
          if (idempotent.rows[0].request_hash !== requestHash) throw new SyncRouteError(409, "idempotency_conflict");
          return idempotent.rows[0].response as { results: Array<{ recordName: string; revision: number }> };
        }
        const idempotencyCount = Number((await client.query(
          "SELECT count(*)::bigint AS count FROM sync_idempotency_keys WHERE device_id = $1",
          [device.deviceID]
        )).rows[0]?.count ?? 0);
        const idempotencyLimit = syncResourceLimitViolation({
          recordCount: 0,
          newRecordCount: 0,
          maximumRecords: config.SYNC_MAX_RECORDS,
          idempotencyCount,
          maximumIdempotencyKeys: config.SYNC_MAX_IDEMPOTENCY_KEYS
        });
        if (idempotencyLimit) throw new SyncRouteError(507, idempotencyLimit);
        if (decoded.some(({ record }) => record.record.keyEpoch !== group.keyEpoch)) {
          throw new SyncRouteError(409, "key_epoch_conflict");
        }
        const existingResult = await client.query(
          `SELECT record_name, logical_clock, modified_at_ms, origin_device_tag,
                  payload_size, blob_key, revision
           FROM sync_records WHERE group_id = $1 AND record_name = ANY($2::text[]) FOR UPDATE`,
          [device.groupID, decoded.map(({ record }) => record.record.recordName)]
        );
        const existing = new Map(existingResult.rows.map((row) => [String(row.record_name), row as Record<string, unknown>]));
        const recordCount = Number((await client.query(
          "SELECT count(*)::bigint AS count FROM sync_records WHERE group_id = $1",
          [device.groupID]
        )).rows[0]?.count ?? 0);
        const newRecordCount = decoded.reduce(
          (count, { record }) => count + (existing.has(record.record.recordName) ? 0 : 1),
          0
        );
        const recordLimit = syncResourceLimitViolation({
          recordCount,
          newRecordCount,
          maximumRecords: config.SYNC_MAX_RECORDS,
          idempotencyCount: 0,
          maximumIdempotencyKeys: config.SYNC_MAX_IDEMPOTENCY_KEYS
        });
        if (recordLimit) throw new SyncRouteError(507, recordLimit);
        const replacements = decoded.filter(({ record }) => {
          const current = existing.get(record.record.recordName);
          return !current || isIncomingNewer(record, current);
        });
        const delta = replacements.reduce((sum, value) => {
          const previous = existing.get(value.record.record.recordName);
          return sum + value.payload.length - Number(previous?.payload_size ?? 0);
        }, 0);
        const nextUsed = group.usedBytes + delta;
        if (nextUsed > group.quotaBytes) throw new SyncRouteError(507, "sync_quota_exceeded");
        const revisions = new Map<string, number>();
        for (const current of existing.values()) revisions.set(String(current.record_name), Number(current.revision));
        const allocation = reserveSyncRevisions(group.nextRevision, replacements.length);
        for (const [index, { record, payload }] of replacements.entries()) {
          const blobKey = payload.length > inlinePayloadLimit ? await blobs.put(group.incarnationID, payload) : null;
          if (blobKey) newBlobKeys.push(blobKey);
          const previous = existing.get(record.record.recordName);
          if (previous?.blob_key) oldBlobKeys.push(String(previous.blob_key));
          const revision = allocation.revisions[index]!;
          const saved = await client.query(
            `INSERT INTO sync_records(
               group_id, record_name, entity_kind, record_channel, schema_version, modified_at_ms, logical_clock,
               origin_device_tag, is_deleted, key_epoch, record_signature, signer_device_id,
               encrypted_payload, blob_key, payload_size, payload_sha256, revision
             ) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)
             ON CONFLICT(group_id, record_name) DO UPDATE SET
               entity_kind=EXCLUDED.entity_kind, record_channel=EXCLUDED.record_channel,
               schema_version=EXCLUDED.schema_version,
               modified_at_ms=EXCLUDED.modified_at_ms, logical_clock=EXCLUDED.logical_clock,
               origin_device_tag=EXCLUDED.origin_device_tag, is_deleted=EXCLUDED.is_deleted,
               key_epoch=EXCLUDED.key_epoch, record_signature=EXCLUDED.record_signature,
               signer_device_id=EXCLUDED.signer_device_id, encrypted_payload=EXCLUDED.encrypted_payload,
               blob_key=EXCLUDED.blob_key, payload_size=EXCLUDED.payload_size,
               payload_sha256=EXCLUDED.payload_sha256, revision=EXCLUDED.revision, updated_at=now()
             RETURNING revision`,
            [device.groupID, record.record.recordName, record.record.entityKind,
              syncRecordChannelForEntityKind(record.record.entityKind), record.record.version,
              signedModifiedAtMilliseconds(record.record.modifiedAt), record.record.logicalClock,
              record.record.originDeviceTag, record.record.isDeleted, record.record.keyEpoch,
              record.record.recordSignature, device.deviceID, blobKey ? null : payload, blobKey,
              payload.length, createHash("sha256").update(payload).digest("hex"), revision]
          );
          revisions.set(record.record.recordName, Number(saved.rows[0]!.revision));
        }
        await client.query(
          `UPDATE sync_groups SET used_bytes = $1, next_revision = $2, updated_at = now()
           WHERE id = $3 AND incarnation_id = $4`,
          [nextUsed, allocation.nextRevision, device.groupID, group.incarnationID]
        );
        const response = {
          results: input.records.map((record) => ({
            recordName: record.record.recordName,
            revision: revisions.get(record.record.recordName)!
          }))
        };
        await client.query(
          `INSERT INTO sync_idempotency_keys(device_id, idempotency_key, request_hash, response)
           VALUES($1, $2, $3, $4)`,
          [device.deviceID, input.idempotencyKey, requestHash, JSON.stringify(response)]
        );
        await audit(client, "sync.records_pushed", device.groupID, {
          deviceID: device.deviceID,
          received: input.records.length,
          replaced: replacements.length
        });
        return response;
      });
      committed = true;
      if (typeof outcome === "string") return sendActorFailure(reply, outcome);
      await Promise.allSettled(oldBlobKeys.map((key) => blobs.delete(key)));
      return reply.send(outcome);
    } catch (error) {
      if (!committed) await Promise.allSettled(newBlobKeys.map((key) => blobs.delete(key)));
      if (error instanceof SyncRouteError) return reply.code(error.status).send({ error: error.code });
      throw error;
    }
  });

  app.post("/v1/sync/records/pull", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = pullSyncRecordsSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "read");
      if (actor.status !== "authorized") return actor.status;
      const result = await client.query(
        `SELECT r.*, d.signing_public_key
         FROM sync_records r JOIN sync_devices d ON d.id = r.signer_device_id
         WHERE r.group_id = $1 AND r.revision > $2 AND r.record_channel = $3
         ORDER BY r.revision ASC LIMIT $4`,
        [device.groupID, input.cursor, input.channel, input.limit + 1]
      );
      const rows: Record<string, unknown>[] = [];
      let estimatedBytes = 0;
      for (const row of result.rows) {
        const estimate = Math.ceil(Number(row.payload_size) * 4 / 3) + 2_048;
        if (rows.length > 0 && estimatedBytes + estimate > config.SYNC_REQUEST_MAX_BYTES - 1_048_576) break;
        rows.push(row as Record<string, unknown>);
        estimatedBytes += estimate;
        if (rows.length === input.limit) break;
      }
      const records = [];
      for (const row of rows) {
        const payload = row.encrypted_payload
          ? Buffer.from(row.encrypted_payload as Buffer)
          : await blobs.get(String(row.blob_key));
        if (createHash("sha256").update(payload).digest("hex") !== row.payload_sha256) {
          throw new Error("sync blob integrity mismatch");
        }
        records.push(wireRecord(row, payload));
      }
      const cursor = rows.length > 0 ? Number(rows[rows.length - 1]!.revision) : input.cursor;
      const finalAvailable = Number(result.rows[result.rows.length - 1]?.revision ?? cursor);
      return { status: "pulled" as const, records, cursor, hasMore: finalAvailable > cursor };
    });
    if (typeof outcome === "string") return sendActorFailure(reply, outcome);
    return reply.send({ records: outcome.records, cursor: outcome.cursor, hasMore: outcome.hasMore });
  });

  app.post("/v1/sync/records/acknowledge", async (request, reply) => {
    const device = await authenticateSyncDevice(request, reply, database);
    if (!device) return;
    const input = acknowledgeSyncRecordsSchema.parse(request.body);
    const outcome = await withTransaction(database, async (client) => {
      const actor = await lockActiveSyncActor(client, device, "write");
      if (actor.status !== "authorized") return actor.status;
      const maximum = Number((await client.query(
        `SELECT GREATEST(
           COALESCE((SELECT max(revision) FROM sync_records
                     WHERE group_id = $1 AND record_channel = $2), 0),
           COALESCE((SELECT acknowledged_cursor FROM sync_device_channel_cursors
                     WHERE device_id = $3 AND channel = $2), 0)
         ) AS revision`,
        [device.groupID, input.channel, device.deviceID]
      )).rows[0]!.revision);
      if (input.cursor > maximum) return "invalid_cursor" as const;
      await client.query(
        `INSERT INTO sync_device_channel_cursors(device_id, channel, acknowledged_cursor, updated_at)
         VALUES($1, $2, $3, now())
         ON CONFLICT(device_id, channel) DO UPDATE SET
           acknowledged_cursor = GREATEST(sync_device_channel_cursors.acknowledged_cursor, EXCLUDED.acknowledged_cursor),
           updated_at = now()`,
        [device.deviceID, input.channel, input.cursor]
      );
      if (input.channel === "library") {
        await client.query(
          `UPDATE sync_devices SET acknowledged_cursor = GREATEST(acknowledged_cursor, $1), last_seen_at = now()
           WHERE id = $2 AND group_id = $3`,
          [input.cursor, device.deviceID, device.groupID]
        );
      } else {
        await client.query(
          "UPDATE sync_devices SET last_seen_at = now() WHERE id = $1 AND group_id = $2",
          [device.deviceID, device.groupID]
        );
      }
      return { status: "acknowledged" as const, incarnationID: actor.group.incarnationID };
    });
    if (outcome === "device_revoked") {
      return sendActorFailure(reply, outcome);
    }
    if (outcome === "invalid_cursor") return reply.code(400).send({ error: "sync_cursor_invalid" });
    await purgeAcknowledgedTombstones(
      dependencies, device.groupID, outcome.incarnationID, input.channel
    );
    return reply.send({ ok: true });
  });
}

export function syncResourceLimitViolation(input: {
  recordCount: number;
  newRecordCount: number;
  maximumRecords: number;
  idempotencyCount: number;
  maximumIdempotencyKeys: number;
}): "sync_record_quota_exceeded" | "sync_idempotency_quota_exceeded" | null {
  if (input.idempotencyCount >= input.maximumIdempotencyKeys) return "sync_idempotency_quota_exceeded";
  if (input.recordCount + input.newRecordCount > input.maximumRecords) return "sync_record_quota_exceeded";
  return null;
}

export function reserveSyncRevisions(
  firstRevision: number,
  count: number
): { revisions: number[]; nextRevision: number } {
  if (!Number.isSafeInteger(firstRevision) || firstRevision < 1
      || !Number.isSafeInteger(count) || count < 0
      || firstRevision + count > Number.MAX_SAFE_INTEGER) {
    throw new Error("invalid group-local sync revision allocation");
  }
  return {
    revisions: Array.from({ length: count }, (_, index) => firstRevision + index),
    nextRevision: firstRevision + count
  };
}

export function syncRecordChannelForEntityKind(entityKind: string): SyncRecordChannel {
  return entityKind === "protectedVaultRecord" ? "protectedVault" : "library";
}

async function purgeAcknowledgedTombstones(
  dependencies: SyncRouteDependencies,
  groupID: string,
  incarnationID: string,
  channel: SyncRecordChannel
): Promise<void> {
  const { database, blobs } = dependencies;
  const removed = await withTransaction(database, async (client) => {
    const current = await client.query(
      "SELECT 1 FROM sync_groups WHERE id = $1 AND incarnation_id = $2 FOR UPDATE",
      [groupID, incarnationID]
    );
    if (!current.rows[0]) return [];
    const threshold = await client.query(
      `SELECT COALESCE(c.acknowledged_cursor, 0) AS acknowledged_cursor
       FROM sync_devices d
       LEFT JOIN sync_device_channel_cursors c ON c.device_id = d.id AND c.channel = $2
       WHERE d.group_id = $1 AND d.status = 'active'
       FOR UPDATE OF d`,
      [groupID, channel]
    );
    const cursor = threshold.rows.reduce(
      (minimum, row) => Math.min(minimum, Number(row.acknowledged_cursor)),
      Number.MAX_SAFE_INTEGER
    );
    if (!Number.isFinite(cursor) || cursor === Number.MAX_SAFE_INTEGER) return [];
    const records = await client.query(
      `DELETE FROM sync_records
       WHERE group_id = $1 AND record_channel = $2
         AND is_deleted = true AND revision <= $3
         AND updated_at < now() - interval '30 days'
       RETURNING blob_key, payload_size`,
      [groupID, channel, cursor]
    );
    const bytes = records.rows.reduce((sum, row) => sum + Number(row.payload_size), 0);
    if (bytes > 0) {
      await client.query("UPDATE sync_groups SET used_bytes = GREATEST(0, used_bytes - $1) WHERE id = $2", [bytes, groupID]);
    }
    return records.rows.map((row) => row.blob_key ? String(row.blob_key) : null).filter((value): value is string => Boolean(value));
  });
  await Promise.all(removed.map((key) => blobs.delete(key)));
}

function sendActorFailure(reply: FastifyReply, failure: "device_revoked") {
  return reply.code(401).send({ error: failure });
}

class SyncRouteError extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
  }
}
