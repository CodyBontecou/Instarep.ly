-- Migration: Credit System
-- Description: Migrate from subscription model to credit-based system
-- Date: 2025-01-06

-- ============================================================================
-- STEP 1: Add new credit-related columns to users table
-- ============================================================================

ALTER TABLE users
ADD COLUMN IF NOT EXISTS credit_balance INT DEFAULT 0,
ADD COLUMN IF NOT EXISTS daily_free_used INT DEFAULT 0,
ADD COLUMN IF NOT EXISTS daily_reset_at TIMESTAMP DEFAULT (DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day'),
ADD COLUMN IF NOT EXISTS total_used_today INT DEFAULT 0;

-- Add comments for documentation
COMMENT ON COLUMN users.credit_balance IS 'Purchased credits that never expire';
COMMENT ON COLUMN users.daily_free_used IS 'Number of free credits used today (0-10)';
COMMENT ON COLUMN users.daily_reset_at IS 'Next midnight UTC when daily credits reset';
COMMENT ON COLUMN users.total_used_today IS 'Total credits used today (free + paid)';

-- ============================================================================
-- STEP 2: Create credit_transactions table
-- ============================================================================

CREATE TABLE IF NOT EXISTS credit_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  transaction_id VARCHAR(255) UNIQUE NOT NULL,
  product_id VARCHAR(255) NOT NULL,
  credit_amount INT NOT NULL,
  receipt_data TEXT,
  created_at TIMESTAMP DEFAULT NOW(),
  processed BOOLEAN DEFAULT TRUE
);

-- Create indexes for performance
CREATE INDEX IF NOT EXISTS idx_credit_transactions_user ON credit_transactions(user_id);
CREATE INDEX IF NOT EXISTS idx_credit_transactions_transaction ON credit_transactions(transaction_id);
CREATE INDEX IF NOT EXISTS idx_credit_transactions_created ON credit_transactions(created_at DESC);

-- Add comments
COMMENT ON TABLE credit_transactions IS 'Stores Apple StoreKit credit purchase transactions';
COMMENT ON COLUMN credit_transactions.transaction_id IS 'Apple transaction ID for idempotency';
COMMENT ON COLUMN credit_transactions.product_id IS 'Product ID: credits_50 or credits_1000';
COMMENT ON COLUMN credit_transactions.credit_amount IS 'Number of credits purchased';

-- ============================================================================
-- STEP 3: Create function to reset daily free credits
-- ============================================================================

CREATE OR REPLACE FUNCTION reset_daily_credits()
RETURNS void AS $$
BEGIN
  UPDATE users
  SET daily_free_used = 0,
      total_used_today = 0,
      daily_reset_at = DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day'
  WHERE daily_reset_at <= NOW() AT TIME ZONE 'UTC';
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION reset_daily_credits IS 'Resets daily free credits at midnight UTC (run via cron)';

-- ============================================================================
-- STEP 4: Create function to check user credits
-- ============================================================================

CREATE OR REPLACE FUNCTION check_user_credits(p_user_id TEXT)
RETURNS TABLE (
  credit_balance INT,
  daily_free_used INT,
  daily_free_limit INT,
  daily_reset_at BIGINT,
  total_used_today INT,
  has_credits BOOLEAN
) AS $$
DECLARE
  v_user RECORD;
  v_daily_free_remaining INT;
BEGIN
  -- Get user data
  SELECT * INTO v_user
  FROM users
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found';
  END IF;

  -- Reset daily credits if needed
  IF v_user.daily_reset_at <= NOW() AT TIME ZONE 'UTC' THEN
    UPDATE users
    SET daily_free_used = 0,
        total_used_today = 0,
        daily_reset_at = DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day'
    WHERE id = p_user_id
    RETURNING * INTO v_user;
  END IF;

  -- Calculate remaining daily free credits
  v_daily_free_remaining := 10 - v_user.daily_free_used;

  -- Return stats
  RETURN QUERY SELECT
    v_user.credit_balance,
    v_user.daily_free_used,
    10 AS daily_free_limit,
    EXTRACT(EPOCH FROM v_user.daily_reset_at)::BIGINT * 1000 AS daily_reset_at,
    v_user.total_used_today,
    (v_daily_free_remaining > 0 OR v_user.credit_balance > 0) AS has_credits;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION check_user_credits IS 'Check user credit balance and daily free credits';

-- ============================================================================
-- STEP 5: Create function to deduct credits
-- ============================================================================

CREATE OR REPLACE FUNCTION deduct_credit(p_user_id TEXT)
RETURNS TABLE (
  success BOOLEAN,
  credit_balance INT,
  daily_free_used INT,
  error_message TEXT
) AS $$
DECLARE
  v_user RECORD;
  v_daily_free_remaining INT;
  v_new_credit_balance INT;
  v_new_daily_free_used INT;
