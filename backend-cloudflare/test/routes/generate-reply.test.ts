import { describe, it, expect, beforeAll, beforeEach, vi } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { updateUserCredits } from "../../src/lib/database";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

// Mock the LLM providers module
vi.mock("../../src/lib/llm-providers", () => ({
  generateReply: vi.fn().mockResolvedValue({
    reply: "Thanks for the comment!",
    provider: "gemini",
  }),
  getDefaultProvider: vi.fn().mockReturnValue("gemini"),
}));

// Import AFTER mocking
import { generateReplyRoute } from "../../src/routes/generate-reply";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.post("/api/generate-reply", generateReplyRoute);
  return app;
}

let userId: string;
let token: string;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
  const user = await createTestUser(db, { id: "gen-user", email: "g@test.com" });
  userId = user.id;
  token = await generateTestToken(userId, "g@test.com");
});

describe("POST /api/generate-reply", () => {
  it("returns 401 without auth", async () => {
    const app = createApp();
    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ comment: "Nice!" }),
    }, env);
    expect(res.status).toBe(401);
  });

  it("returns 400 when comment is missing", async () => {
    const app = createApp();
    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({}),
    }, env);
    expect(res.status).toBe(400);
  });

  it("returns 400 when comment is too long", async () => {
    const app = createApp();
    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ comment: "x".repeat(10001) }),
    }, env);
    expect(res.status).toBe(400);
  });

  it("generates a reply and deducts credit", async () => {
    const app = createApp();
    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ comment: "Great video!" }),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.reply).toBe("Thanks for the comment!");
    expect(body.provider).toBe("gemini");
    expect(body.dailyFreeUsed).toBe(1);
    expect(body.hasCredits).toBe(true);
  });

  it("returns 402 when no credits available", async () => {
    const app = createApp();
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, userId, { daily_free_used: 3, daily_reset_date: today, credit_balance: 0 });

    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ comment: "No credits!" }),
    }, env);
    expect(res.status).toBe(402);
    const body = await res.json();
    expect(body.code).toBe("NO_CREDITS");
  });

  it("uses paid credits after free credits exhausted", async () => {
    const app = createApp();
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, userId, { daily_free_used: 3, daily_reset_date: today, credit_balance: 10 });

    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ comment: "Paid reply" }),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.creditBalance).toBe(9);
  });

  it("includes legacy usage object in response", async () => {
    const app = createApp();
    const res = await app.request("/api/generate-reply", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ comment: "Check usage format" }),
    }, env);
    const body = await res.json();
    expect(body.usage).toBeDefined();
    expect(body.usage.usageCount).toBeDefined();
    expect(body.usage.usageLimit).toBeDefined();
    expect(body.usage.remainingRequests).toBeDefined();
  });
});
