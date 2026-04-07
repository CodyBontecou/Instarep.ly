import { env } from "cloudflare:test";

const SCHEMA_STATEMENTS = [
  `CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, email TEXT, tier TEXT DEFAULT 'free' CHECK (tier IN ('free', 'pro', 'premium')), apple_user_id TEXT, google_user_id TEXT, last_login_at TEXT, created_at TEXT DEFAULT (datetime('now')), updated_at TEXT DEFAULT (datetime('now')))`,
  `CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)`,
  `CREATE INDEX IF NOT EXISTS idx_users_apple_id ON users(apple_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_users_google_id ON users(google_user_id)`,
  `CREATE TABLE IF NOT EXISTS user_profiles (id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))), user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE, name TEXT NOT NULL, preset TEXT DEFAULT 'Friendly & Conversational', max_length INTEGER DEFAULT 280, include_emojis INTEGER DEFAULT 1, custom_prompt TEXT, language TEXT DEFAULT 'en', is_default INTEGER DEFAULT 0, created_at TEXT DEFAULT (datetime('now')), updated_at TEXT DEFAULT (datetime('now')))`,
  `CREATE INDEX IF NOT EXISTS idx_profiles_user_id ON user_profiles(user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_profiles_default ON user_profiles(user_id, is_default)`,
  `CREATE TABLE IF NOT EXISTS user_credits (user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE, credit_balance INTEGER DEFAULT 0, daily_free_used INTEGER DEFAULT 0, daily_free_limit INTEGER DEFAULT 3, daily_reset_date TEXT DEFAULT (date('now')), created_at TEXT DEFAULT (datetime('now')), updated_at TEXT DEFAULT (datetime('now')))`,
  `CREATE TABLE IF NOT EXISTS credit_purchases (id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))), user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE, transaction_id TEXT UNIQUE NOT NULL, product_id TEXT NOT NULL, credits_purchased INTEGER NOT NULL, receipt_data TEXT, status TEXT DEFAULT 'completed' CHECK (status IN ('completed', 'refunded', 'pending')), created_at TEXT DEFAULT (datetime('now')))`,
  `CREATE INDEX IF NOT EXISTS idx_purchases_user_id ON credit_purchases(user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_purchases_transaction_id ON credit_purchases(transaction_id)`,
  `CREATE TABLE IF NOT EXISTS usage_history (id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))), user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE, endpoint TEXT NOT NULL, tokens_used INTEGER, device_id TEXT, ip_address TEXT, user_agent TEXT, success INTEGER DEFAULT 1, error_message TEXT, created_at TEXT DEFAULT (datetime('now')))`,
  `CREATE INDEX IF NOT EXISTS idx_usage_user_id ON usage_history(user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_usage_created_at ON usage_history(created_at)`,
  `CREATE TRIGGER IF NOT EXISTS create_user_credits AFTER INSERT ON users BEGIN INSERT INTO user_credits (user_id) VALUES (NEW.id); END`,
];

/**
 * Apply database migrations to the test D1 instance.
 */
export async function applyMigrations(db: D1Database) {
  await db.batch(SCHEMA_STATEMENTS.map((s) => db.prepare(s)));
}

/**
 * Drop all rows from every table (preserving schema).
 */
export async function cleanDatabase(db: D1Database) {
  await db.prepare("DELETE FROM usage_history").run();
  await db.prepare("DELETE FROM credit_purchases").run();
  await db.prepare("DELETE FROM user_credits").run();
  await db.prepare("DELETE FROM user_profiles").run();
  await db.prepare("DELETE FROM users").run();
}

/**
 * Create a test user and return the user ID.
 * The trigger auto-creates user_credits.
 */
export async function createTestUser(
  db: D1Database,
  overrides: {
    id?: string;
    email?: string;
    provider?: "apple" | "google";
  } = {}
) {
  const id = overrides.id ?? `test-user-${crypto.randomUUID()}`;
  const email = overrides.email ?? "test@example.com";
  const provider = overrides.provider ?? "apple";
  const providerColumn = provider === "apple" ? "apple_user_id" : "google_user_id";

  await db
    .prepare(`INSERT INTO users (id, email, ${providerColumn}) VALUES (?, ?, ?)`)
    .bind(id, email, id)
    .run();

  return { id, email, provider };
}

/**
 * Get the test environment bindings.
 */
export function getTestEnv() {
  return env;
}

/**
 * Generate a valid JWT token for a test user.
 */
export async function generateTestToken(userId: string, email?: string): Promise<string> {
  const jose = await import("jose");
  const secret = new TextEncoder().encode(env.JWT_SECRET);
  return new jose.SignJWT({
    sub: userId,
    userId,
    email,
    provider: "apple",
    type: "access",
  })
    .setProtectedHeader({ alg: "HS256" })
    .setIssuedAt()
    .setExpirationTime("30d")
    .sign(secret);
}

/**
 * Build headers with auth token for route tests.
 */
export function authHeaders(token: string): Record<string, string> {
  return {
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
}
