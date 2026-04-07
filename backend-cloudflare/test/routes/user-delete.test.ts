import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { Hono } from "hono";
import { Env } from "../../src/types";
import { getUserById } from "../../src/lib/database";
import { createProfile } from "../../src/lib/database";
import { addPurchasedCredits } from "../../src/lib/credit-system";
import { applyMigrations, cleanDatabase, createTestUser, generateTestToken, authHeaders } from "../helpers/setup";

// Import the delete route — this will fail initially (RED) since it doesn't exist yet
import { userDeleteRoute } from "../../src/routes/user-delete";

const db = env.DB;

function createApp() {
  const app = new Hono<{ Bindings: Env }>();
  app.delete("/api/user/delete", userDeleteRoute);
  return app;
}

let userId: string;
let token: string;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
  const user = await createTestUser(db, { id: "delete-user", email: "d@test.com" });
  userId = user.id;
  token = await generateTestToken(userId, "d@test.com");
});

describe("DELETE /api/user/delete", () => {
  it("returns 401 without auth", async () => {
    const app = createApp();
    const res = await app.request("/api/user/delete", { method: "DELETE" }, env);
    expect(res.status).toBe(401);
  });

  it("deletes user and all associated data", async () => {
    const app = createApp();

    // Create associated data
    await createProfile(db, userId, { name: "Test Profile" });
    await addPurchasedCredits(db, {
      userId,
      transactionId: "txn-delete-1",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "receipt",
    });

    const res = await app.request("/api/user/delete", {
      method: "DELETE",
      headers: authHeaders(token),
    }, env);
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.success).toBe(true);

    // Verify cascade delete
    const user = await getUserById(db, userId);
    expect(user).toBeNull();

    // Profiles, credits, purchases should be gone (CASCADE)
    const profiles = await db.prepare("SELECT COUNT(*) as c FROM user_profiles WHERE user_id = ?").bind(userId).first<{ c: number }>();
    expect(profiles!.c).toBe(0);

    const credits = await db.prepare("SELECT COUNT(*) as c FROM user_credits WHERE user_id = ?").bind(userId).first<{ c: number }>();
    expect(credits!.c).toBe(0);

    const purchases = await db.prepare("SELECT COUNT(*) as c FROM credit_purchases WHERE user_id = ?").bind(userId).first<{ c: number }>();
    expect(purchases!.c).toBe(0);
  });

  it("returns 404 when user does not exist in DB", async () => {
    const app = createApp();
    const ghostToken = await generateTestToken("ghost-user", "ghost@test.com");

    const res = await app.request("/api/user/delete", {
      method: "DELETE",
      headers: authHeaders(ghostToken),
    }, env);
    expect(res.status).toBe(404);
  });
});
