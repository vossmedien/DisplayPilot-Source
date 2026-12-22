import { createHash, timingSafeEqual } from "node:crypto";
import type { FastifyReply, FastifyRequest } from "fastify";
import type { AppConfig } from "./config.js";

export const relayTokenHeader = "x-displaypilot-relay-token";

// Both sides are hashed first, so the comparison takes the same time whatever the
// supplied length is. Neither value is ever logged.
export function relayTokenMatches(supplied: string | string[] | undefined, expected: string): boolean {
  if (typeof supplied !== "string") return false;
  return timingSafeEqual(digest(supplied), digest(expected));
}

/** Route `onRequest` hook for requests that no device signature can authorise yet. */
export function requireRelayToken(config: Pick<AppConfig, "RELAY_ACCESS_TOKEN">) {
  return async (request: FastifyRequest, reply: FastifyReply) => {
    // Without a token the config only loads with RELAY_ALLOW_OPEN=1.
    if (!config.RELAY_ACCESS_TOKEN) return;
    const supplied = request.headers[relayTokenHeader];
    if (supplied === undefined) return reply.code(401).send({ error: "relay_token_required" });
    if (!relayTokenMatches(supplied, config.RELAY_ACCESS_TOKEN)) {
      return reply.code(401).send({ error: "relay_token_invalid" });
    }
  };
}

function digest(value: string): Buffer {
  return createHash("sha256").update(value, "utf8").digest();
}
