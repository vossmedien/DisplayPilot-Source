import { isIP } from "node:net";

interface ParseOptions {
  production: boolean;
  single?: boolean;
}

function isPublicDNSName(hostname: string): boolean {
  if (hostname.length > 253 || !hostname.includes(".")) return false;
  return hostname.split(".").every((label) => /^(?!-)[a-z0-9-]{1,63}(?<!-)$/.test(label));
}

function splitList(value: string, single = false): string[] {
  const entries = (single ? [value] : value.split(",")).map((entry) => entry.trim()).filter(Boolean);
  if (entries.length === 0 || (single && entries.length !== 1)) throw new Error("At least one value is required");
  return [...new Set(entries)];
}

export function canonicalPublicOrigin(value: string, options: { production: boolean }): string {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new Error(`Invalid public origin: ${value}`);
  }
  if (url.username || url.password || url.pathname !== "/" || url.search || url.hash) {
    throw new Error(`Public origins cannot contain credentials, paths, queries, or fragments: ${value}`);
  }
  if (!url.hostname || url.hostname.endsWith(".")) throw new Error(`Invalid public origin host: ${value}`);
  if (options.production) {
    if (url.protocol !== "https:") throw new Error(`Production public origins must use HTTPS: ${value}`);
    if (url.port) throw new Error(`Production public origins cannot use a non-default port: ${value}`);
    if (isIP(url.hostname) !== 0 || !isPublicDNSName(url.hostname)) {
      throw new Error(`Production public origins require a public DNS host: ${value}`);
    }
  } else if (!["http:", "https:"].includes(url.protocol)) {
    throw new Error(`Public origins must use HTTP or HTTPS: ${value}`);
  }
  return url.origin.toLowerCase();
}

export function parsePublicOrigins(value: string, options: ParseOptions): string[] {
  return splitList(value, options.single).map((entry) => canonicalPublicOrigin(entry, options));
}

export function canonicalAllowedHost(value: string, options: { production: boolean }): string {
  if (value.includes(",") || value.includes("/") || value.includes("@") || value.endsWith(".")) {
    throw new Error(`Invalid allowed host: ${value}`);
  }
  let url: URL;
  try {
    url = new URL(`https://${value}`);
  } catch {
    throw new Error(`Invalid allowed host: ${value}`);
  }
  if (url.pathname !== "/" || url.search || url.hash || !url.hostname) throw new Error(`Invalid allowed host: ${value}`);
  if (options.production && (url.port || isIP(url.hostname) !== 0 || !isPublicDNSName(url.hostname))) {
    throw new Error(`Production allowed hosts require public DNS without a non-default port: ${value}`);
  }
  return url.host.toLowerCase();
}

export function parseAllowedHosts(value: string, options: { production: boolean }): string[] {
  return splitList(value).map((entry) => canonicalAllowedHost(entry, options));
}

export interface RequestAuthorityPolicy {
  allowedHosts: readonly string[];
  allowedOrigins: readonly string[];
}

export type RequestAuthorityResult = { allowed: true } | { allowed: false; error: "host_not_allowed" | "origin_not_allowed" };

export function validateRequestAuthority(
  headers: { host?: string; origin?: string },
  policy: RequestAuthorityPolicy
): RequestAuthorityResult {
  let host: string;
  try {
    host = canonicalAllowedHost(headers.host ?? "", { production: false });
  } catch {
    return { allowed: false, error: "host_not_allowed" };
  }
  if (!policy.allowedHosts.includes(host)) return { allowed: false, error: "host_not_allowed" };
  if (headers.origin !== undefined) {
    let origin: string;
    try {
      origin = canonicalPublicOrigin(headers.origin, { production: false });
    } catch {
      return { allowed: false, error: "origin_not_allowed" };
    }
    if (!policy.allowedOrigins.includes(origin)) return { allowed: false, error: "origin_not_allowed" };
  }
  return { allowed: true };
}