BEGIN
  -- Get user data with row lock
  SELECT * INTO v_user
  FROM users
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT FALSE, 0, 0, 'User not found'::TEXT;
    RETURN;
  END IF;

  -- Reset daily credits if needed
  IF v_user.daily_reset_at <= NOW() AT TIME ZONE 'UTC' THEN
    UPDATE users
    SET daily_free_used = 0,
        total_used_today = 0,
        daily_reset_at = DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day'
    WHERE id = p_user_id
    RETURNING * INTO v_user;
  END IF;

  -- Calculate remaining daily free credits
  v_daily_free_remaining := 10 - v_user.daily_free_used;

  -- Check if user has available credits
  IF v_daily_free_remaining <= 0 AND v_user.credit_balance <= 0 THEN
    RETURN QUERY SELECT FALSE, v_user.credit_balance, v_user.daily_free_used, 'Insufficient credits'::TEXT;
    RETURN;
  END IF;

  -- Deduct from free credits first
  IF v_daily_free_remaining > 0 THEN
    UPDATE users
    SET daily_free_used = users.daily_free_used + 1,
        total_used_today = users.total_used_today + 1
    WHERE id = p_user_id
    RETURNING users.credit_balance, users.daily_free_used INTO v_new_credit_balance, v_new_daily_free_used;
  ELSE
    -- Deduct from purchased credits
    UPDATE users
    SET credit_balance = users.credit_balance - 1,
        total_used_today = users.total_used_today + 1
    WHERE id = p_user_id
    RETURNING users.credit_balance, users.daily_free_used INTO v_new_credit_balance, v_new_daily_free_used;
  END IF;

  RETURN QUERY SELECT TRUE, v_new_credit_balance, v_new_daily_free_used, NULL::TEXT;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION deduct_credit IS 'Deduct one credit from user (free first, then paid)';

-- ============================================================================
-- STEP 6: Create function to add purchased credits
-- ============================================================================

CREATE OR REPLACE FUNCTION add_purchased_credits(
  p_user_id TEXT,
  p_transaction_id VARCHAR,
  p_product_id VARCHAR,
  p_credit_amount INT,
  p_receipt_data TEXT
)
RETURNS TABLE (
  success BOOLEAN,
  credit_balance INT,
  transaction_id VARCHAR,
  already_processed BOOLEAN,
  error_message TEXT
) AS $$
DECLARE
  v_existing RECORD;
  v_new_balance INT;
BEGIN
  -- Check if transaction already exists (idempotency)
  SELECT * INTO v_existing
  FROM credit_transactions
  WHERE credit_transactions.transaction_id = p_transaction_id;

  IF FOUND THEN
    -- Transaction already processed
    SELECT users.credit_balance INTO v_new_balance
    FROM users
    WHERE users.id = p_user_id;

    RETURN QUERY SELECT TRUE, v_new_balance, p_transaction_id, TRUE, NULL::TEXT;
    RETURN;
  END IF;

  -- Insert transaction record
  INSERT INTO credit_transactions (user_id, transaction_id, product_id, credit_amount, receipt_data)
  VALUES (p_user_id, p_transaction_id, p_product_id, p_credit_amount, p_receipt_data);

  -- Add credits to user balance
  UPDATE users
  SET credit_balance = users.credit_balance + p_credit_amount
  WHERE users.id = p_user_id
  RETURNING users.credit_balance INTO v_new_balance;

  RETURN QUERY SELECT TRUE, v_new_balance, p_transaction_id, FALSE, NULL::TEXT;
EXCEPTION
  WHEN OTHERS THEN
    RETURN QUERY SELECT FALSE, 0, p_transaction_id, FALSE, SQLERRM::TEXT;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION add_purchased_credits IS 'Add purchased credits to user balance with idempotency';

-- ============================================================================
-- STEP 7: Migrate existing data (optional - all users start with 0 credits)
-- ============================================================================

-- Initialize all existing users with 0 credits
UPDATE users
SET credit_balance = 0,
    daily_free_used = 0,
    daily_reset_at = DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day',
    total_used_today = 0
WHERE credit_balance IS NULL;

-- ============================================================================
-- STEP 8: Drop old subscription-related columns (OPTIONAL - commented out)
-- ============================================================================

-- WARNING: Only run this after confirming the migration is successful
-- and all iOS clients have been updated to use the new credit system

-- ALTER TABLE users DROP COLUMN IF EXISTS subscription_tier;
-- ALTER TABLE users DROP COLUMN IF EXISTS subscription_expires_at;
-- ALTER TABLE users DROP COLUMN IF EXISTS usage_count;
-- ALTER TABLE users DROP COLUMN IF EXISTS usage_limit;
-- ALTER TABLE users DROP COLUMN IF EXISTS reset_at;

-- ============================================================================
-- STEP 9: Create index for daily reset optimization
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_users_daily_reset ON users(daily_reset_at)
WHERE daily_reset_at IS NOT NULL;

COMMENT ON INDEX idx_users_daily_reset IS 'Optimize daily credit reset cron job';
