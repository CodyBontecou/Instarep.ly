import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { applyMigrations, cleanDatabase, createTestUser } from "../helpers/setup";
import { updateUserCredits } from "../../src/lib/database";
import {
  CREDIT_CONFIG,
  checkUserCredits,
  deductCredit,
  addPurchasedCredits,
  validateProductId,
  getDailyFreeRemaining,
  getTotalAvailableCredits,
  logUsageHistory,
  resetDailyCredits,
} from "../../src/lib/credit-system";

const db = env.DB;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

// ==================== CONFIG ====================

describe("CREDIT_CONFIG", () => {
  it("has daily free limit of 3", () => {
    expect(CREDIT_CONFIG.DAILY_FREE_LIMIT).toBe(3);
  });

  it("has credits_50 product", () => {
    expect(CREDIT_CONFIG.PRODUCTS.credits_50.creditAmount).toBe(50);
  });

  it("has credits_1000 product", () => {
    expect(CREDIT_CONFIG.PRODUCTS.credits_1000.creditAmount).toBe(1000);
  });
});

// ==================== validateProductId ====================

describe("validateProductId", () => {
  it("validates credits_50", () => {
    const result = validateProductId("credits_50");
    expect(result.valid).toBe(true);
    expect(result.creditAmount).toBe(50);
  });

  it("validates credits_1000", () => {
    const result = validateProductId("credits_1000");
    expect(result.valid).toBe(true);
    expect(result.creditAmount).toBe(1000);
  });

  it("rejects unknown product", () => {
    const result = validateProductId("credits_999");
    expect(result.valid).toBe(false);
    expect(result.creditAmount).toBeUndefined();
  });
});

// ==================== checkUserCredits ====================

describe("checkUserCredits", () => {
  it("returns fresh credit stats for new user", async () => {
    const { id } = await createTestUser(db);
    const stats = await checkUserCredits(db, id);
    expect(stats.creditBalance).toBe(0);
    expect(stats.dailyFreeUsed).toBe(0);
    expect(stats.dailyFreeLimit).toBe(3);
    expect(stats.hasCredits).toBe(true); // 3 free remaining
    expect(stats.totalUsedToday).toBe(0);
    expect(stats.dailyResetAt).toBeGreaterThan(Date.now());
  });

  it("auto-creates user if they do not exist (migration support)", async () => {
    const stats = await checkUserCredits(db, "migrated-user", "m@test.com");
    expect(stats.hasCredits).toBe(true);
    expect(stats.dailyFreeLimit).toBe(3);
  });

  it("resets daily credits if reset date is in the past", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: "2020-01-01" });
    const stats = await checkUserCredits(db, id);
    expect(stats.dailyFreeUsed).toBe(0);
    expect(stats.hasCredits).toBe(true);
  });

  it("reports no credits when all used and no paid balance", async () => {
    const { id } = await createTestUser(db);
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: today });
    const stats = await checkUserCredits(db, id);
    expect(stats.hasCredits).toBe(false);
  });

  it("reports has credits when paid balance exists even if free exhausted", async () => {
    const { id } = await createTestUser(db);
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: today, credit_balance: 10 });
    const stats = await checkUserCredits(db, id);
    expect(stats.hasCredits).toBe(true);
    expect(stats.creditBalance).toBe(10);
  });
});

// ==================== deductCredit ====================

describe("deductCredit", () => {
  it("deducts from daily free credits first", async () => {
    const { id } = await createTestUser(db);
    const result = await deductCredit(db, id);
    expect(result.success).toBe(true);
    expect(result.dailyFreeUsed).toBe(1);
    expect(result.creditBalance).toBe(0);
  });

  it("deducts from paid credits when free exhausted", async () => {
    const { id } = await createTestUser(db);
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: today, credit_balance: 10 });
    const result = await deductCredit(db, id);
    expect(result.success).toBe(true);
    expect(result.creditBalance).toBe(9);
    expect(result.dailyFreeUsed).toBe(3);
  });

  it("fails when no credits available", async () => {
    const { id } = await createTestUser(db);
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: today, credit_balance: 0 });
    const result = await deductCredit(db, id);
    expect(result.success).toBe(false);
    expect(result.hasCredits).toBe(false);
    expect(result.errorMessage).toBe("No credits available");
  });

  it("resets daily credits before deducting if date is stale", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: "2020-01-01" });
    const result = await deductCredit(db, id);
    expect(result.success).toBe(true);
    expect(result.dailyFreeUsed).toBe(1); // reset to 0, then deducted 1
  });

  it("correctly reports hasCredits after deduction", async () => {
    const { id } = await createTestUser(db);
    // Use all 3 free credits
    await deductCredit(db, id);
    await deductCredit(db, id);
    const third = await deductCredit(db, id);
    expect(third.success).toBe(true);
    expect(third.dailyFreeUsed).toBe(3);
    expect(third.hasCredits).toBe(false);

    // Fourth should fail
    const fourth = await deductCredit(db, id);
    expect(fourth.success).toBe(false);
  });
});

