-- Fix race condition in add_purchased_credits function
-- Add exception handling for unique constraint violations that can occur
-- when webhook and purchase endpoint call this function simultaneously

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

EXCEPTION
  WHEN unique_violation THEN
    -- Another process already inserted this transaction between our check and insert
    -- This can happen when webhook and purchase endpoint call simultaneously
    -- Treat as idempotent operation and return current balance
    SELECT credit_balance INTO v_new_balance
    FROM public.users
    WHERE id = p_user_id;

    RETURN QUERY SELECT true, v_new_balance, true;

  WHEN OTHERS THEN
    -- Log error details for debugging
    RAISE WARNING 'Error in add_purchased_credits: % %', SQLERRM, SQLSTATE;
    RETURN QUERY SELECT false, 0, false;
END;
$$;

COMMENT ON FUNCTION add_purchased_credits IS
'Adds purchased credits to user balance with idempotency protection. Handles race conditions when called simultaneously by webhook and purchase endpoint. SET search_path prevents search path injection attacks.';
