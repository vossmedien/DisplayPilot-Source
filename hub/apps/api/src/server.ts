import { buildApp } from "./app.js";
import { readConfig } from "./config.js";
import { createPool, PostgresHubStore } from "./database.js";
import { applyMigrations, loadMigrations, readMigrationHealth } from "./migrations.js";
import { HubReadinessProbe } from "./readiness.js";
import { LocalMediaStorage } from "./storage.js";
import { createHubFeatureServices } from "./features/index.js";
import { prepareSetupBootstrap } from "./setup-bootstrap.js";
import { privacySafeErrorType } from "./privacy-logging.js";

async function main(): Promise<void> {
  const config = readConfig();
  const pool = createPool(config.databaseURL);
  const migrations = await loadMigrations(config.migrationsDirectory);
  await applyMigrations(pool, migrations);

  const store = new PostgresHubStore(pool);
  await store.ensureIdentity();
  const mediaStorage = new LocalMediaStorage(config.mediaDirectory);
  await mediaStorage.ensureReady();
  const readiness = new HubReadinessProbe(
    store,
    () => readMigrationHealth(pool, migrations),
    mediaStorage,
    config.minimumMediaFreeBytes
  );
  const features = createHubFeatureServices(config, pool, mediaStorage);
  await features.uploads.recoverInterrupted();
  const setupBootstrap = await prepareSetupBootstrap(
    config.setupTokenFile,
    await store.isSetupComplete()
  );
  const app = await buildApp({ config, store, readiness, features, setupBootstrap });

  const stop = async () => {
    await app.close();
    process.exit(0);
  };
  process.once("SIGINT", stop);
  process.once("SIGTERM", stop);
  await app.listen({ host: "0.0.0.0", port: config.port });
}

main().catch((error: unknown) => {
  process.stderr.write(`DisplayPilot Hub failed to start (${privacySafeErrorType(error)})\n`);
  process.exit(1);
});
