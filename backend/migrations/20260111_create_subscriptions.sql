-- Migration: Subscriptions Table
-- Description: Create subscriptions table for StoreKit 2 subscription management
-- Date: 2026-01-11

-- ============================================================================
-- STEP 1: Create subscriptions table
-- ============================================================================

CREATE TABLE IF NOT EXISTS subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  device_id TEXT NOT NULL,
  original_transaction_id TEXT UNIQUE NOT NULL,
  product_id TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('active', 'expired', 'revoked')),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Add comments for documentation
COMMENT ON TABLE subscriptions IS 'Stores StoreKit 2 subscription records linked to device IDs';
COMMENT ON COLUMN subscriptions.device_id IS 'Anonymous device identifier from iOS app';
COMMENT ON COLUMN subscriptions.original_transaction_id IS 'Apple StoreKit 2 original transaction ID (unique per subscription)';
COMMENT ON COLUMN subscriptions.product_id IS 'Product ID: premium_monthly or premium_yearly';
COMMENT ON COLUMN subscriptions.expires_at IS 'Subscription expiration timestamp';
COMMENT ON COLUMN subscriptions.status IS 'Subscription status: active, expired, or revoked';

-- ============================================================================
-- STEP 2: Create indexes for performance
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_subscriptions_device_id ON subscriptions(device_id);
CREATE INDEX IF NOT EXISTS idx_subscriptions_expires_at ON subscriptions(expires_at);
CREATE INDEX IF NOT EXISTS idx_subscriptions_status ON subscriptions(status);
CREATE INDEX IF NOT EXISTS idx_subscriptions_device_status ON subscriptions(device_id, status);

COMMENT ON INDEX idx_subscriptions_device_id IS 'Optimize lookups by device ID';
COMMENT ON INDEX idx_subscriptions_expires_at IS 'Optimize expiration queries';
COMMENT ON INDEX idx_subscriptions_status IS 'Optimize status filtering';
COMMENT ON INDEX idx_subscriptions_device_status IS 'Optimize active subscription lookups by device';

-- ============================================================================
-- STEP 3: Create trigger to auto-update updated_at
-- ============================================================================

CREATE OR REPLACE FUNCTION update_subscriptions_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_update_subscriptions_updated_at ON subscriptions;
CREATE TRIGGER trigger_update_subscriptions_updated_at
  BEFORE UPDATE ON subscriptions
  FOR EACH ROW
  EXECUTE FUNCTION update_subscriptions_updated_at();

-- ============================================================================
-- STEP 4: Create function to check if device has active subscription
-- ============================================================================

CREATE OR REPLACE FUNCTION is_subscription_active(p_device_id TEXT)
RETURNS BOOLEAN AS $$
DECLARE
  v_active_count INT;
BEGIN
  SELECT COUNT(*) INTO v_active_count
  FROM subscriptions
  WHERE device_id = p_device_id
    AND status = 'active'
    AND expires_at > NOW();

  RETURN v_active_count > 0;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION is_subscription_active IS 'Check if a device has an active subscription';

-- ============================================================================
-- STEP 5: Create function to upsert subscription
-- ============================================================================

CREATE OR REPLACE FUNCTION upsert_subscription(
  p_device_id TEXT,
  p_original_transaction_id TEXT,
  p_product_id TEXT,
  p_expires_at TIMESTAMPTZ
)
RETURNS TABLE (
  success BOOLEAN,
  subscription_id UUID,
  is_new BOOLEAN
) AS $$
DECLARE
  v_existing_id UUID;
  v_result_id UUID;
  v_is_new BOOLEAN;
BEGIN
  -- Check if subscription already exists
  SELECT id INTO v_existing_id
  FROM subscriptions
  WHERE original_transaction_id = p_original_transaction_id;

  IF v_existing_id IS NOT NULL THEN
    -- Update existing subscription
    UPDATE subscriptions
    SET device_id = p_device_id,
        product_id = p_product_id,
        expires_at = p_expires_at,
        status = CASE WHEN p_expires_at > NOW() THEN 'active' ELSE 'expired' END
    WHERE id = v_existing_id
    RETURNING id INTO v_result_id;

    v_is_new := FALSE;
  ELSE
    -- Insert new subscription
    INSERT INTO subscriptions (device_id, original_transaction_id, product_id, expires_at, status)
    VALUES (
      p_device_id,
      p_original_transaction_id,
      p_product_id,
      p_expires_at,
      CASE WHEN p_expires_at > NOW() THEN 'active' ELSE 'expired' END
    )
    RETURNING id INTO v_result_id;

    v_is_new := TRUE;
  END IF;

  RETURN QUERY SELECT TRUE, v_result_id, v_is_new;
EXCEPTION
  WHEN OTHERS THEN
    RETURN QUERY SELECT FALSE, NULL::UUID, FALSE;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION upsert_subscription IS 'Insert or update a subscription record';

-- ============================================================================
-- STEP 6: Create function to expire subscription
-- ============================================================================

CREATE OR REPLACE FUNCTION expire_subscription(p_original_transaction_id TEXT)
RETURNS BOOLEAN AS $$
DECLARE
  v_rows_affected INT;
BEGIN
  UPDATE subscriptions
  SET status = 'expired'
  WHERE original_transaction_id = p_original_transaction_id
    AND status = 'active';

  GET DIAGNOSTICS v_rows_affected = ROW_COUNT;

  RETURN v_rows_affected > 0;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION expire_subscription IS 'Mark a subscription as expired by transaction ID';

-- ============================================================================
-- STEP 7: Create function to revoke subscription
-- ============================================================================

CREATE OR REPLACE FUNCTION revoke_subscription(p_original_transaction_id TEXT)
RETURNS BOOLEAN AS $$
DECLARE
  v_rows_affected INT;
BEGIN
  UPDATE subscriptions
  SET status = 'revoked'
  WHERE original_transaction_id = p_original_transaction_id;

  GET DIAGNOSTICS v_rows_affected = ROW_COUNT;

  RETURN v_rows_affected > 0;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION revoke_subscription IS 'Mark a subscription as revoked (refund/revoke)';

-- ============================================================================
-- STEP 8: Enable Row Level Security (RLS)
-- ============================================================================

ALTER TABLE subscriptions ENABLE ROW LEVEL SECURITY;

-- Service role can do everything
CREATE POLICY "Service role has full access" ON subscriptions
  FOR ALL
  USING (auth.role() = 'service_role');

-- Note: No public access policies - all access through backend service role
