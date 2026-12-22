interface RateLimitEntry {
  count: number;
  resetAt: number;
}

export interface RateLimitDecision {
  allowed: boolean;
  limit: number;
  remaining: number;
  resetAt: number;
}

export function boundedRateLimitRouteKey(routeURL: unknown): string {
  if (typeof routeURL !== "string"
      || routeURL.length > 160
      || !/^\/v[12]\/[A-Za-z0-9_/*:.-]+$/.test(routeURL)) {
    return "_unmatched";
  }
  return routeURL;
}

export class FixedWindowRateLimiter {
  private readonly entries = new Map<string, RateLimitEntry>();

  constructor(
    private readonly limit: number,
    private readonly windowMilliseconds: number,
    private readonly now: () => number = Date.now,
    private readonly maximumEntries = 10_000
  ) {}

  consume(key: string): RateLimitDecision {
    const now = this.now();
    let entry = this.entries.get(key);
    if (entry?.resetAt !== undefined && entry.resetAt <= now) {
      this.entries.delete(key);
      entry = undefined;
    }
    if (!entry) {
      if (this.entries.size >= this.maximumEntries) this.prune(now);
      if (this.entries.size >= this.maximumEntries) {
        // The limiter is an abuse-control boundary, not a global availability
        // lock. Once the bounded map is full, admitting a new client must not
        // fail closed for every previously unseen address until the window
        // expires. Evict the least-recently-used bucket while keeping memory
        // strictly bounded instead.
        const leastRecentlyUsedKey = this.entries.keys().next().value as string | undefined;
        if (leastRecentlyUsedKey !== undefined) this.entries.delete(leastRecentlyUsedKey);
      }
      entry = { count: 0, resetAt: now + this.windowMilliseconds };
      this.entries.set(key, entry);
    } else {
      // Map iteration order doubles as the bounded LRU queue. Refreshing the
      // active key protects legitimate hot buckets from unrelated address
      // spray without allocating auxiliary attacker-controlled state.
      this.entries.delete(key);
      this.entries.set(key, entry);
    }
    entry.count += 1;
    return {
      allowed: entry.count <= this.limit,
      limit: this.limit,
      remaining: Math.max(this.limit - entry.count, 0),
      resetAt: entry.resetAt
    };
  }

  private prune(now: number): void {
    for (const [key, entry] of this.entries) {
      if (entry.resetAt <= now) this.entries.delete(key);
    }
  }
}
