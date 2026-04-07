import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { cronHandler } from "../../src/routes/cron";
import { updateUserCredits } from "../../src/lib/database";
import { applyMigrations, cleanDatabase, createTestUser } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.post("/api/cron/reset-credits", cronHandler);
  return app;
}

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("POST /api/cron/reset-credits", () => {
  it("returns 401 without cron secret", async () => {
    const app = createApp();
    const res = await app.request("/api/cron/reset-credits", { method: "POST" }, env);
    expect(res.status).toBe(401);
  });

  it("succeeds with valid cron secret", async () => {
    const app = createApp();
    const res = await app.request("/api/cron/reset-credits", {
      method: "POST",
      headers: { "x-cron-secret": "test-cron-secret" },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.success).toBe(true);
    expect(body.usersReset).toBe(0);
  });

  it("resets stale users", async () => {
    const app = createApp();
    const { id } = await createTestUser(db, { id: "cron-user" });
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: "2020-01-01" });

    const res = await app.request("/api/cron/reset-credits", {
      method: "POST",
      headers: { "x-cron-secret": "test-cron-secret" },
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.usersReset).toBe(1);
  });
});
