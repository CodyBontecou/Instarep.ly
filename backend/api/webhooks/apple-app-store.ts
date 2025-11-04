import { VercelRequest, VercelResponse } from '@vercel/node';
import { supabase } from '../../lib/supabase';

/**
 * Apple App Store Server Notifications V2
 * https://developer.apple.com/documentation/appstoreservernotifications
 *
 * Apple sends signed JWS (JSON Web Signature) notifications
 * We validate and process subscription events
 */

interface AppleNotification {
  signedPayload: string; // JWS signed by Apple
}

interface DecodedPayload {
  notificationType: string;
  subtype?: string;
  notificationUUID: string;
  data: {
    appAppleId?: number;
    bundleId?: string;
    bundleVersion?: string;
    environment: 'Sandbox' | 'Production';
    signedTransactionInfo?: string; // JWS
    signedRenewalInfo?: string; // JWS
  };
  version: string;
  signedDate: number;
}

interface TransactionInfo {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  purchaseDate: number;
  expiresDate?: number;
  type: 'Auto-Renewable Subscription' | 'Non-Consumable' | 'Consumable';
  revocationDate?: number;
  revocationReason?: number;
}

interface RenewalInfo {
  autoRenewProductId: string;
  autoRenewStatus: number; // 1 = on, 0 = off
  expirationIntent?: number;
  gracePeriodExpiresDate?: number;
  isInBillingRetryPeriod?: boolean;
  originalTransactionId: string;
  productId: string;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const notification = req.body as AppleNotification;

    if (!notification.signedPayload) {
      return res.status(400).json({ error: 'Missing signedPayload' });
    }

    // Decode the signed payload (in production, you should verify the JWS signature)
    // For now, we'll decode the base64 payload without verification
    // TODO: Implement full JWS verification using Apple's public keys
    const payload = decodeJWS(notification.signedPayload);

    console.log(`[Apple] Notification received: ${payload.notificationType}, subtype: ${payload.subtype || 'none'}, UUID: ${payload.notificationUUID}`);

    // Check for duplicate notifications using UUID
    const isDuplicate = await checkDuplicateNotification(payload.notificationUUID);
    if (isDuplicate) {
      console.log(`[Apple] Duplicate notification ${payload.notificationUUID}, skipping`);
      return res.status(200).json({ received: true, duplicate: true });
    }

    // Decode transaction and renewal info if present
    let transactionInfo: TransactionInfo | null = null;
    let renewalInfo: RenewalInfo | null = null;

    if (payload.data.signedTransactionInfo) {
      transactionInfo = decodeJWS(payload.data.signedTransactionInfo);
    }

    if (payload.data.signedRenewalInfo) {
      renewalInfo = decodeJWS(payload.data.signedRenewalInfo);
    }

    // Process notification based on type
    await processNotification(payload, transactionInfo, renewalInfo);

    // Store notification UUID to prevent duplicates
    await storeNotificationUUID(payload.notificationUUID);

    return res.status(200).json({ received: true });
  } catch (error) {
    console.error('[Apple] Webhook error:', error);
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error'
    });
  }
}

/**
 * Decode JWS (JSON Web Signature) - Basic Base64 decoding
 * In production, you should verify the signature using Apple's public keys
 */
function decodeJWS(jws: string): any {
  const parts = jws.split('.');
  if (parts.length !== 3) {
    throw new Error('Invalid JWS format');
  }

  // Decode the payload (second part)
  const payload = parts[1];
  const decodedPayload = Buffer.from(payload, 'base64').toString('utf-8');
  return JSON.parse(decodedPayload);
}

/**
 * Check if notification has already been processed
 */
async function checkDuplicateNotification(notificationUUID: string): Promise<boolean> {
  const { data, error } = await supabase
    .from('apple_notifications')
    .select('id')
    .eq('notification_uuid', notificationUUID)
    .single();

  return !!data && !error;
}

/**
 * Store notification UUID to track processed notifications
 */
async function storeNotificationUUID(notificationUUID: string): Promise<void> {
  await supabase
    .from('apple_notifications')
    .insert({ notification_uuid: notificationUUID })
    .select()
    .single();
}

/**
 * Process notification based on type
 */
