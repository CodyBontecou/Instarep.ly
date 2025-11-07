-- Migration: Fix security vulnerabilities identified by Supabase security advisors
-- Date: 2025-11-07
-- Issues fixed:
--   1. credit_transactions table missing RLS (ERROR level)
--   2. apple_notifications table has RLS but no policies (INFO level)
--   3. PostgreSQL functions have mutable search_path (WARN level)

-- ============================================================================
-- PART 1: Enable RLS on credit_transactions table
-- ============================================================================

ALTER TABLE credit_transactions ENABLE ROW LEVEL SECURITY;

-- Policy 1: Users can view only their own transaction history
-- Useful if you want to add a transaction history feature in the app
CREATE POLICY "Users can view their own transactions"
ON credit_transactions
FOR SELECT
TO authenticated
USING (auth.uid()::text = user_id);

-- Policy 2: Service role can insert transactions (for backend API)
-- This is used by the add_purchased_credits() function
CREATE POLICY "Service role can insert transactions"
ON credit_transactions
FOR INSERT
TO service_role
WITH CHECK (true);

-- Policy 3: Service role can view all transactions (for admin/debugging)
CREATE POLICY "Service role can view all transactions"
ON credit_transactions
FOR SELECT
TO service_role
USING (true);

-- Policy 4: No one can update or delete transactions (immutable audit trail)
-- Transactions should never be modified after creation
CREATE POLICY "Transactions are immutable"
ON credit_transactions
FOR UPDATE
TO authenticated, service_role
USING (false);

CREATE POLICY "Transactions cannot be deleted"
ON credit_transactions
FOR DELETE
TO authenticated, service_role
USING (false);

-- Add helpful comments
COMMENT ON POLICY "Users can view their own transactions" ON credit_transactions IS
'Allows authenticated users to view their purchase history via client-side queries';

COMMENT ON POLICY "Service role can insert transactions" ON credit_transactions IS
'Backend API uses service role to insert verified purchase records';

COMMENT ON POLICY "Service role can view all transactions" ON credit_transactions IS
'Allows backend/admin to view all transactions for debugging and analytics';

COMMENT ON POLICY "Transactions are immutable" ON credit_transactions IS
'Prevents modification of transaction records to maintain audit trail integrity';

COMMENT ON POLICY "Transactions cannot be deleted" ON credit_transactions IS
'Prevents deletion of transaction records to maintain audit trail integrity';

-- ============================================================================
-- PART 2: Add RLS policies to apple_notifications table
-- ============================================================================

-- This table tracks processed Apple notification UUIDs to prevent duplicate processing
-- Only the service role (backend API) should access this table

CREATE POLICY "Service role can manage apple notifications"
ON apple_notifications
FOR ALL
TO service_role
USING (true)
WITH CHECK (true);

-- Prevent any authenticated user access (this is backend-only)
CREATE POLICY "No user access to apple notifications"
ON apple_notifications
FOR ALL
TO authenticated
USING (false);

COMMENT ON POLICY "Service role can manage apple notifications" ON apple_notifications IS
'Backend API needs full access to track and deduplicate Apple server notifications';

COMMENT ON POLICY "No user access to apple notifications" ON apple_notifications IS
'This table is for backend use only - users should never access notification tracking';

-- ============================================================================
-- PART 3: Fix search_path vulnerability in PostgreSQL functions
-- ============================================================================
-- These functions need SET search_path = '' to prevent search path injection attacks
-- See: https://supabase.com/docs/guides/database/database-linter?lint=0011_function_search_path_mutable

-- Drop existing functions first (required to change return types or add SET search_path)
DROP FUNCTION IF EXISTS reset_daily_credits();
DROP FUNCTION IF EXISTS check_user_credits(TEXT);
DROP FUNCTION IF EXISTS deduct_credit(TEXT);
DROP FUNCTION IF EXISTS add_purchased_credits(TEXT, VARCHAR, VARCHAR, INT, TEXT);

