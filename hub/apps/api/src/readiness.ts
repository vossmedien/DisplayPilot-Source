import type {
  HubStore,
  MediaStorageHealth,
  MigrationHealth,
  ReadinessProviding,
  ReadinessSnapshot
} from "./contracts.js";
import type { MediaStorage } from "./storage.js";

export class HubReadinessProbe implements ReadinessProviding {
  constructor(
    private readonly store: Pick<HubStore, "ping">,
    private readonly migrationHealth: () => Promise<MigrationHealth>,
    private readonly mediaStorage: MediaStorage,
    private readonly minimumMediaFreeBytes: number
  ) {}

  async probe(): Promise<ReadinessSnapshot> {
    let database: ReadinessSnapshot["database"] = "ready";
    let migrations: MigrationHealth = { status: "pending", appliedVersion: 0, expectedVersion: 0 };
    let mediaStorage: ReadinessSnapshot["mediaStorage"] = {
      writable: false,
      freeBytes: 0,
      totalBytes: 0,
      minimumFreeBytes: this.minimumMediaFreeBytes
    };

    try {
      await this.store.ping();
      migrations = await this.migrationHealth();
    } catch {
      database = "unavailable";
    }
    try {
      mediaStorage = await this.mediaStorage.probe(this.minimumMediaFreeBytes);
    } catch {
      // The status object deliberately omits filesystem paths and raw errors.
    }

    const hasEnoughSpace = mediaStorage.writable && mediaStorage.freeBytes >= this.minimumMediaFreeBytes;
    return {
      ready: database === "ready" && migrations.status === "ready" && hasEnoughSpace,
      database,
      migrations,
      mediaStorage: mediaStorage as MediaStorageHealth
    };
  }
}
