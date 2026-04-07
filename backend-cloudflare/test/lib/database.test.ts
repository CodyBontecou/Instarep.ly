import { describe, it, expect, beforeAll, beforeEach } from "vitest";
import { env } from "cloudflare:test";
import { applyMigrations, cleanDatabase, createTestUser } from "../helpers/setup";
import {
  getUserById,
  createUser,
  updateUserLastLogin,
  getProfilesByUserId,
  getProfileById,
  getDefaultProfile,
  createProfile,
  updateProfile,
  deleteProfile,
  setDefaultProfile,
  getUserCredits,
  ensureUserExists,
  ensureUserCredits,
  updateUserCredits,
  getPurchaseByTransactionId,
  createPurchase,
  updatePurchaseStatus,
  logUsage,
  resetAllDailyCredits,
} from "../../src/lib/database";

const db = env.DB;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

// ==================== USERS ====================

describe("getUserById", () => {
  it("returns null for non-existent user", async () => {
    const user = await getUserById(db, "non-existent");
    expect(user).toBeNull();
  });

  it("returns user by id", async () => {
    const { id } = await createTestUser(db, { id: "user-1", email: "a@b.com" });
    const user = await getUserById(db, id);
    expect(user).not.toBeNull();
    expect(user!.id).toBe("user-1");
    expect(user!.email).toBe("a@b.com");
    expect(user!.tier).toBe("free");
  });
});

describe("createUser", () => {
  it("creates an apple user", async () => {
    const user = await createUser(db, { id: "apple-1", email: "a@b.com", provider: "apple" });
    expect(user.id).toBe("apple-1");
    expect(user.apple_user_id).toBe("apple-1");
    expect(user.google_user_id).toBeNull();
    expect(user.tier).toBe("free");
  });

  it("creates a google user", async () => {
    const user = await createUser(db, { id: "google-1", email: "g@b.com", provider: "google" });
    expect(user.id).toBe("google-1");
    expect(user.google_user_id).toBe("google-1");
    expect(user.apple_user_id).toBeNull();
  });

  it("creates user without email", async () => {
    const user = await createUser(db, { id: "no-email", provider: "apple" });
    expect(user.email).toBeNull();
  });

  it("auto-creates user_credits via trigger", async () => {
    await createUser(db, { id: "trigger-test", provider: "apple" });
    const credits = await getUserCredits(db, "trigger-test");
    expect(credits).not.toBeNull();
    expect(credits!.credit_balance).toBe(0);
    expect(credits!.daily_free_used).toBe(0);
    expect(credits!.daily_free_limit).toBe(3);
  });
});

describe("updateUserLastLogin", () => {
  it("updates last_login_at timestamp", async () => {
    const { id } = await createTestUser(db, { id: "login-test" });
    const before = await getUserById(db, id);
    expect(before!.last_login_at).toBeNull();

    await updateUserLastLogin(db, id);

    const after = await getUserById(db, id);
    expect(after!.last_login_at).not.toBeNull();
  });
});

// ==================== PROFILES ====================

describe("getProfilesByUserId", () => {
  it("returns empty array when user has no profiles", async () => {
    const { id } = await createTestUser(db);
    const profiles = await getProfilesByUserId(db, id);
    expect(profiles).toEqual([]);
  });

  it("returns profiles ordered by created_at", async () => {
    const { id } = await createTestUser(db);
    await createProfile(db, id, { name: "First" });
    await createProfile(db, id, { name: "Second" });
    const profiles = await getProfilesByUserId(db, id);
    expect(profiles).toHaveLength(2);
    expect(profiles[0].name).toBe("First");
    expect(profiles[1].name).toBe("Second");
  });

  it("does not return profiles from other users", async () => {
    const { id: user1 } = await createTestUser(db, { id: "u1", email: "u1@test.com" });
    const { id: user2 } = await createTestUser(db, { id: "u2", email: "u2@test.com" });
    await createProfile(db, user1, { name: "User1 Profile" });
    await createProfile(db, user2, { name: "User2 Profile" });
    const profiles = await getProfilesByUserId(db, user1);
    expect(profiles).toHaveLength(1);
    expect(profiles[0].name).toBe("User1 Profile");
  });
});

describe("createProfile", () => {
  it("creates profile with defaults", async () => {
    const { id } = await createTestUser(db);
    const profile = await createProfile(db, id, { name: "My Profile" });
    expect(profile.name).toBe("My Profile");
    expect(profile.preset).toBe("Friendly & Conversational");
    expect(profile.max_length).toBe(280);
    expect(profile.include_emojis).toBe(1);
    expect(profile.language).toBe("en");
    expect(profile.is_default).toBe(0);
    expect(profile.custom_prompt).toBeNull();
  });

  it("creates profile with custom values", async () => {
    const { id } = await createTestUser(db);
    const profile = await createProfile(db, id, {
      name: "Custom",
      preset: "Professional & Brief",
      max_length: 100,
      include_emojis: false,
      custom_prompt: "Be concise.",
      language: "es",
      is_default: true,
    });
    expect(profile.preset).toBe("Professional & Brief");
    expect(profile.max_length).toBe(100);
    expect(profile.include_emojis).toBe(0);
    expect(profile.custom_prompt).toBe("Be concise.");
    expect(profile.language).toBe("es");
    expect(profile.is_default).toBe(1);
  });
});

