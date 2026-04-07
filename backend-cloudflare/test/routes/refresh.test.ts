import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { refreshRoute } from "../../src/routes/refresh";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.post("/api/refresh", refreshRoute);
  return app;
}

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("POST /api/refresh", () => {
  it("returns 401 without auth token", async () => {
    const app = createApp();
    const res = await app.request("/api/refresh", { method: "POST" }, env);
    expect(res.status).toBe(401);
  });

  it("returns new token for valid user", async () => {
    const app = createApp();
    const { id } = await createTestUser(db, { id: "refresh-user", email: "r@test.com" });
    const token = await generateTestToken(id, "r@test.com");

    const res = await app.request("/api/refresh", {
      method: "POST",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.token).toBeTruthy();
    expect(body.user.id).toBe("refresh-user");
    expect(body.user.email).toBe("r@test.com");
    expect(body.user.tier).toBe("free");
  });

  it("returns 404 when user has been deleted", async () => {
    const app = createApp();
    const token = await generateTestToken("deleted-user", "d@test.com");

    const res = await app.request("/api/refresh", {
      method: "POST",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(404);
    const body = await res.json();
    expect(body.error).toContain("not found");
  });
});