-- Fix reset_daily_credits function
CREATE OR REPLACE FUNCTION reset_daily_credits()
RETURNS TABLE(affected_users INT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  WITH updated AS (
    UPDATE public.users
    SET
      daily_free_used = 0,
      total_used_today = 0,
      daily_reset_at = DATE_TRUNC('day', NOW() AT TIME ZONE 'UTC') + INTERVAL '1 day'
    WHERE daily_reset_at <= NOW() AT TIME ZONE 'UTC'
    RETURNING id
  )
  SELECT COUNT(*)::INT INTO affected_users FROM updated;

  RETURN QUERY SELECT affected_users;
END;
$$;

-- Fix check_user_credits function
CREATE OR REPLACE FUNCTION check_user_credits(p_user_id TEXT)
RETURNS TABLE(
  credit_balance INT,
  daily_free_used INT,
  daily_free_limit INT,
  daily_reset_at TIMESTAMP,
  total_used_today INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN QUERY
  SELECT
    COALESCE(u.credit_balance, 0)::INT,
    COALESCE(u.daily_free_used, 0)::INT,
    10::INT as daily_free_limit,
    u.daily_reset_at,
    COALESCE(u.total_used_today, 0)::INT
  FROM public.users u
  WHERE u.id = p_user_id;
END;
$$;

-- Fix deduct_credit function
CREATE OR REPLACE FUNCTION deduct_credit(p_user_id TEXT)
RETURNS TABLE(
  success BOOLEAN,
  new_balance INT,
  used_free BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_daily_free_used INT;
  v_credit_balance INT;
  v_used_free BOOLEAN;
BEGIN
  -- Get current state
  SELECT u.daily_free_used, u.credit_balance
  INTO v_daily_free_used, v_credit_balance
  FROM public.users u
  WHERE u.id = p_user_id;

  -- Use free credits first (up to 10 per day)
  IF v_daily_free_used < 10 THEN
    UPDATE public.users
    SET daily_free_used = daily_free_used + 1,
        total_used_today = total_used_today + 1
    WHERE id = p_user_id;

    v_used_free := true;
    RETURN QUERY SELECT true, v_credit_balance, v_used_free;
    RETURN;
  END IF;

  -- Use purchased credits
  IF v_credit_balance > 0 THEN
    UPDATE public.users
    SET credit_balance = credit_balance - 1,
        total_used_today = total_used_today + 1
    WHERE id = p_user_id;

    v_used_free := false;
    RETURN QUERY SELECT true, v_credit_balance - 1, v_used_free;
    RETURN;
  END IF;

  -- No credits available
  RETURN QUERY SELECT false, 0, false;
END;
$$;

-- Fix add_purchased_credits function
CREATE OR REPLACE FUNCTION add_purchased_credits(
  p_user_id TEXT,
  p_transaction_id VARCHAR,
  p_product_id VARCHAR,
  p_credit_amount INT,
  p_receipt_data TEXT
)
RETURNS TABLE(
  success BOOLEAN,
  new_balance INT,
  already_processed BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existing RECORD;
  v_new_balance INT;
BEGIN
  -- Check if transaction already exists (idempotency)
  SELECT * INTO v_existing
  FROM public.credit_transactions
  WHERE credit_transactions.transaction_id = p_transaction_id;

  IF FOUND THEN
    -- Transaction already processed, return current balance
    SELECT credit_balance INTO v_new_balance
    FROM public.users
    WHERE id = p_user_id;

    RETURN QUERY SELECT true, v_new_balance, true;
    RETURN;
  END IF;

  -- Insert transaction record
  INSERT INTO public.credit_transactions (user_id, transaction_id, product_id, credit_amount, receipt_data)
  VALUES (p_user_id, p_transaction_id, p_product_id, p_credit_amount, p_receipt_data);

  -- Add credits to user balance
  UPDATE public.users
  SET credit_balance = credit_balance + p_credit_amount
  WHERE id = p_user_id
  RETURNING credit_balance INTO v_new_balance;

  RETURN QUERY SELECT true, v_new_balance, false;
END;
$$;

-- Add comments explaining the security fix
COMMENT ON FUNCTION reset_daily_credits IS
'Resets daily free credits at midnight UTC. SET search_path prevents search path injection attacks.';

COMMENT ON FUNCTION check_user_credits IS
'Gets user credit balance and statistics. SET search_path prevents search path injection attacks.';

COMMENT ON FUNCTION deduct_credit IS
'Deducts one credit from user (free first, then paid). SET search_path prevents search path injection attacks.';

COMMENT ON FUNCTION add_purchased_credits IS
'Adds purchased credits with idempotency. SET search_path prevents search path injection attacks.';
