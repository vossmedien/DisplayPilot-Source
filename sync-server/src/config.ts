import { z } from "zod";
import { parseAllowedHosts, parsePublicOrigins } from "./origin-policy.js";

const integer = (fallback: number) => z.coerce.number().int().positive().default(fallback);
const emptyAsUndefined = (value: unknown) => (typeof value === "string" && value.trim() === "" ? undefined : value);

const rawSchema = z.object({
  DATABASE_URL: z.string().min(1),
  // Visible ASCII only, so the value survives an HTTP header unchanged.
  RELAY_ACCESS_TOKEN: z.preprocess(
    emptyAsUndefined,
    z.string().regex(/^[\x21-\x7e]{16,512}$/, "RELAY_ACCESS_TOKEN must be 16 to 512 visible ASCII characters").optional()
  ),
  RELAY_ALLOW_OPEN: z.preprocess(emptyAsUndefined, z.enum(["0", "1"]).default("0"))
    .transform((value) => value === "1"),
  PUBLIC_URL: z.string().min(1),
  ALLOWED_HOSTS: z.preprocess(emptyAsUndefined, z.string().optional()),
  TRUSTED_PROXIES: z.preprocess(emptyAsUndefined, z.string().default("127.0.0.1/8")),
  RATE_LIMIT_MAX: integer(120),
  RATE_LIMIT_WINDOW_SECONDS: integer(60),
  SYNC_GROUP_QUOTA_BYTES: integer(512 * 1024 * 1024),
  SYNC_MAX_RECORD_BYTES: integer(32 * 1024 * 1024),
  SYNC_REQUEST_MAX_BYTES: integer(48 * 1024 * 1024),
  SYNC_MAX_RECORDS: integer(100_000),
  SYNC_MAX_IDEMPOTENCY_KEYS: integer(10_000),
  SYNC_IDEMPOTENCY_TTL_HOURS: integer(24),
  SYNC_PAIRING_TTL_SECONDS: integer(600),
  SYNC_BLOB_DIRECTORY: z.string().default("./.sync-blobs"),
  PORT: integer(3000)
});

type RawConfig = z.infer<typeof rawSchema>;

export type AppConfig = Omit<RawConfig, "PUBLIC_URL" | "ALLOWED_HOSTS" | "TRUSTED_PROXIES"> & {
  PUBLIC_URL: string;
  ALLOWED_HOSTS: readonly string[];
  TRUSTED_PROXIES: readonly string[];
};

export function readConfig(overrides: Record<string, string | undefined> = {}): AppConfig {
  const raw = rawSchema.parse({ ...process.env, ...overrides });
  if (!raw.RELAY_ACCESS_TOKEN && !raw.RELAY_ALLOW_OPEN) {
    throw new Error(
      "RELAY_ACCESS_TOKEN is not set. Set it, or set RELAY_ALLOW_OPEN=1 to let anyone who reaches this server create sync groups."
    );
  }
  if (raw.SYNC_MAX_RECORD_BYTES > raw.SYNC_REQUEST_MAX_BYTES
      || raw.SYNC_MAX_RECORD_BYTES > raw.SYNC_GROUP_QUOTA_BYTES
      || raw.SYNC_REQUEST_MAX_BYTES > 64 * 1024 * 1024
      || raw.SYNC_MAX_RECORDS < 1_000
      || raw.SYNC_MAX_RECORDS > 1_000_000
      || raw.SYNC_MAX_IDEMPOTENCY_KEYS < 100
      || raw.SYNC_MAX_IDEMPOTENCY_KEYS > 100_000
      || raw.SYNC_IDEMPOTENCY_TTL_HOURS > 168
      || raw.SYNC_PAIRING_TTL_SECONDS < 60
      || raw.SYNC_PAIRING_TTL_SECONDS > 3_600) {
    throw new Error("SYNC limits or pairing TTL are outside the supported safety bounds");
  }
  const publicURL = parsePublicOrigins(raw.PUBLIC_URL, { production: false, single: true })[0]!;
  const allowedHosts = [
    new URL(publicURL).host.toLowerCase(),
    ...(raw.ALLOWED_HOSTS ? parseAllowedHosts(raw.ALLOWED_HOSTS, { production: false }) : [])
  ];
  return {
    ...raw,
    PUBLIC_URL: publicURL,
    ALLOWED_HOSTS: [...new Set(allowedHosts)],
    TRUSTED_PROXIES: raw.TRUSTED_PROXIES.split(",").map((value) => value.trim()).filter(Boolean)
  };
}
