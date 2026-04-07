/**
 * Supabase → D1 Data Migration Script
 *
 * Reads data from Supabase Postgres (via REST API) and inserts into Cloudflare D1.
 *
 * Usage:
 *   SUPABASE_URL=https://xxx.supabase.co \
 *   SUPABASE_SERVICE_ROLE_KEY=xxx \
 *   npx wrangler d1 execute instarep-ly-db --local --file=migrations/0001_initial_schema.sql
 *   npx tsx scripts/migrate-from-supabase.ts [--remote]
 *
 * The --remote flag targets the production D1 database.
 * Without it, data is migrated to the local D1 instance.
 */

interface SupabaseUser {
  id: string;
  email: string | null;
  tier: string;
  apple_user_id: string | null;
  google_user_id: string | null;
  last_login_at: string | null;
  created_at: string;
  credit_balance: number;
  daily_free_used: number;
  daily_reset_at: string | null;
}

interface SupabaseProfile {
  id: string;
  user_id: string;
  name: string;
  preset: string;
  max_length: number;
  include_emojis: boolean;
  custom_prompt: string | null;
  language: string | null;
  is_default: boolean;
  created_at: string;
  updated_at: string;
}

interface SupabaseCreditPurchase {
  id: string;
  user_id: string;
  transaction_id: string;
  product_id: string;
  credits_purchased: number;
  receipt_data: string | null;
  status: string;
  created_at: string;
}

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;

if (!SUPABASE_URL || !SUPABASE_KEY) {
  console.error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY");
  process.exit(1);
}

async function supabaseQuery<T>(table: string, select = "*", limit = 10000): Promise<T[]> {
  const url = `${SUPABASE_URL}/rest/v1/${table}?select=${select}&limit=${limit}`;
  const res = await fetch(url, {
    headers: {
      apikey: SUPABASE_KEY!,
      Authorization: `Bearer ${SUPABASE_KEY}`,
    },
  });
  if (!res.ok) {
    throw new Error(`Supabase query failed for ${table}: ${res.status} ${await res.text()}`);
  }
  return res.json() as Promise<T[]>;
}

function toSQLiteDate(isoString: string | null): string | null {
  if (!isoString) return null;
  try {
    return new Date(isoString).toISOString().replace("T", " ").replace("Z", "");
  } catch {
    return null;
  }
}

function toSQLiteDateOnly(isoString: string | null): string | null {
  if (!isoString) return null;
  try {
    return new Date(isoString).toISOString().split("T")[0];
  } catch {
    return null;
  }
}

export async function generateMigrationSQL(): Promise<string[]> {
  const statements: string[] = [];

  // 1. Migrate users
  console.log("Fetching users from Supabase...");
  const users = await supabaseQuery<SupabaseUser>("users");
  console.log(`Found ${users.length} users`);

  for (const user of users) {
    const created = toSQLiteDate(user.created_at) || "datetime('now')";
    const lastLogin = toSQLiteDate(user.last_login_at);
    const tier = ["free", "pro", "premium"].includes(user.tier) ? user.tier : "free";

    statements.push(
      `INSERT OR IGNORE INTO users (id, email, tier, apple_user_id, google_user_id, last_login_at, created_at, updated_at) ` +
        `VALUES ('${esc(user.id)}', ${sqlStr(user.email)}, '${tier}', ${sqlStr(user.apple_user_id)}, ${sqlStr(user.google_user_id)}, ${sqlStr(lastLogin)}, '${created}', '${created}')`
    );

    // Update credit balance (trigger already created defaults on user INSERT)
    const resetDate = toSQLiteDateOnly(user.daily_reset_at) || new Date().toISOString().split("T")[0];
    if ((user.credit_balance || 0) > 0 || (user.daily_free_used || 0) > 0) {
      statements.push(
        `UPDATE user_credits SET credit_balance = ${user.credit_balance || 0}, daily_free_used = ${user.daily_free_used || 0}, daily_reset_date = '${resetDate}' ` +
          `WHERE user_id = '${esc(user.id)}'`
      );
    }
  }

  // 2. Migrate profiles
  console.log("Fetching profiles from Supabase...");
  const profiles = await supabaseQuery<SupabaseProfile>("user_profiles");
  console.log(`Found ${profiles.length} profiles`);

  for (const p of profiles) {
    const created = toSQLiteDate(p.created_at) || "datetime('now')";
    const updated = toSQLiteDate(p.updated_at) || created;

    statements.push(
      `INSERT OR IGNORE INTO user_profiles (id, user_id, name, preset, max_length, include_emojis, custom_prompt, language, is_default, created_at, updated_at) ` +
        `VALUES ('${esc(p.id)}', '${esc(p.user_id)}', '${esc(p.name)}', '${esc(p.preset)}', ${p.max_length}, ${p.include_emojis ? 1 : 0}, ${sqlStr(p.custom_prompt)}, ${sqlStr(p.language || "en")}, ${p.is_default ? 1 : 0}, '${created}', '${updated}')`
    );
  }

  // 3. Migrate credit purchases
  console.log("Fetching credit purchases from Supabase...");
  const purchases = await supabaseQuery<SupabaseCreditPurchase>("credit_purchases");
  console.log(`Found ${purchases.length} purchases`);

  for (const p of purchases) {
    const created = toSQLiteDate(p.created_at) || "datetime('now')";
    const status = ["completed", "refunded", "pending"].includes(p.status) ? p.status : "completed";

    statements.push(
      `INSERT OR IGNORE INTO credit_purchases (id, user_id, transaction_id, product_id, credits_purchased, receipt_data, status, created_at) ` +
        `VALUES ('${esc(p.id)}', '${esc(p.user_id)}', '${esc(p.transaction_id)}', '${esc(p.product_id)}', ${p.credits_purchased}, ${sqlStr(p.receipt_data)}, '${status}', '${created}')`
    );
  }

  return statements;
}

function esc(str: string): string {
  return str.replace(/'/g, "''");
}

function sqlStr(val: string | null): string {
  return val === null ? "NULL" : `'${esc(val)}'`;
}

// CLI runner
async function main() {
  const statements = await generateMigrationSQL();

  console.log(`\nGenerated ${statements.length} SQL statements`);
  console.log("--- Migration SQL ---");
  for (const s of statements) {
    console.log(s + ";");
  }
  console.log("--- End ---");
  console.log(
    "\nTo apply, pipe to: wrangler d1 execute instarep-ly-db --local --file=migration-output.sql"
  );
}

// Run if called directly
main().catch((err) => {
  console.error("Migration failed:", err);
  process.exit(1);
});
