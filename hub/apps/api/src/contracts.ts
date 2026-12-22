export interface AdminAccount {
  id: string;
  email: string;
  passwordHash: string;
}

export interface AdminSession {
  id: string;
  adminID: string;
  email: string;
  expiresAt: Date;
}

export type CreateAdminResult =
  | { kind: "created"; account: AdminAccount }
  | { kind: "already_configured" };

export interface HubStore {
  isSetupComplete(): Promise<boolean>;
  createAdminOnce(email: string, passwordHash: string): Promise<CreateAdminResult>;
  findAdminByEmail(email: string): Promise<AdminAccount | null>;
  createSession(adminID: string, tokenHash: string, expiresAt: Date): Promise<AdminSession>;
  findSession(tokenHash: string, now: Date): Promise<AdminSession | null>;
  deleteSession(tokenHash: string): Promise<void>;
  ping(): Promise<void>;
  close(): Promise<void>;
}

export interface MigrationHealth {
  status: "ready" | "pending" | "drift";
  appliedVersion: number;
  expectedVersion: number;
}

export interface MediaStorageHealth {
  writable: boolean;
  freeBytes: number;
  totalBytes: number;
  minimumFreeBytes: number;
}

export interface ReadinessSnapshot {
  ready: boolean;
  database: "ready" | "unavailable";
  migrations: MigrationHealth;
  mediaStorage: MediaStorageHealth | { writable: false; freeBytes: 0; totalBytes: 0; minimumFreeBytes: number };
}

export interface ReadinessProviding {
  probe(): Promise<ReadinessSnapshot>;
}
