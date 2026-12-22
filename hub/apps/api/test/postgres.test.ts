import { randomUUID } from "node:crypto";
import { fileURLToPath } from "node:url";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { createPool, PostgresHubStore } from "../src/database.js";
import { PairingService } from "../src/features/pairing.js";
import { PostgresHubFeatureStore } from "../src/features/postgres-store.js";
import { applyMigrations, loadMigrations, readMigrationHealth } from "../src/migrations.js";

const databaseURL = process.env.HUB_TEST_DATABASE_URL;
if (databaseURL) {
  // These tests drop the public schema, so they only accept a local throwaway database.
  const target = new URL(databaseURL);
  if (!["127.0.0.1", "localhost", "[::1]"].includes(target.hostname) || target.pathname !== "/displaypilot_hub_test") {
    throw new Error("HUB_TEST_DATABASE_URL must be a local database named displaypilot_hub_test");
  }
}
const migrationDirectory = fileURLToPath(new URL("../migrations/", import.meta.url));

describe.skipIf(!databaseURL)("Hub schema on PostgreSQL", () => {
  const pool = databaseURL ? createPool(databaseURL) : null!;

  beforeEach(async () => {
    await pool.query("DROP SCHEMA public CASCADE; CREATE SCHEMA public");
  });
  afterAll(async () => {
    await pool.end();
  });

  async function receiptTableExists(): Promise<boolean> {
    const result = await pool.query("SELECT to_regclass('public.hub_receipts') IS NOT NULL AS present");
    return Boolean(result.rows[0].present);
  }

  it("pairs a device on a fresh installation without any activation", async () => {
    const migrations = await loadMigrations(migrationDirectory);
    await applyMigrations(pool, migrations);
    await new PostgresHubStore(pool).ensureIdentity();

    expect(await receiptTableExists()).toBe(false);
    const pairing = new PairingService(new PostgresHubFeatureStore(pool), 300);
    const first = await pairing.createCode();
    const second = await pairing.createCode();
    const deviceIdentifier = randomUUID();
    // Two codes for one new device race: exactly one wins, the other fails closed.
    const results = await Promise.allSettled([first, second].map(({ code }) =>
      pairing.exchange({ code, deviceIdentifier, displayName: "Race Mac", appBuild: "1" })
    ));
    expect(results.map((result) => result.status).sort()).toEqual(["fulfilled", "rejected"]);
    expect(results.find((result) => result.status === "rejected")).toMatchObject({
      reason: { code: "pairing_code_invalid" }
    });
  });

  it("upgrades an activated installation and keeps its admin and devices", async () => {
    const migrations = await loadMigrations(migrationDirectory);
    await applyMigrations(pool, migrations.filter((migration) => migration.version <= 9));
    const store = new PostgresHubStore(pool);
    await store.ensureIdentity();
    await store.createAdminOnce("admin@example.test", "x".repeat(64));
    await pool.query(`
      INSERT INTO hub_receipts(
        receipt_id, schema_version, product_id, binding_id, license_id_hash, status,
        purchased_at, update_eligible_until, issued_at, signed_payload, signature, key_id
      )
      SELECT $1, 2, 'displaypilot', instance_id, $2, 'active', now(), now(), now(), $3, $3, 'test'
      FROM hub_identity
    `, [randomUUID(), "a".repeat(64), "p".repeat(40)]);
    await pool.query(
      "INSERT INTO hub_devices(id, device_identifier, display_name, app_build) VALUES($1, $2, 'Old Mac', '1')",
      [randomUUID(), randomUUID()]
    );
    expect((await readMigrationHealth(pool, migrations)).status).toBe("pending");

    await applyMigrations(pool, migrations);

    expect(await readMigrationHealth(pool, migrations)).toMatchObject({ status: "ready", appliedVersion: 10 });
    expect(await receiptTableExists()).toBe(false);
    expect(await store.isSetupComplete()).toBe(true);
    expect(await new PostgresHubFeatureStore(pool).listDevices()).toMatchObject([{ displayName: "Old Mac" }]);
  });
});
