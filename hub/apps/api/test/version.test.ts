import { readFile } from "node:fs/promises";
import { describe, expect, it } from "vitest";
import { HUB_SOFTWARE_BUILD, HUB_SOFTWARE_VERSION } from "../src/version.js";

describe("Hub version identity", () => {
  it("keeps the runtime version aligned with the API package and image labels", async () => {
    const packageJSON = JSON.parse(await readFile(new URL("../package.json", import.meta.url), "utf8"));
    const dockerfile = await readFile(new URL("../Dockerfile", import.meta.url), "utf8");

    expect(packageJSON.version).toBe(HUB_SOFTWARE_VERSION);
    expect(dockerfile).toContain(`org.opencontainers.image.version="${HUB_SOFTWARE_VERSION}"`);
    expect(dockerfile).toContain(`de.vossmedien.displaypilot.hub.build="${HUB_SOFTWARE_BUILD}"`);
  });
});
