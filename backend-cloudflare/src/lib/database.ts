import { Env, UserRow, ProfileRow, UserCreditsRow, CreditPurchaseRow, UsageHistoryRow } from '../types';

/**
 * Database helper functions for Cloudflare D1
 */

// ==================== USERS ====================

export async function getUserById(db: D1Database, userId: string): Promise<UserRow | null> {
  const result = await db
    .prepare('SELECT * FROM users WHERE id = ?')
    .bind(userId)
    .first<UserRow>();
  return result;
}

export async function createUser(
  db: D1Database,
  user: {
    id: string;
    email?: string;
    provider: 'apple' | 'google';
  }
): Promise<UserRow> {
  const providerColumn = user.provider === 'apple' ? 'apple_user_id' : 'google_user_id';
  
  await db
    .prepare(`
      INSERT INTO users (id, email, ${providerColumn}) 
      VALUES (?, ?, ?)
    `)
    .bind(user.id, user.email || null, user.id)
    .run();

  const created = await getUserById(db, user.id);
  if (!created) throw new Error('Failed to create user');
  return created;
}

export async function updateUserLastLogin(db: D1Database, userId: string): Promise<void> {
  await db
    .prepare('UPDATE users SET last_login_at = datetime("now"), updated_at = datetime("now") WHERE id = ?')
    .bind(userId)
    .run();
}

// ==================== PROFILES ====================

export async function getProfilesByUserId(db: D1Database, userId: string): Promise<ProfileRow[]> {
  const result = await db
    .prepare('SELECT * FROM user_profiles WHERE user_id = ? ORDER BY created_at ASC')
    .bind(userId)
    .all<ProfileRow>();
  return result.results || [];
}

export async function getProfileById(db: D1Database, profileId: string, userId: string): Promise<ProfileRow | null> {
  return db
    .prepare('SELECT * FROM user_profiles WHERE id = ? AND user_id = ?')
    .bind(profileId, userId)
    .first<ProfileRow>();
}

export async function getDefaultProfile(db: D1Database, userId: string): Promise<ProfileRow | null> {
  return db
    .prepare('SELECT * FROM user_profiles WHERE user_id = ? AND is_default = 1')
    .bind(userId)
    .first<ProfileRow>();
}

export async function createProfile(
  db: D1Database,
  userId: string,
  profile: {
    name: string;
    preset?: string;
    max_length?: number;
    include_emojis?: boolean;
    custom_prompt?: string;
    language?: string;
    is_default?: boolean;
  }
): Promise<ProfileRow> {
  const id = crypto.randomUUID();
  
  await db
    .prepare(`
      INSERT INTO user_profiles (id, user_id, name, preset, max_length, include_emojis, custom_prompt, language, is_default)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `)
    .bind(
      id,
      userId,
      profile.name,
      profile.preset || 'Friendly & Conversational',
      profile.max_length || 280,
      profile.include_emojis !== false ? 1 : 0,
      profile.custom_prompt || null,
      profile.language || 'en',
      profile.is_default ? 1 : 0
    )
    .run();

  const created = await getProfileById(db, id, userId);
  if (!created) throw new Error('Failed to create profile');
  return created;
}

export async function updateProfile(
  db: D1Database,
  profileId: string,
  userId: string,
  updates: {
    name?: string;
    preset?: string;
    max_length?: number;
    include_emojis?: boolean;
    custom_prompt?: string;
    language?: string;
    is_default?: boolean;
  }
): Promise<ProfileRow | null> {
  const setClauses: string[] = ['updated_at = datetime("now")'];
  const values: (string | number | null)[] = [];

  if (updates.name !== undefined) {
    setClauses.push('name = ?');
    values.push(updates.name);
  }
  if (updates.preset !== undefined) {
    setClauses.push('preset = ?');
    values.push(updates.preset);
  }
  if (updates.max_length !== undefined) {
    setClauses.push('max_length = ?');
    values.push(updates.max_length);
  }
  if (updates.include_emojis !== undefined) {
    setClauses.push('include_emojis = ?');
    values.push(updates.include_emojis ? 1 : 0);
  }
  if (updates.custom_prompt !== undefined) {
    setClauses.push('custom_prompt = ?');
    values.push(updates.custom_prompt);
  }
  if (updates.language !== undefined) {
    setClauses.push('language = ?');
    values.push(updates.language);
  }
  if (updates.is_default !== undefined) {
    setClauses.push('is_default = ?');
    values.push(updates.is_default ? 1 : 0);
  }

  values.push(profileId, userId);

  await db
    .prepare(`UPDATE user_profiles SET ${setClauses.join(', ')} WHERE id = ? AND user_id = ?`)
    .bind(...values)
    .run();

  return getProfileById(db, profileId, userId);
}

export async function deleteProfile(db: D1Database, profileId: string, userId: string): Promise<boolean> {
  const result = await db
    .prepare('DELETE FROM user_profiles WHERE id = ? AND user_id = ?')
    .bind(profileId, userId)
    .run();
  return (result.meta?.changes ?? 0) > 0;
}

export async function setDefaultProfile(db: D1Database, profileId: string, userId: string): Promise<ProfileRow | null> {
  // Unset all other defaults for this user
  await db
    .prepare('UPDATE user_profiles SET is_default = 0, updated_at = datetime("now") WHERE user_id = ? AND is_default = 1')
    .bind(userId)
    .run();

  // Set the new default
  await db
    .prepare('UPDATE user_profiles SET is_default = 1, updated_at = datetime("now") WHERE id = ? AND user_id = ?')
    .bind(profileId, userId)
    .run();

  return getProfileById(db, profileId, userId);
}

