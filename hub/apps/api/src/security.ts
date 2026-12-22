import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

export function randomOpaqueToken(): string {
  return randomBytes(32).toString("base64url");
}

export function hashOpaqueToken(token: string): string {
  return createHash("sha256").update(token, "utf8").digest("hex");
}

export function secureTokenEqual(first: string | undefined, second: string | undefined): boolean {
  if (!first || !second) return false;
  const left = Buffer.from(first, "utf8");
  const right = Buffer.from(second, "utf8");
  return left.length === right.length && timingSafeEqual(left, right);
}

export function normalizeAdminEmail(value: string): string {
  return value.trim().toLocaleLowerCase("en-US");
}
