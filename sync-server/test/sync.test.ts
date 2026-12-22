import { generateKeyPairSync, randomUUID, sign } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import {
  canonicalRecord,
  isIncomingNewer,
  signedModifiedAtMilliseconds,
  verifyRelayRecord
} from "../src/sync-record-codec.js";
import {
  acknowledgeSyncRecordsSchema,
  pairingJoinSchema,
  pullSyncRecordsSchema,
  relayRecordSchema
} from "../src/sync-schemas.js";
import { MemorySyncBlobStore } from "../src/sync-storage.js";
import {
  isCanonicalUUID,
  lockActiveSyncActor,
  type SyncDeviceContext
} from "../src/sync-auth.js";
import {
  maximumLivePairingsPerGroup,
  syncPairingLimitViolation
} from "../src/sync-routes-pairing.js";
import {
  reserveSyncRevisions,
  syncRecordChannelForEntityKind,
  syncResourceLimitViolation
} from "../src/sync-routes-records.js";
import { createDatabase, migrate, type Database } from "../src/database.js";

const syncTestDatabaseURL = process.env.SYNC_TEST_DATABASE_URL;

describe("device sync security contracts", () => {
  it("keeps blob payloads private by group and returns defensive copies", async () => {
    const store = new MemorySyncBlobStore();
    const group = randomUUID();
    const original = Buffer.from("opaque ciphertext");
    const key = await store.put(group, original);
    original.fill(0);
    const loaded = await store.get(key);
    loaded.fill(1);

    expect((await store.get(key)).toString()).toBe("opaque ciphertext");
    await expect(store.put("../escape", Buffer.alloc(1))).rejects.toThrow(/identifier/);
    await store.deleteGroup(group);
    await expect(store.get(key)).rejects.toThrow(/missing/);
  });

  it("verifies the native P-256 record contract and rejects payload tampering", () => {
    const keys = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const publicKey = keys.publicKey.export({ format: "der", type: "spki" }).toString("base64");
    const wire = relayRecordSchema.parse({
      record: {
        version: 1,
        recordName: "dp1_snippet_opaque",
        entityKind: "snippet",
        modifiedAt: "2026-08-17T12:00:00.000Z",
        logicalClock: 42,
        originDeviceTag: "opaque-device",
        isDeleted: false,
        encryptedPayload: Buffer.from("ciphertext").toString("base64"),
        keyEpoch: 1,
        recordSignature: Buffer.from("placeholder").toString("base64")
      },
      signerDeviceIdentifier: "1ec63b64-8ef7-4809-84fb-5a6604f587cc",
      signingPublicKeyDER: publicKey,
      revision: null
    });
    wire.record.recordSignature = sign("sha256", canonicalRecord(wire), keys.privateKey).toString("base64");

    expect(verifyRelayRecord(wire, wire.signerDeviceIdentifier, publicKey)).toBe(true);
    wire.record.encryptedPayload = Buffer.from("changed").toString("base64");
    expect(verifyRelayRecord(wire, wire.signerDeviceIdentifier, publicKey)).toBe(false);
  });

  it("separates protected-vault records without changing legacy library requests", () => {
    const protectedRecord = relayRecordSchema.parse({
      record: {
        version: 1,
        recordName: "dp1_protectedVaultRecord_opaque",
        entityKind: "protectedVaultRecord",
        modifiedAt: "2026-09-22T12:00:00.000Z",
        logicalClock: 7,
        originDeviceTag: "opaque-device",
        isDeleted: false,
        encryptedPayload: Buffer.from("ciphertext").toString("base64"),
        keyEpoch: 1,
        recordSignature: Buffer.from("signature").toString("base64")
      },
      signerDeviceIdentifier: "1ec63b64-8ef7-4809-84fb-5a6604f587cc",
      signingPublicKeyDER: Buffer.from("key").toString("base64"),
      revision: null
    });

    expect(protectedRecord.record.entityKind).toBe("protectedVaultRecord");
    expect(syncRecordChannelForEntityKind(protectedRecord.record.entityKind)).toBe("protectedVault");
    expect(syncRecordChannelForEntityKind("snippet")).toBe("library");
    expect(pullSyncRecordsSchema.parse({ cursor: 0, limit: 200 }).channel).toBe("library");
    expect(acknowledgeSyncRecordsSchema.parse({ cursor: 0 }).channel).toBe("library");
    expect(pullSyncRecordsSchema.parse({
      cursor: 11, limit: 50, channel: "protectedVault"
    }).channel).toBe("protectedVault");
    expect(() => pullSyncRecordsSchema.parse({
      cursor: 0, limit: 50, channel: "unknown"
    })).toThrow();
  });

  it("uses the signed whole-second timestamp for both verification and conflict ordering", () => {
    const base = relayRecordSchema.parse({
      record: {
        version: 1,
        recordName: "dp1_snippet_ordered",
        entityKind: "snippet",
        modifiedAt: "2026-08-17T12:00:00.100Z",
        logicalClock: 42,
        originDeviceTag: "device-b",
        isDeleted: false,
        encryptedPayload: Buffer.from("ciphertext").toString("base64"),
        keyEpoch: 1,
        recordSignature: Buffer.from("signature").toString("base64")
      },
      signerDeviceIdentifier: "1ec63b64-8ef7-4809-84fb-5a6604f587cc",
      signingPublicKeyDER: Buffer.from("key").toString("base64"),
      revision: null
    });
    const changedFraction = structuredClone(base);
    changedFraction.record.modifiedAt = "2026-08-17T12:00:00.999Z";

    expect(canonicalRecord(changedFraction)).toEqual(canonicalRecord(base));
    expect(signedModifiedAtMilliseconds(base.record.modifiedAt)).toBe(
      signedModifiedAtMilliseconds(changedFraction.record.modifiedAt)
    );
    expect(isIncomingNewer(changedFraction, {
      logical_clock: 42,
      modified_at_ms: Date.parse("2026-08-17T12:00:00.100Z"),
      origin_device_tag: "device-c"
    })).toBe(false);
  });

  it("accepts only canonical UUIDs before PostgreSQL UUID queries", () => {
    expect(isCanonicalUUID("1ec63b64-8ef7-4809-84fb-5a6604f587cc")).toBe(true);
    expect(isCanonicalUUID("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")).toBe(false);
    expect(isCanonicalUUID("--------aaaa-aaaa-aaaa-aaaaaaaaaaaa")).toBe(false);
  });

  it("rejects weak pairing material and invalid safety fingerprints", () => {
    expect(() => pairingJoinSchema.parse({
      sessionIdentifier: randomUUID(),
      pairingSecret: "too-short",
      joinReceiptHash: "0".repeat(64),
      proposedDeviceIdentifier: randomUUID(),
      proposedDeviceCredentialHash: "1".repeat(64),
      signingPublicKeyDER: Buffer.from("key").toString("base64"),
      agreementPublicKeyDER: Buffer.from("key").toString("base64"),
      encryptedAlias: Buffer.from("alias").toString("base64"),
      proof: Buffer.alloc(32).toString("base64"),
      safetyFingerprint: "not-a-fingerprint",
      appVersion: "test"
    })).toThrow();
  });

  it("bounds both tiny-record growth and retained idempotency keys", () => {
    const limits = { maximumRecords: 100_000, maximumIdempotencyKeys: 10_000 };
    expect(syncResourceLimitViolation({
      ...limits, recordCount: 99_999, newRecordCount: 1, idempotencyCount: 9_999
    })).toBeNull();
    expect(syncResourceLimitViolation({
      ...limits, recordCount: 100_000, newRecordCount: 1, idempotencyCount: 0
    })).toBe("sync_record_quota_exceeded");
    expect(syncResourceLimitViolation({
      ...limits, recordCount: 0, newRecordCount: 0, idempotencyCount: 10_000
    })).toBe("sync_idempotency_quota_exceeded");
  });

  it("revalidates the exact group incarnation and active actor at the transaction barrier", async () => {
    const actor = syntheticActor();
    let active = true;
    let incarnationID = actor.groupIncarnationID;
    const groupQueryReached = deferred<void>();
    const releaseGroupQuery = deferred<void>();
    const statements: string[] = [];
    const database = {
      query: async (statement: string, values: unknown[]) => {
        statements.push(statement);
        if (statement.includes("FROM sync_groups")) {
          groupQueryReached.resolve();
          await releaseGroupQuery.promise;
          return {
            rows: values[1] === incarnationID ? [syncGroupRow(actor, incarnationID)] : [],
            rowCount: 1
          };
        }
        if (statement.includes("FROM sync_devices")) {
          return {
            rows: active ? [syncDeviceRow(actor)] : [{ ...syncDeviceRow(actor), status: "revoked" }],
            rowCount: 1
          };
        }
        throw new Error(`unexpected query: ${statement}`);
      }
    } as unknown as Database;

    const pending = lockActiveSyncActor(database, actor, "write");
    await groupQueryReached.promise;
    active = false;
    releaseGroupQuery.resolve();
    await expect(pending).resolves.toEqual({ status: "device_revoked" });
    expect(statements[0]).toContain("FROM sync_groups");
    expect(statements[0]).toContain("FOR UPDATE");
    expect(statements[1]).toContain("FROM sync_devices");

    active = true;
    incarnationID = randomUUID();
    await expect(lockActiveSyncActor(database, actor, "write")).resolves.toEqual({
      status: "device_revoked"
    });
  });

  it("locks group before device and rejects a changed signing key", async () => {
    const actor = syntheticActor();
    const statements: string[] = [];
    let signingKey = actor.signingPublicKey;
    const database = {
      query: async (statement: string) => {
        statements.push(statement);
        if (statement.includes("FROM sync_groups")) {
          return { rows: [syncGroupRow(actor, actor.groupIncarnationID)], rowCount: 1 };
        }
        if (statement.includes("FROM sync_devices")) {
          return { rows: [{ status: "active", signing_public_key: signingKey }], rowCount: 1 };
        }
        throw new Error(`unexpected query: ${statement}`);
      }
    } as unknown as Database;

    await expect(lockActiveSyncActor(database, actor, "read")).resolves.toMatchObject({
      status: "authorized",
      group: { incarnationID: actor.groupIncarnationID }
    });
    expect(statements[0]).toContain("FOR KEY SHARE");
    expect(statements[1]).toContain("FOR SHARE");
    signingKey = "another-key";
    await expect(lockActiveSyncActor(database, actor, "read")).resolves.toEqual({ status: "device_revoked" });
  });

  it("allocates revisions only from the owning group counter", () => {
    const firstA = reserveSyncRevisions(1, 1);
    const unrelatedB = reserveSyncRevisions(1, 10_000);
    const secondA = reserveSyncRevisions(firstA.nextRevision, 2);

    expect(firstA).toEqual({ revisions: [1], nextRevision: 2 });
    expect(unrelatedB.nextRevision).toBe(10_001);
    expect(secondA).toEqual({ revisions: [2, 3], nextRevision: 4 });
    expect(() => reserveSyncRevisions(Number.MAX_SAFE_INTEGER, 1)).toThrow(/revision allocation/);
  });

  it("enforces deterministic inviter and group pairing bounds", () => {
    expect(syncPairingLimitViolation(0, 0)).toBeNull();
    expect(syncPairingLimitViolation(1, 1)).toBe("pairing_inviter_limit");
    expect(syncPairingLimitViolation(maximumLivePairingsPerGroup, 0)).toBe("pairing_group_limit");
    expect(syncPairingLimitViolation(maximumLivePairingsPerGroup - 1, 0)).toBeNull();
  });

  it("keeps delayed old-generation cleanup away from a recreated group", async () => {
    const store = new PausedGroupDeleteBlobStore();
    const oldIncarnation = randomUUID();
    const newIncarnation = randomUUID();
    const oldKey = await store.put(oldIncarnation, Buffer.from("old generation"));
    const deleting = store.deleteGroup(oldIncarnation);
    await store.deleteStarted.promise;

    const newKey = await store.put(newIncarnation, Buffer.from("new generation"));
    store.allowDelete.resolve();
    await deleting;

    await expect(store.get(oldKey)).rejects.toThrow(/missing/);
    await expect(store.get(newKey)).resolves.toEqual(Buffer.from("new generation"));
    expect(newKey.startsWith(`${newIncarnation}/`)).toBe(true);
  });
});