describe("getProfileById", () => {
  it("returns null for non-existent profile", async () => {
    const { id } = await createTestUser(db);
    const profile = await getProfileById(db, "non-existent", id);
    expect(profile).toBeNull();
  });

  it("returns null when profile belongs to different user", async () => {
    const { id: user1 } = await createTestUser(db, { id: "u1", email: "u1@test.com" });
    const { id: user2 } = await createTestUser(db, { id: "u2", email: "u2@test.com" });
    const profile = await createProfile(db, user1, { name: "Private" });
    const result = await getProfileById(db, profile.id, user2);
    expect(result).toBeNull();
  });
});

describe("updateProfile", () => {
  it("updates specific fields", async () => {
    const { id } = await createTestUser(db);
    const profile = await createProfile(db, id, { name: "Original" });
    const updated = await updateProfile(db, profile.id, id, { name: "Updated", max_length: 500 });
    expect(updated!.name).toBe("Updated");
    expect(updated!.max_length).toBe(500);
    expect(updated!.preset).toBe("Friendly & Conversational"); // unchanged
  });

  it("returns null when updating non-existent profile", async () => {
    const { id } = await createTestUser(db);
    const result = await updateProfile(db, "non-existent", id, { name: "Nope" });
    expect(result).toBeNull();
  });
});

describe("deleteProfile", () => {
  it("deletes a profile and returns true", async () => {
    const { id } = await createTestUser(db);
    const profile = await createProfile(db, id, { name: "ToDelete" });
    const deleted = await deleteProfile(db, profile.id, id);
    expect(deleted).toBe(true);
    const check = await getProfileById(db, profile.id, id);
    expect(check).toBeNull();
  });

  it("returns false when profile does not exist", async () => {
    const { id } = await createTestUser(db);
    const deleted = await deleteProfile(db, "non-existent", id);
    expect(deleted).toBe(false);
  });

  it("does not delete another user's profile", async () => {
    const { id: user1 } = await createTestUser(db, { id: "u1", email: "u1@test.com" });
    const { id: user2 } = await createTestUser(db, { id: "u2", email: "u2@test.com" });
    const profile = await createProfile(db, user1, { name: "User1Only" });
    const deleted = await deleteProfile(db, profile.id, user2);
    expect(deleted).toBe(false);
  });
});

describe("setDefaultProfile", () => {
  it("sets a profile as default and unsets others", async () => {
    const { id } = await createTestUser(db);
    const p1 = await createProfile(db, id, { name: "P1", is_default: true });
    const p2 = await createProfile(db, id, { name: "P2" });

    await setDefaultProfile(db, p2.id, id);

    const updatedP1 = await getProfileById(db, p1.id, id);
    const updatedP2 = await getProfileById(db, p2.id, id);
    expect(updatedP1!.is_default).toBe(0);
    expect(updatedP2!.is_default).toBe(1);
  });
});

describe("getDefaultProfile", () => {
  it("returns null when no default is set", async () => {
    const { id } = await createTestUser(db);
    await createProfile(db, id, { name: "NotDefault" });
    const result = await getDefaultProfile(db, id);
    expect(result).toBeNull();
  });

  it("returns the default profile", async () => {
    const { id } = await createTestUser(db);
    await createProfile(db, id, { name: "Default", is_default: true });
    const result = await getDefaultProfile(db, id);
    expect(result).not.toBeNull();
    expect(result!.name).toBe("Default");
  });
});

// ==================== CREDITS ====================

describe("getUserCredits", () => {
  it("returns credits created by trigger", async () => {
    const { id } = await createTestUser(db);
    const credits = await getUserCredits(db, id);
    expect(credits).not.toBeNull();
    expect(credits!.credit_balance).toBe(0);
    expect(credits!.daily_free_used).toBe(0);
  });

  it("returns null for non-existent user", async () => {
    const credits = await getUserCredits(db, "nobody");
    expect(credits).toBeNull();
  });
});

describe("ensureUserExists", () => {
  it("creates user if not present", async () => {
    await ensureUserExists(db, "migrated-user", "m@test.com");
    const user = await getUserById(db, "migrated-user");
    expect(user).not.toBeNull();
    expect(user!.email).toBe("m@test.com");
  });

  it("does not overwrite existing user", async () => {
    await createTestUser(db, { id: "existing", email: "original@test.com" });
    await ensureUserExists(db, "existing", "new@test.com");
    const user = await getUserById(db, "existing");
    expect(user!.email).toBe("original@test.com");
  });
});

describe("ensureUserCredits", () => {
  it("returns existing credits", async () => {
    const { id } = await createTestUser(db);
    const credits = await ensureUserCredits(db, id);
    expect(credits.credit_balance).toBe(0);
  });

  it("creates user and credits if user does not exist", async () => {
    const credits = await ensureUserCredits(db, "new-user", "new@test.com");
    expect(credits).not.toBeNull();
    expect(credits.daily_free_limit).toBe(3);
  });
});

