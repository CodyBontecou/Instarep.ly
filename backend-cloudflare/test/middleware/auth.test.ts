import { describe, it, expect, beforeAll } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { authMiddleware, optionalAuthMiddleware, generateToken } from "../../src/middleware/auth";

const JWT_SECRET = env.JWT_SECRET;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();

  app.get("/protected", authMiddleware, (c) => {
    const user = c.get("user");
    return c.json({ userId: user.sub, email: user.email });
  });

  app.get("/optional", optionalAuthMiddleware, (c) => {
    const user = c.get("user");
    return c.json({ userId: user?.sub ?? null });
  });

  return app;
}

// ==================== generateToken ====================

describe("generateToken", () => {
  it("generates a valid JWT string", async () => {
    const token = await generateToken(env as any, "user-1", "a@b.com", "apple");
    expect(token).toBeTruthy();
    expect(typeof token).toBe("string");
    expect(token.split(".")).toHaveLength(3);
  });

  it("includes sub and userId fields for compatibility", async () => {
    const token = await generateToken(env as any, "user-1", "a@b.com", "apple");
    const payload = JSON.parse(atob(token.split(".")[1]));
    expect(payload.sub).toBe("user-1");
    expect(payload.userId).toBe("user-1");
    expect(payload.email).toBe("a@b.com");
    expect(payload.provider).toBe("apple");
    expect(payload.type).toBe("access");
  });

  it("sets 30-day expiration", async () => {
    const token = await generateToken(env as any, "user-1");
    const payload = JSON.parse(atob(token.split(".")[1]));
    const thirtyDays = 30 * 24 * 60 * 60;
    expect(payload.exp - payload.iat).toBe(thirtyDays);
  });
});

// ==================== authMiddleware ====================

describe("authMiddleware", () => {
  it("returns 401 when no Authorization header", async () => {
    const app = createApp();
    const res = await app.request("/protected", {}, env);
    expect(res.status).toBe(401);
    const body = await res.json();
    expect(body.error).toContain("Missing");
  });

  it("returns 401 for malformed Authorization header", async () => {
    const app = createApp();
    const res = await app.request("/protected", {
      headers: { Authorization: "Basic abc123" },
    }, env);
    expect(res.status).toBe(401);
  });

  it("returns 401 for invalid token", async () => {
    const app = createApp();
    const res = await app.request("/protected", {
      headers: { Authorization: "Bearer invalid.token.here" },
    }, env);
    expect(res.status).toBe(401);
  });

  it("sets user context for valid token", async () => {
    const app = createApp();
    const token = await generateToken(env as any, "user-1", "a@b.com", "apple");
    const res = await app.request("/protected", {
      headers: { Authorization: `Bearer ${token}` },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.userId).toBe("user-1");
    expect(body.email).toBe("a@b.com");
  });

  it("supports legacy tokens with userId instead of sub", async () => {
    // Create a token manually with only userId (no sub)
    const jose = await import("jose");
    const secret = new TextEncoder().encode(JWT_SECRET);
    const legacyToken = await new jose.SignJWT({ userId: "legacy-user" })
      .setProtectedHeader({ alg: "HS256" })
      .setIssuedAt()
      .setExpirationTime("1h")
      .sign(secret);

    const app = createApp();
    const res = await app.request("/protected", {
      headers: { Authorization: `Bearer ${legacyToken}` },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.userId).toBe("legacy-user");
  });

  it("returns 401 for expired token", async () => {
    const jose = await import("jose");
    const secret = new TextEncoder().encode(JWT_SECRET);
    const expiredToken = await new jose.SignJWT({ sub: "user-1" })
      .setProtectedHeader({ alg: "HS256" })
      .setIssuedAt(Math.floor(Date.now() / 1000) - 7200)
      .setExpirationTime(Math.floor(Date.now() / 1000) - 3600)
      .sign(secret);

    const app = createApp();
    const res = await app.request("/protected", {
      headers: { Authorization: `Bearer ${expiredToken}` },
    }, env);
    expect(res.status).toBe(401);
    const body = await res.json();
    expect(body.error).toContain("expired");
  });
});

// ==================== optionalAuthMiddleware ====================

describe("optionalAuthMiddleware", () => {
  it("continues without user when no token provided", async () => {
    const app = createApp();
    const res = await app.request("/optional", {}, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.userId).toBeNull();
  });

  it("sets user when valid token provided", async () => {
    const app = createApp();
    const token = await generateToken(env as any, "opt-user", "opt@b.com");
    const res = await app.request("/optional", {
      headers: { Authorization: `Bearer ${token}` },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.userId).toBe("opt-user");
  });

  it("continues without user when invalid token provided", async () => {
    const app = createApp();
    const res = await app.request("/optional", {
      headers: { Authorization: "Bearer bad.token.here" },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.userId).toBeNull();
  });
});
