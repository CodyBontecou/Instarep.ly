-- Fix function overloading issue for deduct_credit
-- The database has two versions of deduct_credit with different parameter types (UUID and TEXT)
-- PostgreSQL can't determine which one to use when called with a TEXT parameter
-- This migration drops all versions and recreates with the correct TEXT signature

-- Drop all existing versions of deduct_credit function
DROP FUNCTION IF EXISTS public.deduct_credit(p_user_id UUID);
DROP FUNCTION IF EXISTS public.deduct_credit(p_user_id TEXT);

-- Recreate the deduct_credit function with TEXT parameter (matching our TypeScript code)
CREATE OR REPLACE FUNCTION public.deduct_credit(p_user_id TEXT)
RETURNS TABLE(
  success BOOLEAN,
  credit_balance INT,
  daily_free_used INT,
  daily_free_limit INT,
  daily_reset_at BIGINT,
  total_used_today INT,
  has_credits BOOLEAN,
  error_message TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user RECORD;
  v_daily_free_remaining INT;
  v_daily_free_limit INT := 3; -- Default daily free limit
BEGIN
  -- Get user data with row lock
  SELECT * INTO v_user
  FROM users
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT
      FALSE,
      0,
      0,
      v_daily_free_limit,
      EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
      0,
      FALSE,
      'User not found'::TEXT;
    RETURN;
  END IF;

  -- Calculate remaining daily free credits
  v_daily_free_remaining := v_daily_free_limit - v_user.daily_free_used;

  -- Use free credits first if available
  IF v_daily_free_remaining > 0 THEN
    UPDATE users
    SET
      daily_free_used = daily_free_used + 1,
      total_used_today = total_used_today + 1
    WHERE id = p_user_id;

    RETURN QUERY SELECT
      TRUE,
      v_user.credit_balance,
      v_user.daily_free_used + 1,
      v_daily_free_limit,
      EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
      v_user.total_used_today + 1,
      TRUE,
      NULL::TEXT;
    RETURN;
  END IF;

  -- Use purchased credits if available
  IF v_user.credit_balance > 0 THEN
    UPDATE users
    SET
      credit_balance = credit_balance - 1,
      total_used_today = total_used_today + 1
    WHERE id = p_user_id;

    RETURN QUERY SELECT
      TRUE,
      v_user.credit_balance - 1,
      v_user.daily_free_used,
      v_daily_free_limit,
      EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
      v_user.total_used_today + 1,
      TRUE,
      NULL::TEXT;
    RETURN;
  END IF;

  -- No credits available
  RETURN QUERY SELECT
    FALSE,
    v_user.credit_balance,
    v_user.daily_free_used,
    v_daily_free_limit,
    EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
    v_user.total_used_today,
    FALSE,
    'No credits available'::TEXT;
END;
$$;

-- Drop and recreate check_user_credits function to ensure it's also using TEXT
DROP FUNCTION IF EXISTS public.check_user_credits(p_user_id UUID);
DROP FUNCTION IF EXISTS public.check_user_credits(p_user_id TEXT);

CREATE OR REPLACE FUNCTION public.check_user_credits(p_user_id TEXT)
RETURNS TABLE(
  credit_balance INT,
  daily_free_used INT,
  daily_free_limit INT,
  daily_reset_at BIGINT,
  total_used_today INT,
  has_credits BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user RECORD;
  v_daily_free_limit INT := 3;
  v_daily_free_remaining INT;
BEGIN
  SELECT * INTO v_user
  FROM users
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RETURN QUERY SELECT
      0,
      0,
      v_daily_free_limit,
      EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
      0,
      FALSE;
    RETURN;
  END IF;

  v_daily_free_remaining := v_daily_free_limit - v_user.daily_free_used;

  RETURN QUERY SELECT
    v_user.credit_balance,
    v_user.daily_free_used,
    v_daily_free_limit,
    EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000,
    v_user.total_used_today,
    (v_daily_free_remaining > 0 OR v_user.credit_balance > 0)::BOOLEAN;
END;
$$;
