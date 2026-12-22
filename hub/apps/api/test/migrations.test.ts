import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { evaluateMigrationHealth, loadMigrations } from "../src/migrations.js";

const migrationDirectory = fileURLToPath(new URL("../migrations/", import.meta.url));

describe("versioned Hub migrations", () => {
  it("loads a contiguous, checksummed migration chain", async () => {
    const migrations = await loadMigrations(migrationDirectory);

    expect(migrations.map((migration) => migration.version)).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
    expect(migrations.every((migration) => /^[a-f0-9]{64}$/.test(migration.checksum))).toBe(true);
  });

  it("distinguishes ready, pending, and drifted schemas", async () => {
    const expected = await loadMigrations(migrationDirectory);
    const applied = expected.map(({ version, name, checksum }) => ({ version, name, checksum }));

    expect(evaluateMigrationHealth(expected, applied)).toEqual({
      status: "ready",
      appliedVersion: 10,
      expectedVersion: 10
    });
    expect(evaluateMigrationHealth(expected, applied.slice(0, 1))).toEqual({
      status: "pending",
      appliedVersion: 1,
      expectedVersion: 10
    });
    expect(evaluateMigrationHealth(expected, [
      { ...applied[0]!, checksum: "0".repeat(64) }
    ])).toEqual({
      status: "drift",
      appliedVersion: 1,
      expectedVersion: 10
    });
    expect(evaluateMigrationHealth(expected, [applied[0]!, applied[2]!])).toEqual({
      status: "drift",
      appliedVersion: 3,
      expectedVersion: 10
    });
  });

  it("removes the activation receipts of earlier releases with a forward migration", async () => {
    const last = (await loadMigrations(migrationDirectory)).at(-1)!;
    expect(last.name).toBe("remove_hub_receipts");
    const statements = last.sql.replaceAll(/^--.*$/gm, "").trim();
    expect(statements).toBe("DROP TABLE hub_receipts;");
  });
});
