import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { LocalMediaStorage } from "../src/storage.js";

const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(temporaryDirectories.splice(0).map((directory) =>
    rm(directory, { recursive: true, force: true })
  ));
});

describe("local media storage boundary", () => {
  it("creates and probes a writable media root with free-space data", async () => {
    const directory = await mkdtemp(join(tmpdir(), "displaypilot-hub-storage-"));
    temporaryDirectories.push(directory);
    const storage = new LocalMediaStorage(join(directory, "media"));

    await storage.ensureReady();
    const health = await storage.probe(1);

    expect(health.writable).toBe(true);
    expect(health.freeBytes).toBeGreaterThan(0);
    expect(health.totalBytes).toBeGreaterThanOrEqual(health.freeBytes);
    expect(health.minimumFreeBytes).toBe(1);
    expect(storage.resolveObjectPath("objects/01/sample.bin")).toBe(
      join(directory, "media", "objects", "01", "sample.bin")
    );
  });

  it("rejects absolute, empty, root-aliasing, NUL, and escaping object keys", async () => {
    const directory = await mkdtemp(join(tmpdir(), "displaypilot-hub-storage-"));
    temporaryDirectories.push(directory);
    const storage = new LocalMediaStorage(directory);

    expect(() => storage.resolveObjectPath("")).toThrow("non-empty relative path");
    expect(() => storage.resolveObjectPath("/etc/passwd")).toThrow("non-empty relative path");
    expect(() => storage.resolveObjectPath(".")).toThrow("escapes the storage root");
    expect(() => storage.resolveObjectPath("objects/..")).toThrow("escapes the storage root");
    expect(() => storage.resolveObjectPath("../outside")).toThrow("escapes the storage root");
    expect(() => storage.resolveObjectPath("object\0name")).toThrow("non-empty relative path");
  });
});
