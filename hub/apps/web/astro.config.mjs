import { defineConfig } from "astro/config";
import react from "@astrojs/react";

export default defineConfig({
  integrations: [react()],
  output: "static",
  build: { format: "directory" },
  server: { host: true, port: 4321 }
});
