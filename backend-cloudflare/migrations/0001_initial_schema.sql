-- Instarep.ly D1 Database Schema
-- Initial migration

-- Users table
CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY,
    email TEXT,
    tier TEXT DEFAULT 'free' CHECK (tier IN ('free', 'pro', 'premium')),
    apple_user_id TEXT,
    google_user_id TEXT,
    last_login_at TEXT,
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
CREATE INDEX IF NOT EXISTS idx_users_apple_id ON users(apple_user_id);
CREATE INDEX IF NOT EXISTS idx_users_google_id ON users(google_user_id);

-- User profiles table
CREATE TABLE IF NOT EXISTS user_profiles (
    id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    preset TEXT DEFAULT 'Friendly & Conversational',
    max_length INTEGER DEFAULT 280,
    include_emojis INTEGER DEFAULT 1,
    custom_prompt TEXT,
    language TEXT DEFAULT 'en',
    is_default INTEGER DEFAULT 0,
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_profiles_user_id ON user_profiles(user_id);
CREATE INDEX IF NOT EXISTS idx_profiles_default ON user_profiles(user_id, is_default);

-- User credits table
CREATE TABLE IF NOT EXISTS user_credits (
    user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    credit_balance INTEGER DEFAULT 0,
    daily_free_used INTEGER DEFAULT 0,
    daily_free_limit INTEGER DEFAULT 3,
    daily_reset_date TEXT DEFAULT (date('now')),
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now'))
);

-- Credit purchases table
CREATE TABLE IF NOT EXISTS credit_purchases (
    id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    transaction_id TEXT UNIQUE NOT NULL,
    product_id TEXT NOT NULL,
    credits_purchased INTEGER NOT NULL,
    receipt_data TEXT,
    status TEXT DEFAULT 'completed' CHECK (status IN ('completed', 'refunded', 'pending')),
    created_at TEXT DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_purchases_user_id ON credit_purchases(user_id);
CREATE INDEX IF NOT EXISTS idx_purchases_transaction_id ON credit_purchases(transaction_id);

-- Usage history table
CREATE TABLE IF NOT EXISTS usage_history (
    id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    endpoint TEXT NOT NULL,
    tokens_used INTEGER,
    device_id TEXT,
    ip_address TEXT,
    user_agent TEXT,
    success INTEGER DEFAULT 1,
    error_message TEXT,
    created_at TEXT DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_usage_user_id ON usage_history(user_id);
CREATE INDEX IF NOT EXISTS idx_usage_created_at ON usage_history(created_at);

-- Trigger to auto-create user_credits row when user is created
CREATE TRIGGER IF NOT EXISTS create_user_credits
AFTER INSERT ON users
BEGIN
    INSERT INTO user_credits (user_id) VALUES (NEW.id);
END;
