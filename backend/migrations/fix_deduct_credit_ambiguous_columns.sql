-- Fix ambiguous column references in deduct_credit function
-- PostgreSQL can't determine if column names refer to table columns or return columns
-- We need to explicitly qualify or alias all column references

DROP FUNCTION IF EXISTS public.deduct_credit(p_user_id TEXT);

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
  v_daily_free_limit INT := 3;
  v_next_midnight BIGINT;
BEGIN
  -- Calculate next midnight once
  v_next_midnight := EXTRACT(EPOCH FROM (CURRENT_DATE + INTERVAL '1 day'))::BIGINT * 1000;

  -- Get user data with row lock
  SELECT * INTO v_user
  FROM users u
  WHERE u.id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT
      FALSE::BOOLEAN,
      0::INT,
      0::INT,
      v_daily_free_limit::INT,
      v_next_midnight::BIGINT,
      0::INT,
      FALSE::BOOLEAN,
      'User not found'::TEXT;
    RETURN;
  END IF;

  -- Calculate remaining daily free credits
  v_daily_free_remaining := v_daily_free_limit - v_user.daily_free_used;

  -- Use free credits first if available
  IF v_daily_free_remaining > 0 THEN
    UPDATE users
    SET
      daily_free_used = users.daily_free_used + 1,
      total_used_today = users.total_used_today + 1
    WHERE users.id = p_user_id;

    RETURN QUERY SELECT
      TRUE::BOOLEAN,
      v_user.credit_balance::INT,
      (v_user.daily_free_used + 1)::INT,
      v_daily_free_limit::INT,
      v_next_midnight::BIGINT,
      (v_user.total_used_today + 1)::INT,
      TRUE::BOOLEAN,
      NULL::TEXT;
    RETURN;
  END IF;

  -- Use purchased credits if available
  IF v_user.credit_balance > 0 THEN
    UPDATE users
    SET
      credit_balance = users.credit_balance - 1,
      total_used_today = users.total_used_today + 1
    WHERE users.id = p_user_id;

    RETURN QUERY SELECT
      TRUE::BOOLEAN,
      (v_user.credit_balance - 1)::INT,
      v_user.daily_free_used::INT,
      v_daily_free_limit::INT,
      v_next_midnight::BIGINT,
      (v_user.total_used_today + 1)::INT,
      TRUE::BOOLEAN,
      NULL::TEXT;
    RETURN;
  END IF;

  -- No credits available
  RETURN QUERY SELECT
    FALSE::BOOLEAN,
    v_user.credit_balance::INT,
    v_user.daily_free_used::INT,
    v_daily_free_limit::INT,
    v_next_midnight::BIGINT,
    v_user.total_used_today::INT,
    FALSE::BOOLEAN,
    'No credits available'::TEXT;
END;
$$;
