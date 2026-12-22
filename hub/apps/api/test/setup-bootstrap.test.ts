import { access, mkdtemp, readFile, rm, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { prepareSetupBootstrap } from "../src/setup-bootstrap.js";

const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("one-time setup bootstrap", () => {
  it("persists one restricted token across restarts and consumes it after setup", async () => {
    const root = await mkdtemp(join(tmpdir(), "displaypilot-setup-bootstrap-"));
    temporaryDirectories.push(root);
    const tokenFile = join(root, ".bootstrap", "setup-token");

    const first = await prepareSetupBootstrap(tokenFile, false);
    const rawToken = (await readFile(tokenFile, "utf8")).trim();
    expect(rawToken).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(first.verify(rawToken)).toBe(true);
    expect(first.verify("synthetic-invalid-bootstrap-token-00000001")).toBe(false);
    expect((await stat(tokenFile)).mode & 0o777).toBe(0o600);

    const restarted = await prepareSetupBootstrap(tokenFile, false);
    expect(restarted.verify(rawToken)).toBe(true);
    await restarted.consume();
    await expect(access(tokenFile)).rejects.toThrow();
  });
});
