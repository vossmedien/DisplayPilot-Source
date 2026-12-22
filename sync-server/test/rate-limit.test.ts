import { describe, expect, it } from "vitest";
import { FixedWindowRateLimiter, boundedRateLimitRouteKey } from "../src/rate-limit.js";

describe("bounded fixed-window rate limiting", () => {
  it("rejects excess requests and resets after the bounded window", () => {
    let now = 1_000;
    const limiter = new FixedWindowRateLimiter(2, 5_000, () => now);
    expect(limiter.consume("client")).toMatchObject({ allowed: true, remaining: 1 });
    expect(limiter.consume("client")).toMatchObject({ allowed: true, remaining: 0 });
    expect(limiter.consume("client")).toMatchObject({ allowed: false, remaining: 0 });
    now += 5_000;
    expect(limiter.consume("client")).toMatchObject({ allowed: true, remaining: 1 });
  });

  it("evicts the least-recently-used bucket instead of denying every unseen client", () => {
    let now = 1_000;
    const limiter = new FixedWindowRateLimiter(1, 60_000, () => now, 2);

    expect(limiter.consume("client-a").allowed).toBe(true);
    expect(limiter.consume("client-b").allowed).toBe(true);
    expect(limiter.consume("client-a").allowed).toBe(false);

    // The bounded map is full. A fresh client is still admitted and the hot
    // bucket remains protected, so address spray cannot turn capacity into a
    // process-wide fail-closed window.
    expect(limiter.consume("client-c").allowed).toBe(true);
    expect(limiter.consume("client-a").allowed).toBe(false);
    expect(limiter.consume("client-b").allowed).toBe(true);

    now += 60_001;
    expect(limiter.consume("client-a").allowed).toBe(true);
  });

  it("bounds attacker-controlled route-key inputs", () => {
    expect(boundedRateLimitRouteKey("/v2/not-a-real-route-a")).toBe("/v2/not-a-real-route-a");
    expect(boundedRateLimitRouteKey("/v2/a?unbounded=1")).toBe("_unmatched");
    expect(boundedRateLimitRouteKey(`/v2/${"a".repeat(200)}`)).toBe("_unmatched");
    expect(boundedRateLimitRouteKey(undefined)).toBe("_unmatched");
  });
});
