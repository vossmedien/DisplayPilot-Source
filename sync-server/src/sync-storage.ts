import { randomUUID } from "node:crypto";
import { mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join, resolve, sep } from "node:path";

export interface SyncBlobStore {
  put(groupIncarnationID: string, payload: Buffer): Promise<string>;
  get(key: string): Promise<Buffer>;
  delete(key: string): Promise<void>;
  deleteGroup(groupIncarnationID: string): Promise<void>;
}

export class FileSyncBlobStore implements SyncBlobStore {
  private readonly root: string;

  constructor(root: string) {
    this.root = resolve(root);
  }

  async put(groupIncarnationID: string, payload: Buffer): Promise<string> {
    const incarnation = safeUUID(groupIncarnationID);
    const directory = this.path(incarnation);
    await mkdir(directory, { recursive: true, mode: 0o700 });
    const name = `${randomUUID()}.ciphertext`;
    const key = `${incarnation}/${name}`;
    await writeFile(this.path(key), payload, { mode: 0o600, flag: "wx" });
    return key;
  }

  async get(key: string): Promise<Buffer> {
    return readFile(this.path(safeKey(key)));
  }

  async delete(key: string): Promise<void> {
    await rm(this.path(safeKey(key)), { force: true });
  }

  async deleteGroup(groupIncarnationID: string): Promise<void> {
    await rm(this.path(safeUUID(groupIncarnationID)), { recursive: true, force: true });
  }

  private path(relative = ""): string {
    const candidate = resolve(join(this.root, relative));
    if (candidate !== this.root && !candidate.startsWith(`${this.root}${sep}`)) {
      throw new Error("sync blob path escaped its private root");
    }
    return candidate;
  }
}

export class MemorySyncBlobStore implements SyncBlobStore {
  private readonly values = new Map<string, Buffer>();

  async put(groupIncarnationID: string, payload: Buffer): Promise<string> {
    const key = `${safeUUID(groupIncarnationID)}/${randomUUID()}.ciphertext`;
    this.values.set(key, Buffer.from(payload));
    return key;
  }

  async get(key: string): Promise<Buffer> {
    const value = this.values.get(safeKey(key));
    if (!value) throw new Error("sync blob missing");
    return Buffer.from(value);
  }

  async delete(key: string): Promise<void> {
    this.values.delete(safeKey(key));
  }

  async deleteGroup(groupIncarnationID: string): Promise<void> {
    const prefix = `${safeUUID(groupIncarnationID)}/`;
    for (const key of this.values.keys()) if (key.startsWith(prefix)) this.values.delete(key);
  }

  snapshot(): ReadonlyMap<string, Buffer> {
    return new Map([...this.values].map(([key, value]) => [key, Buffer.from(value)]));
  }
}

function safeUUID(value: string): string {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)) {
    throw new Error("invalid sync group identifier");
  }
  return value.toLowerCase();
}

function safeKey(value: string): string {
  if (!/^[0-9a-f-]{36}\/[0-9a-f-]{36}\.ciphertext$/i.test(value)) {
    throw new Error("invalid sync blob key");
  }
  return value.toLowerCase();
}
