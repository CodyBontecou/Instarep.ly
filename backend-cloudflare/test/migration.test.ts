import { describe, it, expect, beforeAll, beforeEach, vi } from "vitest";
import { env } from "cloudflare:test";
import { applyMigrations, cleanDatabase } from "./helpers/setup";
import { getUserById, getUserCredits, getProfilesByUserId, getPurchaseByTransactionId } from "../src/lib/database";

const db = env.DB;

beforeAll(async () => {
  await applyMigrations(db);
});

beforeEach(async () => {
  await cleanDatabase(db);
});

describe("Supabase → D1 migration SQL", () => {
  it("migrates users with credit balances", async () => {
    // Simulate what the migration script would produce
    await db.prepare(
      `INSERT OR IGNORE INTO users (id, email, tier, apple_user_id, google_user_id, last_login_at, created_at, updated_at)
       VALUES ('migrated-1', 'user@example.com', 'free', 'migrated-1', NULL, '2025-01-15 10:00:00', '2024-06-01 00:00:00', '2024-06-01 00:00:00')`
    ).run();

    // Trigger already created a row, so UPDATE with migrated values
    await db.prepare(
      `UPDATE user_credits SET credit_balance = 42, daily_free_used = 1, daily_reset_date = '2025-01-15' WHERE user_id = 'migrated-1'`
    ).run();

    const user = await getUserById(db, "migrated-1");
    expect(user).not.toBeNull();
    expect(user!.email).toBe("user@example.com");
    expect(user!.apple_user_id).toBe("migrated-1");

    const credits = await getUserCredits(db, "migrated-1");
    expect(credits).not.toBeNull();
    expect(credits!.credit_balance).toBe(42);
    expect(credits!.daily_free_used).toBe(1);
  });

  it("migrates profiles with boolean conversion", async () => {
    // Create user first
    await db.prepare(
      `INSERT INTO users (id, email) VALUES ('profile-mig', 'p@test.com')`
    ).run();

    // Supabase stores booleans as true/false, D1 uses 0/1
    await db.prepare(
      `INSERT OR IGNORE INTO user_profiles (id, user_id, name, preset, max_length, include_emojis, custom_prompt, language, is_default, created_at, updated_at)
       VALUES ('prof-1', 'profile-mig', 'Work', 'Professional & Brief', 100, 0, 'Be concise', 'en', 1, '2024-06-01 00:00:00', '2024-06-01 00:00:00')`
    ).run();

    const profiles = await getProfilesByUserId(db, "profile-mig");
    expect(profiles).toHaveLength(1);
    expect(profiles[0].name).toBe("Work");
    expect(profiles[0].include_emojis).toBe(0);
    expect(profiles[0].is_default).toBe(1);
    expect(profiles[0].custom_prompt).toBe("Be concise");
  });

  it("migrates credit purchases with deduplication", async () => {
    await db.prepare(
      `INSERT INTO users (id, email) VALUES ('purchase-mig', 'buy@test.com')`
    ).run();

    await db.prepare(
      `INSERT OR IGNORE INTO credit_purchases (id, user_id, transaction_id, product_id, credits_purchased, receipt_data, status, created_at)
       VALUES ('cp-1', 'purchase-mig', 'txn-mig-001', 'credits_50', 50, NULL, 'completed', '2024-12-01 00:00:00')`
    ).run();

    // Duplicate insert should be ignored
    await db.prepare(
      `INSERT OR IGNORE INTO credit_purchases (id, user_id, transaction_id, product_id, credits_purchased, receipt_data, status, created_at)
       VALUES ('cp-1', 'purchase-mig', 'txn-mig-001', 'credits_50', 50, NULL, 'completed', '2024-12-01 00:00:00')`
    ).run();

    const purchase = await getPurchaseByTransactionId(db, "txn-mig-001");
    expect(purchase).not.toBeNull();
    expect(purchase!.credits_purchased).toBe(50);
    expect(purchase!.status).toBe("completed");
  });

  it("handles SQL injection in escaped strings", async () => {
    // Test that names with quotes don't break SQL
    await db.prepare(
      `INSERT INTO users (id, email) VALUES ('quote-user', 'o''brien@test.com')`
    ).run();

    const user = await getUserById(db, "quote-user");
    expect(user!.email).toBe("o'brien@test.com");
  });

  it("migrates users without credit rows (trigger creates them)", async () => {
    // If we insert a user without explicit credit row, the trigger handles it
    await db.prepare(
      `INSERT INTO users (id, email) VALUES ('trigger-mig', 'trig@test.com')`
    ).run();

    const credits = await getUserCredits(db, "trigger-mig");
    expect(credits).not.toBeNull();
    expect(credits!.credit_balance).toBe(0);
    expect(credits!.daily_free_limit).toBe(3);
  });
});
