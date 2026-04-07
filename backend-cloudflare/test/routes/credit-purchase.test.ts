import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { creditPurchaseRoute } from "../../src/routes/credit-purchase";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.post("/api/credit-purchase", creditPurchaseRoute);
  return app;
}

let userId: string;
let token: string;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
  const user = await createTestUser(db, { id: "purchase-user" });
  userId = user.id;
  token = await generateTestToken(userId);
});

describe("POST /api/credit-purchase", () => {
  it("returns 401 without auth", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ transactionId: "txn-1", productId: "credits_50" }),
    }, env);
    expect(res.status).toBe(401);
  });

  it("returns 400 when transactionId is missing", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ productId: "credits_50" }),
    }, env);
    expect(res.status).toBe(400);
  });

  it("returns 400 when productId is missing", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ transactionId: "txn-1" }),
    }, env);
    expect(res.status).toBe(400);
  });

  it("returns 400 for invalid product id", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({ transactionId: "txn-1", productId: "credits_999" }),
    }, env);
    expect(res.status).toBe(400);
    const body = await res.json();
    expect(body.error).toContain("Invalid");
  });

  it("processes a valid 50-credit purchase", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({
        transactionId: "txn-50",
        productId: "credits_50",
        receiptData: "receipt",
      }),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.success).toBe(true);
    expect(body.creditsAdded).toBe(50);
    expect(body.creditBalance).toBe(50);
  });

  it("processes a valid 1000-credit purchase", async () => {
    const app = createApp();
    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: JSON.stringify({
        transactionId: "txn-1000",
        productId: "credits_1000",
        receiptData: "receipt",
      }),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.creditsAdded).toBe(1000);
    expect(body.creditBalance).toBe(1000);
  });

  it("returns 409 for duplicate transaction", async () => {
    const app = createApp();
    const purchaseBody = JSON.stringify({
      transactionId: "txn-dup",
      productId: "credits_50",
      receiptData: "receipt",
    });

    await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: purchaseBody,
    }, env);

    const res = await app.request("/api/credit-purchase", {
      method: "POST",
      headers: authHeaders(token),
      body: purchaseBody,
    }, env);
    expect(res.status).toBe(409);
  });
});