// ==================== addPurchasedCredits ====================

describe("addPurchasedCredits", () => {
  it("adds credits to user balance", async () => {
    const { id } = await createTestUser(db);
    const result = await addPurchasedCredits(db, {
      userId: id,
      transactionId: "txn-1",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "receipt",
    });
    expect(result.success).toBe(true);
    expect(result.creditBalance).toBe(50);
    expect(result.alreadyProcessed).toBe(false);
  });

  it("handles duplicate transaction idempotently", async () => {
    const { id } = await createTestUser(db);
    await addPurchasedCredits(db, {
      userId: id,
      transactionId: "txn-dup",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "receipt",
    });
    const result = await addPurchasedCredits(db, {
      userId: id,
      transactionId: "txn-dup",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "receipt",
    });
    expect(result.success).toBe(true);
    expect(result.alreadyProcessed).toBe(true);
    expect(result.creditBalance).toBe(50); // not doubled
  });

  it("stacks multiple purchases", async () => {
    const { id } = await createTestUser(db);
    await addPurchasedCredits(db, {
      userId: id,
      transactionId: "txn-a",
      productId: "credits_50",
      creditAmount: 50,
      receiptData: "r",
    });
    const result = await addPurchasedCredits(db, {
      userId: id,
      transactionId: "txn-b",
      productId: "credits_1000",
      creditAmount: 1000,
      receiptData: "r",
    });
    expect(result.creditBalance).toBe(1050);
  });
});

// ==================== getDailyFreeRemaining / getTotalAvailableCredits ====================

describe("getDailyFreeRemaining", () => {
  it("computes remaining free credits", () => {
    expect(getDailyFreeRemaining({ dailyFreeLimit: 3, dailyFreeUsed: 1 } as any)).toBe(2);
    expect(getDailyFreeRemaining({ dailyFreeLimit: 3, dailyFreeUsed: 3 } as any)).toBe(0);
    expect(getDailyFreeRemaining({ dailyFreeLimit: 3, dailyFreeUsed: 5 } as any)).toBe(0);
  });
});

describe("getTotalAvailableCredits", () => {
  it("sums free remaining + paid balance", () => {
    expect(
      getTotalAvailableCredits({
        dailyFreeLimit: 3,
        dailyFreeUsed: 1,
        creditBalance: 10,
      } as any)
    ).toBe(12);
  });

  it("returns 0 when both exhausted", () => {
    expect(
      getTotalAvailableCredits({
        dailyFreeLimit: 3,
        dailyFreeUsed: 3,
        creditBalance: 0,
      } as any)
    ).toBe(0);
  });
});

// ==================== logUsageHistory ====================

describe("logUsageHistory", () => {
  it("logs without throwing", async () => {
    const { id } = await createTestUser(db);
    await expect(
      logUsageHistory(db, {
        userId: id,
        endpoint: "/api/generate-reply",
        tokensUsed: 100,
        deviceId: "dev-1",
        success: true,
      })
    ).resolves.toBeUndefined();
  });
});

// ==================== resetDailyCredits ====================

describe("resetDailyCredits", () => {
  it("resets stale users", async () => {
    const { id: u1 } = await createTestUser(db, { id: "r1", email: "r1@test.com" });
    const { id: u2 } = await createTestUser(db, { id: "r2", email: "r2@test.com" });
    await updateUserCredits(db, u1, { daily_free_used: 3, daily_reset_date: "2020-01-01" });
    await updateUserCredits(db, u2, { daily_free_used: 2, daily_reset_date: "2020-01-01" });

    const count = await resetDailyCredits(db);
    expect(count).toBe(2);
  });
});
