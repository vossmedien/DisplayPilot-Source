import type { FastifyRequest } from "fastify";

export function privacySafeRouteTemplate(request: FastifyRequest): string {
  if (request.is404) return "unmatched";
  const route = request.routeOptions.url;
  if (!route || route.length > 256) return "unknown";
  return route.split("?", 1)[0] || "unknown";
}

export function privacySafeErrorType(error: unknown): string {
  const candidate = error instanceof Error ? error.name : "UnknownError";
  return /^[A-Za-z][A-Za-z0-9_.-]{0,63}$/.test(candidate) ? candidate : "Error";
}
