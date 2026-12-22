import { randomUUID } from "node:crypto";
import pg from "pg";
import type { AdminAccount, AdminSession, CreateAdminResult, HubStore } from "./contracts.js";

const { Pool } = pg;

export function createPool(connectionString: string): pg.Pool {
  return new Pool({
    connectionString,
    max: 10,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
    application_name: "displaypilot-video-hub"
  });
}

export class PostgresHubStore implements HubStore {
  constructor(private readonly pool: pg.Pool) {}

  async ensureIdentity(): Promise<void> {
    await this.pool.query(
      `INSERT INTO hub_identity(singleton_id, instance_id)
       VALUES(1, $1) ON CONFLICT (singleton_id) DO NOTHING`,
      [randomUUID()]
    );
  }

  async isSetupComplete(): Promise<boolean> {
    const result = await this.pool.query("SELECT 1 FROM admin_accounts WHERE singleton_id = 1");
    return Boolean(result.rows[0]);
  }

  async createAdminOnce(email: string, passwordHash: string): Promise<CreateAdminResult> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended('displaypilot-hub-admin-setup-v1', 0))");
      const existing = await client.query("SELECT 1 FROM admin_accounts WHERE singleton_id = 1");
      if (existing.rows[0]) {
        await client.query("ROLLBACK");
        return { kind: "already_configured" };
      }
      const account: AdminAccount = { id: randomUUID(), email, passwordHash };
      await client.query(
        `INSERT INTO admin_accounts(singleton_id, id, email, password_hash)
         VALUES(1, $1, $2, $3)`,
        [account.id, account.email, account.passwordHash]
      );
      await client.query("COMMIT");
      return { kind: "created", account };
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async findAdminByEmail(email: string): Promise<AdminAccount | null> {
    const result = await this.pool.query(
      "SELECT id, email, password_hash FROM admin_accounts WHERE singleton_id = 1 AND email = $1",
      [email]
    );
    const row = result.rows[0] as { id: string; email: string; password_hash: string } | undefined;
    return row ? { id: row.id, email: row.email, passwordHash: row.password_hash } : null;
  }

  async createSession(adminID: string, tokenHash: string, expiresAt: Date): Promise<AdminSession> {
    const id = randomUUID();
    const result = await this.pool.query(
      `WITH cleanup AS (
         DELETE FROM admin_sessions WHERE expires_at <= now()
       )
       INSERT INTO admin_sessions(id, admin_id, token_hash, expires_at)
       VALUES($1, $2, $3, $4)
       RETURNING id, admin_id, expires_at`,
      [id, adminID, tokenHash, expiresAt]
    );
    const row = result.rows[0] as { id: string; admin_id: string; expires_at: Date };
    const account = await this.pool.query("SELECT email FROM admin_accounts WHERE id = $1", [adminID]);
    return {
      id: row.id,
      adminID: row.admin_id,
      email: String(account.rows[0]?.email ?? ""),
      expiresAt: new Date(row.expires_at)
    };
  }

  async findSession(tokenHash: string, now: Date): Promise<AdminSession | null> {
    const result = await this.pool.query(
      `SELECT s.id, s.admin_id, a.email, s.expires_at
       FROM admin_sessions s
       JOIN admin_accounts a ON a.id = s.admin_id
       WHERE s.token_hash = $1 AND s.expires_at > $2`,
      [tokenHash, now]
    );
    const row = result.rows[0] as {
      id: string;
      admin_id: string;
      email: string;
      expires_at: Date;
    } | undefined;
    if (!row) return null;
    return {
      id: row.id,
      adminID: row.admin_id,
      email: row.email,
      expiresAt: new Date(row.expires_at)
    };
  }

  async deleteSession(tokenHash: string): Promise<void> {
    await this.pool.query("DELETE FROM admin_sessions WHERE token_hash = $1", [tokenHash]);
  }

  async ping(): Promise<void> {
    await this.pool.query("SELECT 1");
  }

  async close(): Promise<void> {
    await this.pool.end();
  }
}