async function processNotification(
  payload: DecodedPayload,
  transactionInfo: TransactionInfo | null,
  renewalInfo: RenewalInfo | null
): Promise<void> {
  if (!transactionInfo) {
    console.log('[Apple] No transaction info, skipping');
    return;
  }

  // Find user by original transaction ID
  // Note: You'll need to store this mapping when users first purchase
  const { data: users, error } = await supabase
    .from('users')
    .select('*')
    .eq('apple_original_transaction_id', transactionInfo.originalTransactionId);

  if (error || !users || users.length === 0) {
    console.log(`[Apple] User not found for transaction ${transactionInfo.originalTransactionId}`);
    return;
  }

  const user = users[0];
  const userId = user.id;

  switch (payload.notificationType) {
    case 'SUBSCRIBED':
      // Initial purchase or resubscribe
      await handleSubscriptionActive(userId, transactionInfo, renewalInfo);
      break;

    case 'DID_RENEW':
      // Subscription renewed
      await handleSubscriptionActive(userId, transactionInfo, renewalInfo);
      break;

    case 'DID_CHANGE_RENEWAL_STATUS':
      // User turned off auto-renewal or turned it back on
      if (renewalInfo && renewalInfo.autoRenewStatus === 0) {
        await handleCancellation(userId, transactionInfo);
      } else {
        await handleReactivation(userId, transactionInfo);
      }
      break;

    case 'EXPIRED':
      // Subscription expired
      await handleExpiration(userId, transactionInfo);
      break;

    case 'GRACE_PERIOD_EXPIRED':
      // Grace period ended without successful billing
      await handleExpiration(userId, transactionInfo);
      break;

    case 'PRICE_INCREASE':
      // Price increase notification
      console.log(`[Apple] Price increase for user ${userId}`);
      break;

    case 'REFUND':
      // Refund issued
      await handleRefund(userId, transactionInfo);
      break;

    case 'REVOKE':
      // Family Sharing purchase revoked
      await handleExpiration(userId, transactionInfo);
      break;

    default:
      console.log(`[Apple] Unhandled notification type: ${payload.notificationType}`);
  }
}

/**
 * Handle subscription activation
 */
async function handleSubscriptionActive(
  userId: string,
  transactionInfo: TransactionInfo,
  renewalInfo: RenewalInfo | null
): Promise<void> {
  const expiresAt = transactionInfo.expiresDate
    ? new Date(transactionInfo.expiresDate).toISOString()
    : null;

  const tier = getTierFromProductId(transactionInfo.productId);

  const { error } = await supabase
    .from('users')
    .update({
      tier,
      subscription_status: 'active',
      subscription_expires_at: expiresAt,
      apple_product_id: transactionInfo.productId,
      apple_transaction_id: transactionInfo.transactionId,
      apple_original_transaction_id: transactionInfo.originalTransactionId
    })
    .eq('id', userId);

  if (error) {
    console.error('[Apple] Failed to update user subscription:', error);
  } else {
    console.log(`[Apple] User ${userId} subscription activated: ${tier}, expires ${expiresAt}`);
  }
}

/**
 * Handle subscription cancellation (turned off auto-renewal)
 */
async function handleCancellation(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  // Don't downgrade immediately - keep premium until expiration
  const { error } = await supabase
    .from('users')
    .update({
      subscription_status: 'cancelled'
      // Keep tier and expiration date until it actually expires
    })
    .eq('id', userId);

  if (error) {
    console.error('[Apple] Failed to update cancellation status:', error);
  } else {
    console.log(`[Apple] User ${userId} cancelled subscription (keeps access until expiration)`);
  }
}

/**
 * Handle subscription reactivation (turned auto-renewal back on)
 */
async function handleReactivation(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  const { error } = await supabase
    .from('users')
    .update({
      subscription_status: 'active'
    })
    .eq('id', userId);

  if (error) {
    console.error('[Apple] Failed to update reactivation status:', error);
  } else {
    console.log(`[Apple] User ${userId} reactivated subscription`);
  }
}

/**
 * Handle subscription expiration
 */
async function handleExpiration(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  const { error } = await supabase
    .from('users')
    .update({
      tier: 'free',
      subscription_status: 'inactive',
      subscription_expires_at: null
    })
    .eq('id', userId);

  if (error) {
    console.error('[Apple] Failed to update expiration:', error);
  } else {
    console.log(`[Apple] User ${userId} subscription expired, downgraded to free`);
  }
}

/**
 * Handle refund
 */
async function handleRefund(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  // Immediately revoke access on refund
  const { error } = await supabase
    .from('users')
    .update({
      tier: 'free',
      subscription_status: 'refunded',
      subscription_expires_at: null
    })
    .eq('id', userId);

  if (error) {
    console.error('[Apple] Failed to update refund:', error);
  } else {
    console.log(`[Apple] User ${userId} refunded, downgraded to free`);
  }
}

/**
 * Get subscription tier from Apple product ID
 */
function getTierFromProductId(productId: string): 'free' | 'premium' {
  // Match product IDs defined in StoreKitService.swift
  if (productId.includes('premium')) {
    return 'premium';
  }
  return 'free';
}
