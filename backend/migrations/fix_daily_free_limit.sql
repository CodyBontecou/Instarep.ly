-- Migration: Fix daily free credit limit from 10 to 3
-- This migration updates the hardcoded daily free limit in database functions
-- to match the intended 3 credits per day (instead of 10)

-- Fix check_user_credits function to return correct daily_free_limit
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
    3::INT as daily_free_limit,  -- Changed from 10 to 3
    u.daily_reset_at,
    COALESCE(u.total_used_today, 0)::INT
  FROM public.users u
  WHERE u.id = p_user_id;
END;
$$;

-- Fix deduct_credit function to use correct daily free limit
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

  -- Use free credits first (up to 3 per day) -- Changed from 10 to 3
  IF v_daily_free_used < 3 THEN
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

COMMENT ON FUNCTION check_user_credits IS 'Check user credit balance and daily free credits (3 per day)';
COMMENT ON FUNCTION deduct_credit IS 'Deduct one credit from user (3 free credits per day, then paid credits)';
