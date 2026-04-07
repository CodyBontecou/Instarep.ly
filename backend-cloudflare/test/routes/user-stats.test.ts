import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { userStatsRoute } from "../../src/routes/user-stats";
import { updateUserCredits } from "../../src/lib/database";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.get("/api/user-stats", userStatsRoute);
  return app;
}

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("GET /api/user-stats", () => {
  it("returns 401 without auth", async () => {
    const app = createApp();
    const res = await app.request("/api/user-stats", {}, env);
    expect(res.status).toBe(401);
  });

  it("returns credit stats for new user", async () => {
    const app = createApp();
    const { id } = await createTestUser(db, { id: "stats-user" });
    const token = await generateTestToken(id);

    const res = await app.request("/api/user-stats", {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();

    // iOS UserUsageStats fields
    expect(body.creditBalance).toBe(0);
    expect(body.dailyFreeUsed).toBe(0);
    expect(body.dailyFreeLimit).toBe(3);
    expect(body.dailyResetAt).toBeGreaterThan(0);
    expect(body.totalUsedToday).toBe(0);
    expect(body.hasCredits).toBe(true);

    // Computed fields
    expect(body.dailyFreeRemaining).toBe(3);
    expect(body.totalAvailable).toBe(3);

    // Legacy fields
    expect(body.tier).toBe("free");
  });

  it("reflects purchased credits", async () => {
    const app = createApp();
    const { id } = await createTestUser(db, { id: "paid-user" });
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { credit_balance: 50, daily_free_used: 2, daily_reset_date: today });
    const token = await generateTestToken(id);

    const res = await app.request("/api/user-stats", {
      headers: authHeaders(token),
    }, env);
    const body = await res.json();
    expect(body.creditBalance).toBe(50);
    expect(body.dailyFreeUsed).toBe(2);
    expect(body.dailyFreeRemaining).toBe(1);
    expect(body.totalAvailable).toBe(51);
  });

  it("auto-creates user if they dont exist (migration)", async () => {
    const app = createApp();
    const token = await generateTestToken("new-migrated-user", "m@test.com");

    const res = await app.request("/api/user-stats", {
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.dailyFreeLimit).toBe(3);
  });
});
