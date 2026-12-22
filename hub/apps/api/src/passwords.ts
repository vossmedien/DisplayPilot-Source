import argon2 from "argon2";
import { HubFeatureError } from "./features/errors.js";

const parameters = {
  type: argon2.argon2id,
  memoryCost: 19 * 1024,
  timeCost: 2,
  parallelism: 1,
  hashLength: 32
} as const;

export async function hashAdminPassword(password: string): Promise<string> {
  return argon2.hash(password, parameters);
}

export async function verifyAdminPassword(hash: string, password: string): Promise<boolean> {
  try {
    return await argon2.verify(hash, password);
  } catch {
    return false;
  }
}

/**
 * Argon2 deliberately consumes substantial native memory and CPU. Keep one
 * shared, fail-fast budget for every public password verification path so
 * source-address diversity cannot turn the per-IP limits into unbounded work.
 */
export class PasswordVerificationGate {
  private active = 0;

  constructor(private readonly maximumConcurrent = 4) {
    if (!Number.isSafeInteger(maximumConcurrent) || maximumConcurrent <= 0) {
      throw new Error("maximumConcurrent must be a positive safe integer");
    }
  }

  async verify(hash: string, password: string): Promise<boolean> {
    return this.execute(() => verifyAdminPassword(hash, password));
  }

  async execute<T>(operation: () => Promise<T>): Promise<T> {
    if (this.active >= this.maximumConcurrent) {
      throw new HubFeatureError(429, "password_verification_busy", { "Retry-After": "1" });
    }
    this.active += 1;
    try {
      return await operation();
    } finally {
      this.active -= 1;
    }
  }
}
