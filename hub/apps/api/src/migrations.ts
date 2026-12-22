import { createHash } from "node:crypto";
import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import type pg from "pg";
import type { MigrationHealth } from "./contracts.js";

export interface Migration {
  version: number;
  name: string;
  sql: string;
  checksum: string;
}

export interface AppliedMigration {
  version: number;
  name: string;
  checksum: string;
}

type MigrationDatabase = Pick<pg.Pool, "connect" | "query">;

const migrationFilePattern = /^(\d{4})_([a-z0-9_]+)\.sql$/;

export async function loadMigrations(directory: string): Promise<Migration[]> {
  const entries = (await readdir(directory, { withFileTypes: true }))
    .filter((entry) => entry.isFile() && migrationFilePattern.test(entry.name))
    .map((entry) => entry.name)
    .sort();
  if (entries.length === 0) throw new Error("No Hub database migrations were found");

  const migrations = await Promise.all(entries.map(async (fileName) => {
    const match = migrationFilePattern.exec(fileName);
    if (!match) throw new Error(`Invalid migration file: ${fileName}`);
    const sql = await readFile(join(directory, fileName), "utf8");
    if (!sql.trim()) throw new Error(`Migration is empty: ${fileName}`);
    return {
      version: Number(match[1]),
      name: match[2]!,
      sql,
      checksum: createHash("sha256").update(sql, "utf8").digest("hex")
    };
  }));

  for (const [index, migration] of migrations.entries()) {
    if (migration.version !== index + 1) {
      throw new Error(`Migration versions must be contiguous from 0001; found ${migration.version}`);
    }
  }
  return migrations;
}

export function evaluateMigrationHealth(
  expected: readonly Migration[],
  applied: readonly AppliedMigration[]
): MigrationHealth {
  const expectedByVersion = new Map(expected.map((migration) => [migration.version, migration]));
  for (const [index, row] of applied.entries()) {
    const migration = expectedByVersion.get(row.version);
    if (row.version !== index + 1 || !migration || migration.name !== row.name || migration.checksum !== row.checksum) {
      return {
        status: "drift",
        appliedVersion: Math.max(0, ...applied.map((entry) => entry.version)),
        expectedVersion: expected.at(-1)?.version ?? 0
      };
    }
  }
  const appliedVersion = Math.max(0, ...applied.map((entry) => entry.version));
  const expectedVersion = expected.at(-1)?.version ?? 0;
  return {
    status: applied.length === expected.length ? "ready" : "pending",
    appliedVersion,
    expectedVersion
  };
}

export async function applyMigrations(database: MigrationDatabase, migrations: readonly Migration[]): Promise<void> {
  const client = await database.connect();
  try {
    await client.query("BEGIN");
    await client.query("SELECT pg_advisory_xact_lock(hashtextextended('displaypilot-hub-schema-v1', 0))");
    await client.query(`
      CREATE TABLE IF NOT EXISTS schema_migrations (
        version integer PRIMARY KEY,
        name text NOT NULL,
        checksum char(64) NOT NULL,
        applied_at timestamptz NOT NULL DEFAULT now()
      )
    `);
    const result = await client.query<AppliedMigration>(
      "SELECT version, name, checksum FROM schema_migrations ORDER BY version"
    );
    const health = evaluateMigrationHealth(migrations, result.rows);
    if (health.status === "drift") throw new Error("Hub database migration drift detected");

    const appliedVersions = new Set(result.rows.map((row) => row.version));
    for (const migration of migrations) {
      if (appliedVersions.has(migration.version)) continue;
      await client.query(migration.sql);
      await client.query(
        "INSERT INTO schema_migrations(version, name, checksum) VALUES($1, $2, $3)",
        [migration.version, migration.name, migration.checksum]
      );
    }
    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

export async function readMigrationHealth(
  database: Pick<pg.Pool, "query">,
  migrations: readonly Migration[]
): Promise<MigrationHealth> {
  try {
    const result = await database.query<AppliedMigration>(
      "SELECT version, name, checksum FROM schema_migrations ORDER BY version"
    );
    return evaluateMigrationHealth(migrations, result.rows);
  } catch {
    return {
      status: "pending",
      appliedVersion: 0,
      expectedVersion: migrations.at(-1)?.version ?? 0
    };
  }
}
