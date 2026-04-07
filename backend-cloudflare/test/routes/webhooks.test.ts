import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { webhookRoutes } from "../../src/routes/webhooks";
import { getUserCredits } from "../../src/lib/database";
import { addPurchasedCredits } from "../../src/lib/credit-system";
import { applyMigrations, cleanDatabase, createTestUser } from "../helpers/setup";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.route("/api/webhooks", webhookRoutes);
  return app;
}

/**
 * Create a fake JWS payload (header.payload.signature)
 */
function fakeJWS(payload: Record<string, unknown>): string {
  const header = btoa(JSON.stringify({ alg: "ES256" }));
  const body = btoa(JSON.stringify(payload));
  return `${header}.${body}.fake-signature`;
}

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("POST /api/webhooks/apple", () => {
  it("returns 400 when signedPayload is missing", async () => {
    const app = createApp();
    const res = await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({}),
    }, env);
    expect(res.status).toBe(400);
  });

  it("returns 400 for invalid JWS format", async () => {
    const app = createApp();
    const res = await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signedPayload: "not-a-jws" }),
    }, env);
    expect(res.status).toBe(400);
  });

  it("handles ONE_TIME_CHARGE and adds credits", async () => {
    const app = createApp();
    const { id: userId } = await createTestUser(db, { id: "webhook-user" });

    const transactionPayload = fakeJWS({
      transactionId: "txn-webhook-1",
      productId: "credits_50",
      appAccountToken: userId,
    });

    const signedPayload = fakeJWS({
      notificationType: "ONE_TIME_CHARGE",
      data: { signedTransactionInfo: transactionPayload },
    });

    const res = await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signedPayload }),
    }, env);
    expect(res.status).toBe(200);

    const credits = await getUserCredits(db, userId);
    expect(credits!.credit_balance).toBe(50);
  });

  it("handles REFUND and removes credits", async () => {
    const app = createApp();
    const { id: userId } = await createTestUser(db, { id: "refund-user" });

    // First add credits via direct purchase
    await addPurchasedCredits(db, {
      userId,
      transactionId: "txn-refund-1",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "",
    });

    const transactionPayload = fakeJWS({
      transactionId: "txn-refund-1",
    });

    const signedPayload = fakeJWS({
      notificationType: "REFUND",
      data: { signedTransactionInfo: transactionPayload },
    });

    const res = await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signedPayload }),
    }, env);
    expect(res.status).toBe(200);

    const credits = await getUserCredits(db, userId);
    expect(credits!.credit_balance).toBe(0);
  });

  it("does not go negative on refund", async () => {
    const app = createApp();
    const { id: userId } = await createTestUser(db, { id: "neg-refund-user" });

    // Add and partially spend credits
    await addPurchasedCredits(db, {
      userId,
      transactionId: "txn-neg-1",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "",
    });
    // Simulate spending 45 credits
    const { updateUserCredits } = await import("../../src/lib/database");
    await updateUserCredits(db, userId, { credit_balance: 5 });

    const transactionPayload = fakeJWS({ transactionId: "txn-neg-1" });
    const signedPayload = fakeJWS({
      notificationType: "REFUND",
      data: { signedTransactionInfo: transactionPayload },
    });

    const res = await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signedPayload }),
    }, env);
    expect(res.status).toBe(200);

    const credits = await getUserCredits(db, userId);
    expect(credits!.credit_balance).toBe(0); // not -45
  });

  it("handles REFUND_DECLINED without removing credits", async () => {
    const app = createApp();
    const { id: userId } = await createTestUser(db, { id: "declined-user" });

    await addPurchasedCredits(db, {
      userId,
      transactionId: "txn-declined",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "",
    });

    const transactionPayload = fakeJWS({ transactionId: "txn-declined" });
    const signedPayload = fakeJWS({
      notificationType: "REFUND_DECLINED",
      data: { signedTransactionInfo: transactionPayload },
    });

    await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ signedPayload }),
    }, env);

    const credits = await getUserCredits(db, userId);
    expect(credits!.credit_balance).toBe(50); // unchanged
  });

  it("handles duplicate ONE_TIME_CHARGE idempotently", async () => {
    const app = createApp();
    const { id: userId } = await createTestUser(db, { id: "dup-webhook-user" });

    const transactionPayload = fakeJWS({
      transactionId: "txn-dup-webhook",
      productId: "credits_50",
      appAccountToken: userId,
    });
    const signedPayload = fakeJWS({
      notificationType: "ONE_TIME_CHARGE",
      data: { signedTransactionInfo: transactionPayload },
    });
    const body = JSON.stringify({ signedPayload });

    await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body,
    }, env);

    await app.request("/api/webhooks/apple", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body,
    }, env);

    const credits = await getUserCredits(db, userId);
    expect(credits!.credit_balance).toBe(50); // not 100
  });
});