describe.skipIf(!syncTestDatabaseURL)("device sync PostgreSQL linearization contracts", () => {
  let database: Database;

  beforeAll(async () => {
    database = createDatabase(requireLocalSyncTestDatabaseURL(syncTestDatabaseURL!));
    await migrate(database);
  }, 30_000);

  afterAll(async () => {
    await database?.end();
  });

  it("installs sync incarnation, channel cursor, and live-pairing constraints", async () => {
    const columns = await database.query(
      `SELECT column_name, is_nullable, column_default
       FROM information_schema.columns
       WHERE table_schema = current_schema() AND table_name = 'sync_groups'
         AND column_name IN ('incarnation_id', 'next_revision')
       ORDER BY column_name`
    );
    expect(columns.rows).toEqual([
      expect.objectContaining({ column_name: "incarnation_id", is_nullable: "NO" }),
      expect.objectContaining({ column_name: "next_revision", is_nullable: "NO" })
    ]);
    await expect(database.query(
      "SELECT to_regclass('sync_revision_sequence') AS global_sequence"
    )).resolves.toMatchObject({ rows: [{ global_sequence: null }] });
    const revision = await database.query(
      `SELECT column_default FROM information_schema.columns
       WHERE table_schema = current_schema() AND table_name = 'sync_records' AND column_name = 'revision'`
    );
    expect(revision.rows[0]?.column_default).toBeNull();
    const indexes = await database.query(
      `SELECT indexname FROM pg_indexes
       WHERE schemaname = current_schema() AND indexname IN (
         'sync_groups_incarnation_unique',
         'sync_records_group_revision_unique',
         'sync_pairing_one_live_per_inviter'
       ) ORDER BY indexname`
    );
    expect(indexes.rows.map((row) => row.indexname)).toEqual([
      "sync_groups_incarnation_unique",
      "sync_pairing_one_live_per_inviter",
      "sync_records_group_revision_unique"
    ]);
    const channelState = await database.query(
      `SELECT
         EXISTS (SELECT 1 FROM schema_migrations WHERE version = 1) AS migration_applied,
         to_regclass('sync_device_channel_cursors') AS cursor_table,
         EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema = current_schema() AND table_name = 'sync_records'
             AND column_name = 'record_channel' AND is_nullable = 'NO'
         ) AS channel_required`
    );
    expect(channelState.rows[0]).toMatchObject({
      migration_applied: true,
      cursor_table: "sync_device_channel_cursors",
      channel_required: true
    });
  });

  it("serializes actor use before revoke and rejects a context after revoke commits", async () => {
    const actor = await seedLiveActor(database);
    const requestClient = await database.connect();
    const revokeClient = await database.connect();
    try {
      await requestClient.query("BEGIN");
      await expect(lockActiveSyncActor(requestClient, actor, "write")).resolves.toMatchObject({
        status: "authorized"
      });
      const requestPID = Number((await requestClient.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);

      await revokeClient.query("BEGIN");
      const revokePID = Number((await revokeClient.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);
      const revoke = revokeClient.query(
        "UPDATE sync_devices SET status = 'revoked', revoked_at = now() WHERE id = $1",
        [actor.deviceID]
      );
      await waitForDatabaseBlock(database, revokePID, requestPID);
      await requestClient.query("COMMIT");
      await revoke;
      await revokeClient.query("COMMIT");

      await requestClient.query("BEGIN");
      await expect(lockActiveSyncActor(requestClient, actor, "write")).resolves.toEqual({
        status: "device_revoked"
      });
      await requestClient.query("ROLLBACK");
    } finally {
      await requestClient.query("ROLLBACK").catch(() => undefined);
      await revokeClient.query("ROLLBACK").catch(() => undefined);
      requestClient.release();
      revokeClient.release();
      await database.query("DELETE FROM sync_groups WHERE id = $1", [actor.groupID]);
    }
  });

  it("serializes concurrent revision reservations per group without cross-group influence", async () => {
    const groupA = randomUUID();
    const groupB = randomUUID();
    await insertBareSyncGroup(database, groupA);
    await insertBareSyncGroup(database, groupB);
    const first = await database.connect();
    const second = await database.connect();
    try {
      await first.query("BEGIN");
      const firstPID = Number((await first.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);
      const firstRevision = Number((await first.query(
        "SELECT next_revision FROM sync_groups WHERE id = $1 FOR UPDATE",
        [groupA]
      )).rows[0]!.next_revision);

      await second.query("BEGIN");
      const secondPID = Number((await second.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);
      const waiting = second.query(
        "SELECT next_revision FROM sync_groups WHERE id = $1 FOR UPDATE",
        [groupA]
      );
      await waitForDatabaseBlock(database, secondPID, firstPID);
      await first.query("UPDATE sync_groups SET next_revision = $1 WHERE id = $2", [firstRevision + 2, groupA]);
      await first.query("COMMIT");

      const secondRevision = Number((await waiting).rows[0]!.next_revision);
      await second.query("UPDATE sync_groups SET next_revision = $1 WHERE id = $2", [secondRevision + 2, groupA]);
      await second.query("COMMIT");

      expect(firstRevision).toBe(1);
      expect(secondRevision).toBe(3);
      await expect(database.query(
        "SELECT next_revision FROM sync_groups WHERE id = $1",
        [groupA]
      )).resolves.toMatchObject({ rows: [{ next_revision: "5" }] });
      await expect(database.query(
        "SELECT next_revision FROM sync_groups WHERE id = $1",
        [groupB]
      )).resolves.toMatchObject({ rows: [{ next_revision: "1" }] });
    } finally {
      await first.query("ROLLBACK").catch(() => undefined);
      await second.query("ROLLBACK").catch(() => undefined);
      first.release();
      second.release();
      await database.query("DELETE FROM sync_groups WHERE id = ANY($1::uuid[])", [[groupA, groupB]]);
    }
  });

  it("allows exactly one concurrent live pairing per inviter", async () => {
    const actor = await seedLiveActor(database);
    const first = await database.connect();
    const second = await database.connect();
    try {
      await first.query("BEGIN");
      await first.query(
        `INSERT INTO sync_pairing_sessions(id, group_id, inviter_device_id, secret_hash, expires_at)
         VALUES($1, $2, $3, $4, now() + interval '10 minutes')`,
        [randomUUID(), actor.groupID, actor.deviceID, "1".repeat(64)]
      );
      const firstPID = Number((await first.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);

      await second.query("BEGIN");
      const secondPID = Number((await second.query("SELECT pg_backend_pid() AS pid")).rows[0]!.pid);
      const competing = second.query(
        `INSERT INTO sync_pairing_sessions(id, group_id, inviter_device_id, secret_hash, expires_at)
         VALUES($1, $2, $3, $4, now() + interval '10 minutes')`,
        [randomUUID(), actor.groupID, actor.deviceID, "2".repeat(64)]
      ).then(
        () => ({ status: "inserted" as const }),
        (error: unknown) => ({ status: "rejected" as const, error })
      );
      await waitForDatabaseBlock(database, secondPID, firstPID);
      await first.query("COMMIT");
      const competition = await competing;
      expect(competition.status).toBe("rejected");
      if (competition.status === "rejected") {
        expect(competition.error).toMatchObject({ code: "23505" });
      }
      await second.query("ROLLBACK");

      const count = await database.query(
        `SELECT count(*)::integer AS count FROM sync_pairing_sessions
         WHERE inviter_device_id = $1 AND status IN ('open', 'joined')`,
        [actor.deviceID]
      );
      expect(count.rows[0]?.count).toBe(1);
    } finally {
      await first.query("ROLLBACK").catch(() => undefined);
      await second.query("ROLLBACK").catch(() => undefined);
      first.release();
      second.release();
      await database.query("DELETE FROM sync_groups WHERE id = $1", [actor.groupID]);
    }
  });
});

function syntheticActor(): SyncDeviceContext {
  return {
    deviceID: randomUUID(),
    groupID: randomUUID(),
    groupIncarnationID: randomUUID(),
    signingPublicKey: "synthetic-signing-key"
  };
}

function syncGroupRow(actor: SyncDeviceContext, incarnationID: string): Record<string, unknown> {
  return {
    id: actor.groupID,
    incarnation_id: incarnationID,
    key_epoch: 1,
    next_revision: 1,
    quota_bytes: 1_000_000,
    used_bytes: 0
  };
}

function syncDeviceRow(actor: SyncDeviceContext): Record<string, unknown> {
  return { status: "active", signing_public_key: actor.signingPublicKey };
}

function deferred<T>() {
  let resolve!: (value: T | PromiseLike<T>) => void;
  const promise = new Promise<T>((resolver) => { resolve = resolver; });
  return { promise, resolve };
}

class PausedGroupDeleteBlobStore extends MemorySyncBlobStore {
  readonly deleteStarted = deferred<void>();
  readonly allowDelete = deferred<void>();

  override async deleteGroup(groupIncarnationID: string): Promise<void> {
    this.deleteStarted.resolve();
    await this.allowDelete.promise;
    await super.deleteGroup(groupIncarnationID);
  }
}

function requireLocalSyncTestDatabaseURL(value: string): string {
  const url = new URL(value);
  const localHost = url.hostname === "127.0.0.1" || url.hostname === "localhost" || url.hostname === "::1";
  const testDatabase = url.pathname === "/displaypilot_sync_test";
  if ((url.protocol !== "postgres:" && url.protocol !== "postgresql:") || !localHost || !testDatabase) {
    throw new Error("SYNC_TEST_DATABASE_URL must target local database displaypilot_sync_test");
  }
  return value;
}

async function seedLiveActor(database: Database): Promise<SyncDeviceContext> {
  const actor = syntheticActor();
  await database.query(
    `INSERT INTO sync_groups(
       id, incarnation_id, recovery_credential_hash, key_epoch, next_revision, quota_bytes
     ) VALUES($1, $2, $3, 1, 1, 1000000)`,
    [actor.groupID, actor.groupIncarnationID, "a".repeat(64)]
  );
  await database.query(
    `INSERT INTO sync_devices(
       id, group_id, credential_hash, signing_public_key, agreement_public_key,
       encrypted_alias, app_version
     ) VALUES($1, $2, $3, $4, $5, $6, 'test')`,
    [actor.deviceID, actor.groupID, "b".repeat(64), actor.signingPublicKey,
      "synthetic-agreement-key", "synthetic-alias"]
  );
  return actor;
}

async function insertBareSyncGroup(database: Database, groupID: string): Promise<void> {
  await database.query(
    `INSERT INTO sync_groups(
       id, incarnation_id, recovery_credential_hash, key_epoch, next_revision, quota_bytes
     ) VALUES($1, $2, $3, 1, 1, 1000000)`,
    [groupID, randomUUID(), "c".repeat(64)]
  );
}

async function waitForDatabaseBlock(
  database: Database,
  blockedPID: number,
  expectedBlockerPID: number
): Promise<void> {
  const deadline = Date.now() + 5_000;
  while (Date.now() < deadline) {
    const result = await database.query(
      "SELECT pg_blocking_pids($1) AS blockers",
      [blockedPID]
    );
    const blockers = (result.rows[0]?.blockers as Array<number | string> | undefined) ?? [];
    if (blockers.map(Number).includes(expectedBlockerPID)) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  throw new Error(`backend ${blockedPID} did not block behind ${expectedBlockerPID}`);
}