describe("updateUserCredits", () => {
  it("updates credit balance", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { credit_balance: 100 });
    const credits = await getUserCredits(db, id);
    expect(credits!.credit_balance).toBe(100);
  });

  it("updates daily free used", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { daily_free_used: 2 });
    const credits = await getUserCredits(db, id);
    expect(credits!.daily_free_used).toBe(2);
  });

  it("updates multiple fields at once", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { credit_balance: 50, daily_free_used: 3, daily_reset_date: "2026-01-01" });
    const credits = await getUserCredits(db, id);
    expect(credits!.credit_balance).toBe(50);
    expect(credits!.daily_free_used).toBe(3);
    expect(credits!.daily_reset_date).toBe("2026-01-01");
  });
});

// ==================== PURCHASES ====================

describe("createPurchase", () => {
  it("creates a purchase record", async () => {
    const { id } = await createTestUser(db);
    const purchase = await createPurchase(db, {
      user_id: id,
      transaction_id: "txn-001",
      product_id: "credits_50",
      credits_purchased: 50,
      receipt_data: "receipt-data",
    });
    expect(purchase.transaction_id).toBe("txn-001");
    expect(purchase.product_id).toBe("credits_50");
    expect(purchase.credits_purchased).toBe(50);
    expect(purchase.status).toBe("completed");
  });

  it("creates purchase without receipt data", async () => {
    const { id } = await createTestUser(db);
    const purchase = await createPurchase(db, {
      user_id: id,
      transaction_id: "txn-002",
      product_id: "credits_1000",
      credits_purchased: 1000,
    });
    expect(purchase.receipt_data).toBeNull();
  });
});

describe("getPurchaseByTransactionId", () => {
  it("returns null for non-existent transaction", async () => {
    const purchase = await getPurchaseByTransactionId(db, "non-existent");
    expect(purchase).toBeNull();
  });

  it("finds purchase by transaction id", async () => {
    const { id } = await createTestUser(db);
    await createPurchase(db, {
      user_id: id,
      transaction_id: "txn-find",
      product_id: "credits_50",
      credits_purchased: 50,
    });
    const found = await getPurchaseByTransactionId(db, "txn-find");
    expect(found).not.toBeNull();
    expect(found!.credits_purchased).toBe(50);
  });
});

describe("updatePurchaseStatus", () => {
  it("updates status to refunded", async () => {
    const { id } = await createTestUser(db);
    await createPurchase(db, {
      user_id: id,
      transaction_id: "txn-refund",
      product_id: "credits_50",
      credits_purchased: 50,
    });
    await updatePurchaseStatus(db, "txn-refund", "refunded");
    const purchase = await getPurchaseByTransactionId(db, "txn-refund");
    expect(purchase!.status).toBe("refunded");
  });
});

// ==================== USAGE HISTORY ====================

describe("logUsage", () => {
  it("logs a successful usage entry", async () => {
    const { id } = await createTestUser(db);
    await logUsage(db, {
      user_id: id,
      endpoint: "/api/generate-reply",
      tokens_used: 150,
      device_id: "device-1",
      success: true,
    });
    const result = await db
      .prepare("SELECT * FROM usage_history WHERE user_id = ?")
      .bind(id)
      .first();
    expect(result).not.toBeNull();
    expect((result as any).endpoint).toBe("/api/generate-reply");
    expect((result as any).tokens_used).toBe(150);
    expect((result as any).success).toBe(1);
  });

  it("logs a failed usage entry with error message", async () => {
    const { id } = await createTestUser(db);
    await logUsage(db, {
      user_id: id,
      endpoint: "/api/generate-reply",
      success: false,
      error_message: "Rate limited",
    });
    const result = await db
      .prepare("SELECT * FROM usage_history WHERE user_id = ?")
      .bind(id)
      .first();
    expect((result as any).success).toBe(0);
    expect((result as any).error_message).toBe("Rate limited");
  });
});

// ==================== DAILY RESET ====================

describe("resetAllDailyCredits", () => {
  it("resets daily_free_used for users with old reset date", async () => {
    const { id } = await createTestUser(db);
    await updateUserCredits(db, id, { daily_free_used: 3, daily_reset_date: "2020-01-01" });

    const count = await resetAllDailyCredits(db);
    expect(count).toBe(1);

    const credits = await getUserCredits(db, id);
    expect(credits!.daily_free_used).toBe(0);
  });

  it("does not reset users already reset today", async () => {
    const { id } = await createTestUser(db);
    const today = new Date().toISOString().split("T")[0];
    await updateUserCredits(db, id, { daily_free_used: 2, daily_reset_date: today });

    const count = await resetAllDailyCredits(db);
    expect(count).toBe(0);

    const credits = await getUserCredits(db, id);
    expect(credits!.daily_free_used).toBe(2);
  });
});
