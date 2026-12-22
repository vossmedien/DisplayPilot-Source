import { constants } from "node:fs";
import { chmod, mkdir, open, rm } from "node:fs/promises";
import { dirname } from "node:path";
import { hashOpaqueToken, randomOpaqueToken, secureTokenEqual } from "./security.js";

export interface SetupBootstrap {
  verify(rawToken: string): boolean;
  consume(): Promise<void>;
}

export function setupBootstrapFromToken(
  rawToken: string,
  consume: () => Promise<void> = async () => undefined
): SetupBootstrap {
  if (rawToken.length < 32 || rawToken.length > 256) {
    throw new Error("Setup bootstrap token must contain 32 to 256 characters");
  }
  const expectedHash = hashOpaqueToken(rawToken);
  return {
    verify(candidate) {
      if (candidate.length < 32 || candidate.length > 256) return false;
      return secureTokenEqual(hashOpaqueToken(candidate), expectedHash);
    },
    consume
  };
}

export async function prepareSetupBootstrap(
  tokenFile: string,
  setupComplete: boolean
): Promise<SetupBootstrap> {
  if (setupComplete) {
    await rm(tokenFile, { force: true });
    return setupBootstrapFromToken("disabled-after-setup-token-value", async () => undefined);
  }

  await mkdir(dirname(tokenFile), { recursive: true, mode: 0o700 });
  await chmod(dirname(tokenFile), 0o700);
  let rawToken: string;
  try {
    rawToken = await readTokenFile(tokenFile);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    rawToken = randomOpaqueToken();
    try {
      const handle = await open(tokenFile, "wx", 0o600);
      try {
        await handle.writeFile(`${rawToken}\n`, "utf8");
        await handle.sync();
      } finally {
        await handle.close();
      }
    } catch (createError) {
      if ((createError as NodeJS.ErrnoException).code !== "EEXIST") throw createError;
      rawToken = await readTokenFile(tokenFile);
    }
  }
  return setupBootstrapFromToken(rawToken, async () => {
    await rm(tokenFile, { force: true });
  });
}

async function readTokenFile(tokenFile: string): Promise<string> {
  const handle = await open(tokenFile, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const metadata = await handle.stat();
    if (!metadata.isFile() || metadata.size < 32 || metadata.size > 257) {
      throw new Error("Setup bootstrap token file is invalid");
    }
    await handle.chmod(0o600);
    const rawToken = (await handle.readFile("utf8")).trim();
    if (rawToken.length < 32 || rawToken.length > 256 || /\s/.test(rawToken)) {
      throw new Error("Setup bootstrap token file is invalid");
    }
    return rawToken;
  } finally {
    await handle.close();
  }
}
