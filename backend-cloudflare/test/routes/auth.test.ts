import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { authRoutes } from "../../src/routes/auth";
import { applyMigrations, cleanDatabase, createTestUser } from "../helpers/setup";

const db = env.DB;

// Full app with auth route mounted at correct path
function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.route("/api/auth", authRoutes);
  return app;
}

function postAuth(app: Hono<{ Bindings: Env }>, body: Record<string, unknown>) {
  return app.request("/api/auth", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  }, env);
}

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("POST /api/auth", () => {
  it("returns 400 when identityToken is missing", async () => {
    const app = createApp();
    const res = await postAuth(app, { provider: "apple" });
    expect(res.status).toBe(400);
    const body = await res.json();
    expect(body.error).toContain("identityToken");
  });

  it("returns 400 when identityToken is not a string", async () => {
    const app = createApp();
    const res = await postAuth(app, { identityToken: 123, provider: "apple" });
    expect(res.status).toBe(400);
  });

  it("returns 401 when Apple token is invalid", async () => {
    const app = createApp();
    const res = await postAuth(app, { identityToken: "invalid.apple.token", provider: "apple" });
    expect(res.status).toBe(401);
    const body = await res.json();
    expect(body.error).toBe("Authentication failed");
    expect(body.message).toContain("Apple");
  });

  it("returns 401 when Google token is invalid", async () => {
    const app = createApp();
    const res = await postAuth(app, { identityToken: "invalid.google.token", provider: "google" });
    expect(res.status).toBe(401);
    const body = await res.json();
    expect(body.message).toContain("Google");
  });

  it("defaults to apple provider when none specified", async () => {
    const app = createApp();
    const res = await postAuth(app, { identityToken: "some.token.here" });
    // Will fail with 401 (invalid token) but the message should say "Apple"
    expect(res.status).toBe(401);
    const body = await res.json();
    expect(body.message).toContain("Apple");
  });

  it("does not accept email provider", async () => {
    const app = createApp();
    const res = await postAuth(app, { identityToken: "some.token", provider: "email" });
    // Email auth is not supported — falls through to Apple, which will fail
    expect(res.status).toBe(401);
  });
});
