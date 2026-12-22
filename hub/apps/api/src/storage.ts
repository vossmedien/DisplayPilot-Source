import { constants } from "node:fs";
import { access, mkdir, statfs, unlink, writeFile } from "node:fs/promises";
import { isAbsolute, relative, resolve } from "node:path";
import { randomOpaqueToken } from "./security.js";
import type { MediaStorageHealth } from "./contracts.js";

export interface MediaStorage {
  readonly rootDirectory: string;
  ensureReady(): Promise<void>;
  resolveObjectPath(relativeKey: string): string;
  probe(minimumFreeBytes: number): Promise<MediaStorageHealth>;
}

export class LocalMediaStorage implements MediaStorage {
  readonly rootDirectory: string;

  constructor(directory: string) {
    this.rootDirectory = resolve(directory);
  }

  async ensureReady(): Promise<void> {
    await mkdir(this.rootDirectory, { recursive: true, mode: 0o750 });
    await access(this.rootDirectory, constants.R_OK | constants.W_OK);
  }

  resolveObjectPath(relativeKey: string): string {
    if (!relativeKey || isAbsolute(relativeKey) || relativeKey.includes("\0")) {
      throw new Error("Media object key must be a non-empty relative path");
    }
    const target = resolve(this.rootDirectory, relativeKey);
    const resolvedRelative = relative(this.rootDirectory, target);
    if (!resolvedRelative || resolvedRelative === "." || resolvedRelative.startsWith("..") || isAbsolute(resolvedRelative)) {
      throw new Error("Media object key escapes the storage root");
    }
    return target;
  }

  async probe(minimumFreeBytes: number): Promise<MediaStorageHealth> {
    await this.ensureReady();
    const probePath = this.resolveObjectPath(`.readiness-${randomOpaqueToken()}`);
    try {
      await writeFile(probePath, "displaypilot-hub-readiness\n", { flag: "wx", mode: 0o600 });
    } finally {
      await unlink(probePath).catch(() => undefined);
    }
    const stats = await statfs(this.rootDirectory, { bigint: true });
    const freeBytes = Number(stats.bavail * stats.bsize);
    const totalBytes = Number(stats.blocks * stats.bsize);
    return {
      writable: true,
      freeBytes,
      totalBytes,
      minimumFreeBytes
    };
  }
}