// ==================== CREDITS ====================

export async function getUserCredits(db: D1Database, userId: string): Promise<UserCreditsRow | null> {
  return db
    .prepare('SELECT * FROM user_credits WHERE user_id = ?')
    .bind(userId)
    .first<UserCreditsRow>();
}

/**
 * Ensure user exists in the database (for migration from old backend)
 * Creates a minimal user record if they don't exist
 */
export async function ensureUserExists(db: D1Database, userId: string, email?: string): Promise<void> {
  const existing = await getUserById(db, userId);
  if (!existing) {
    // Create minimal user record for migrated users
    await db
      .prepare('INSERT OR IGNORE INTO users (id, email) VALUES (?, ?)')
      .bind(userId, email || null)
      .run();
  }
}

export async function ensureUserCredits(db: D1Database, userId: string, email?: string): Promise<UserCreditsRow> {
  // First ensure the user exists (handles migration from old backend)
  await ensureUserExists(db, userId, email);
  
  let credits = await getUserCredits(db, userId);
  
  if (!credits) {
    await db
      .prepare('INSERT OR IGNORE INTO user_credits (user_id) VALUES (?)')
      .bind(userId)
      .run();
    credits = await getUserCredits(db, userId);
  }
  
  if (!credits) throw new Error('Failed to ensure user credits');
  return credits;
}

export async function updateUserCredits(
  db: D1Database,
  userId: string,
  updates: {
    credit_balance?: number;
    daily_free_used?: number;
    daily_reset_date?: string;
  }
): Promise<void> {
  const setClauses: string[] = ['updated_at = datetime("now")'];
  const values: (string | number)[] = [];

  if (updates.credit_balance !== undefined) {
    setClauses.push('credit_balance = ?');
    values.push(updates.credit_balance);
  }
  if (updates.daily_free_used !== undefined) {
    setClauses.push('daily_free_used = ?');
    values.push(updates.daily_free_used);
  }
  if (updates.daily_reset_date !== undefined) {
    setClauses.push('daily_reset_date = ?');
    values.push(updates.daily_reset_date);
  }

  values.push(userId);

  await db
    .prepare(`UPDATE user_credits SET ${setClauses.join(', ')} WHERE user_id = ?`)
    .bind(...values)
    .run();
}

// ==================== PURCHASES ====================

export async function getPurchaseByTransactionId(db: D1Database, transactionId: string): Promise<CreditPurchaseRow | null> {
  return db
    .prepare('SELECT * FROM credit_purchases WHERE transaction_id = ?')
    .bind(transactionId)
    .first<CreditPurchaseRow>();
}

export async function createPurchase(
  db: D1Database,
  purchase: {
    user_id: string;
    transaction_id: string;
    product_id: string;
    credits_purchased: number;
    receipt_data?: string;
  }
): Promise<CreditPurchaseRow> {
  const id = crypto.randomUUID();
  
  await db
    .prepare(`
      INSERT INTO credit_purchases (id, user_id, transaction_id, product_id, credits_purchased, receipt_data)
      VALUES (?, ?, ?, ?, ?, ?)
    `)
    .bind(
      id,
      purchase.user_id,
      purchase.transaction_id,
      purchase.product_id,
      purchase.credits_purchased,
      purchase.receipt_data || null
    )
    .run();

  const created = await db
    .prepare('SELECT * FROM credit_purchases WHERE id = ?')
    .bind(id)
    .first<CreditPurchaseRow>();
  
  if (!created) throw new Error('Failed to create purchase');
  return created;
}

export async function updatePurchaseStatus(
  db: D1Database,
  transactionId: string,
  status: 'completed' | 'refunded' | 'pending'
): Promise<void> {
  await db
    .prepare('UPDATE credit_purchases SET status = ? WHERE transaction_id = ?')
    .bind(status, transactionId)
    .run();
}

// ==================== USAGE HISTORY ====================

export async function logUsage(
  db: D1Database,
  usage: {
    user_id: string;
    endpoint: string;
    tokens_used?: number;
    device_id?: string;
    ip_address?: string;
    user_agent?: string;
    success: boolean;
    error_message?: string;
  }
): Promise<void> {
  const id = crypto.randomUUID();
  
  await db
    .prepare(`
      INSERT INTO usage_history (id, user_id, endpoint, tokens_used, device_id, ip_address, user_agent, success, error_message)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `)
    .bind(
      id,
      usage.user_id,
      usage.endpoint,
      usage.tokens_used || null,
      usage.device_id || null,
      usage.ip_address || null,
      usage.user_agent || null,
      usage.success ? 1 : 0,
      usage.error_message || null
    )
    .run();
}

// ==================== DAILY RESET ====================

export async function resetAllDailyCredits(db: D1Database): Promise<number> {
  const today = new Date().toISOString().split('T')[0];
  
  const result = await db
    .prepare(`
      UPDATE user_credits 
      SET daily_free_used = 0, daily_reset_date = ?, updated_at = datetime('now')
      WHERE daily_reset_date < ?
    `)
    .bind(today, today)
    .run();

  return result.meta?.changes ?? 0;
}
