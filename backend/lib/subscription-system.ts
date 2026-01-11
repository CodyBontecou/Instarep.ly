import { supabase } from './supabase';

/**
 * Subscription System
 *
 * Manages subscription status for devices using StoreKit 2.
 * Replaces the previous credit-based system.
 */

export interface Subscription {
  id: string;
  device_id: string;
  original_transaction_id: string;
  product_id: string;
  expires_at: string;
  status: 'active' | 'expired' | 'revoked';
  created_at: string;
  updated_at: string;
}

/**
 * Check if a device has an active subscription
 * @param deviceId - The anonymous device identifier
 * @returns true if the device has an active subscription
 */
export async function isSubscriptionActive(deviceId: string): Promise<boolean> {
  const { data, error } = await supabase.rpc('is_subscription_active', {
    p_device_id: deviceId,
  });

  if (error) {
    console.error('Error checking subscription status:', error);
    // Fail open for now - return false if we can't check
    return false;
  }

  return data === true;
}

/**
 * Insert or update a subscription record
 * @param deviceId - The anonymous device identifier
 * @param originalTransactionId - Apple's original transaction ID
 * @param productId - The product ID (premium_monthly or premium_yearly)
 * @param expiresAt - The subscription expiration date
 */
export async function upsertSubscription(
  deviceId: string,
  originalTransactionId: string,
  productId: string,
  expiresAt: Date
): Promise<void> {
  const { data, error } = await supabase.rpc('upsert_subscription', {
    p_device_id: deviceId,
    p_original_transaction_id: originalTransactionId,
    p_product_id: productId,
    p_expires_at: expiresAt.toISOString(),
  });

  if (error) {
    console.error('Error upserting subscription:', error);
    throw new Error('Failed to save subscription');
  }

  const result = Array.isArray(data) ? data[0] : data;

  if (!result?.success) {
    throw new Error('Failed to save subscription');
  }

  console.log(`Subscription ${result.is_new ? 'created' : 'updated'} for device ${deviceId}`);
}

/**
 * Mark a subscription as expired
 * @param originalTransactionId - Apple's original transaction ID
 */
export async function expireSubscription(originalTransactionId: string): Promise<void> {
  const { data, error } = await supabase.rpc('expire_subscription', {
    p_original_transaction_id: originalTransactionId,
  });

  if (error) {
    console.error('Error expiring subscription:', error);
    throw new Error('Failed to expire subscription');
  }

  if (!data) {
    console.log(`No active subscription found for transaction ${originalTransactionId}`);
  } else {
    console.log(`Subscription expired for transaction ${originalTransactionId}`);
  }
}

/**
 * Mark a subscription as revoked (for refunds)
 * @param originalTransactionId - Apple's original transaction ID
 */
export async function revokeSubscription(originalTransactionId: string): Promise<void> {
  const { data, error } = await supabase.rpc('revoke_subscription', {
    p_original_transaction_id: originalTransactionId,
  });

  if (error) {
    console.error('Error revoking subscription:', error);
    throw new Error('Failed to revoke subscription');
  }

  console.log(`Subscription revoked for transaction ${originalTransactionId}`);
}

/**
 * Get subscription details for a device
 * @param deviceId - The anonymous device identifier
 * @returns The active subscription or null
 */
export async function getActiveSubscription(deviceId: string): Promise<Subscription | null> {
  const { data, error } = await supabase
    .from('subscriptions')
    .select('*')
    .eq('device_id', deviceId)
    .eq('status', 'active')
    .gt('expires_at', new Date().toISOString())
    .order('expires_at', { ascending: false })
    .limit(1)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      // No subscription found
      return null;
    }
    console.error('Error getting subscription:', error);
    return null;
  }

  return data;
}

/**
 * Get subscription by original transaction ID
 * @param originalTransactionId - Apple's original transaction ID
 * @returns The subscription or null
 */
export async function getSubscriptionByTransactionId(
  originalTransactionId: string
): Promise<Subscription | null> {
  const { data, error } = await supabase
    .from('subscriptions')
    .select('*')
    .eq('original_transaction_id', originalTransactionId)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      return null;
    }
    console.error('Error getting subscription by transaction ID:', error);
    return null;
  }

  return data;
}
