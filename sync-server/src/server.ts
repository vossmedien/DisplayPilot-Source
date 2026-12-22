import { buildApp } from "./app.js";
import { readConfig } from "./config.js";
import { createDatabase } from "./database.js";
import { privacySafeErrorType } from "./privacy-logging.js";

const config = readConfig();
const database = createDatabase(config.DATABASE_URL);
const app = await buildApp({ config, database });
if (!config.RELAY_ACCESS_TOKEN) {
  app.log.warn("relay is open: anyone who can reach it may create sync groups");
}

try {
  await app.listen({ host: "0.0.0.0", port: config.PORT });
} catch (error) {
  app.log.error({ errorType: privacySafeErrorType(error) }, "relay startup failed");
  await app.close();
  process.exit(1);
}
