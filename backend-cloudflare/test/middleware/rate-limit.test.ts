import { describe, it, expect, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env, AuthUser } from "../../src/types";
import { rateLimitMiddleware, checkRateLimit } from "../../src/middleware/rate-limit";

const kv = env.RATE_LIMIT_KV;

beforeEach(async () => {
  // KV doesn't have a clear-all, but test keys won't collide with randomized identifiers
});

// ==================== checkRateLimit ====================

describe("checkRateLimit", () => {
  it("allows first request", async () => {
    const result = await checkRateLimit(kv, `test-${crypto.randomUUID()}`, {
      windowMs: 60000,
      maxRequests: 5,
    });
    expect(result.allowed).toBe(true);
    expect(result.remaining).toBe(4);
  });

  it("decrements remaining on each call", async () => {
    const id = `test-${crypto.randomUUID()}`;
    const config = { windowMs: 60000, maxRequests: 3 };

    const r1 = await checkRateLimit(kv, id, config);
    expect(r1.remaining).toBe(2);

    const r2 = await checkRateLimit(kv, id, config);
    expect(r2.remaining).toBe(1);

    const r3 = await checkRateLimit(kv, id, config);
    expect(r3.remaining).toBe(0);
  });

  it("blocks when limit reached", async () => {
    const id = `test-${crypto.randomUUID()}`;
    const config = { windowMs: 60000, maxRequests: 2 };

    await checkRateLimit(kv, id, config);
    await checkRateLimit(kv, id, config);
    const blocked = await checkRateLimit(kv, id, config);
    expect(blocked.allowed).toBe(false);
    expect(blocked.remaining).toBe(0);
  });

  it("uses keyPrefix to separate namespaces", async () => {
    const id = `test-${crypto.randomUUID()}`;
    const config1 = { windowMs: 60000, maxRequests: 1, keyPrefix: "api" };
    const config2 = { windowMs: 60000, maxRequests: 1, keyPrefix: "auth" };

    await checkRateLimit(kv, id, config1);
    const r = await checkRateLimit(kv, id, config2);
    expect(r.allowed).toBe(true); // different prefix = different bucket
  });
});

// ==================== rateLimitMiddleware ====================

describe("rateLimitMiddleware", () => {
  function createApp(maxRequests: number) {
    const app = new Hono<{ Bindings: Env }>();

    // Fake user context for testing
    app.use("*", async (c, next) => {
      c.set("user", { sub: `mw-test-${crypto.randomUUID()}` } as AuthUser);
      await next();
    });

    app.get(
      "/limited",
      rateLimitMiddleware({ windowMs: 60000, maxRequests }),
      (c) => c.json({ ok: true })
    );

    return app;
  }

  it("allows requests under limit", async () => {
    const app = createApp(5);
    const res = await app.request("/limited", {}, env);
    expect(res.status).toBe(200);
    expect(res.headers.get("X-RateLimit-Limit")).toBe("5");
  });

  it("returns 429 when limit exceeded", async () => {
    const app = new Hono<{ Bindings: Env }>();
    const userId = `mw-fixed-${crypto.randomUUID()}`;

    app.use("*", async (c, next) => {
      c.set("user", { sub: userId } as AuthUser);
      await next();
    });

    app.get(
      "/limited",
      rateLimitMiddleware({ windowMs: 60000, maxRequests: 2 }),
      (c) => c.json({ ok: true })
    );

    await app.request("/limited", {}, env);
    await app.request("/limited", {}, env);
    const res = await app.request("/limited", {}, env);
    expect(res.status).toBe(429);
    expect(res.headers.get("Retry-After")).toBeTruthy();
  });
});
