import type { FastifyInstance } from "fastify";
import { registerSyncGroupRoutes, type SyncRouteDependencies } from "./sync-routes-groups.js";
import { registerSyncMemberRoutes } from "./sync-routes-members.js";
import { registerSyncPairingRoutes } from "./sync-routes-pairing.js";
import { registerSyncRecordRoutes } from "./sync-routes-records.js";

export function registerSyncRoutes(app: FastifyInstance, dependencies: SyncRouteDependencies): void {
  registerSyncGroupRoutes(app, dependencies);
  registerSyncPairingRoutes(app, dependencies);
  registerSyncMemberRoutes(app, dependencies);
  registerSyncRecordRoutes(app, dependencies);
}
