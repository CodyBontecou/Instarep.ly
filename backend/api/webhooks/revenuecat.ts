import { VercelRequest, VercelResponse } from '@vercel/node';
import crypto from 'crypto';
import { supabase } from '../../lib/supabase';

const REVENUECAT_WEBHOOK_SECRET = process.env.REVENUECAT_WEBHOOK_SECRET!;

interface RevenueCatWebhook {
  api_version: string;
  event: {
    type: string;
    app_user_id: string;
    product_id: string;
    entitlement_ids: string[];
    purchased_at_ms: number;
    expiration_at_ms: number | null;
    store: string;
    environment: string;
  };
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify webhook signature
    const signature = req.headers['x-revenuecat-signature'] as string;

    if (!signature || !REVENUECAT_WEBHOOK_SECRET) {
      console.error('Missing webhook signature or secret');
      return res.status(401).json({ error: 'Missing signature or secret' });
    }

    const isValid = verifyWebhookSignature(
      JSON.stringify(req.body),
      signature,
      REVENUECAT_WEBHOOK_SECRET
    );

    if (!isValid) {
      console.error('Invalid webhook signature');
      return res.status(401).json({ error: 'Invalid signature' });
    }

    const webhook = req.body as RevenueCatWebhook;
    const userId = webhook.event.app_user_id;
    const eventType = webhook.event.type;

    console.log(`[RevenueCat] Webhook received: ${eventType} for user ${userId}`);

    // Handle different event types
    switch (eventType) {
      case 'INITIAL_PURCHASE':
      case 'RENEWAL':
      case 'PRODUCT_CHANGE':
        await handleSubscriptionActive(webhook);
        break;

      case 'CANCELLATION':
        // Don't downgrade immediately on cancellation - wait for expiration
        await handleCancellation(webhook);
        break;

      case 'EXPIRATION':
      case 'BILLING_ISSUE':
        await handleSubscriptionInactive(webhook);
        break;

      case 'UNCANCELLATION':
        await handleSubscriptionActive(webhook);
        break;

      case 'NON_RENEWING_PURCHASE':
        // Handle one-time purchases if applicable
        console.log(`[RevenueCat] Non-renewing purchase for user ${userId}`);
        break;

      default:
        console.log(`[RevenueCat] Unhandled event type: ${eventType}`);
    }

    return res.status(200).json({ received: true });
  } catch (error) {
    console.error('[RevenueCat] Webhook error:', error);
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error'
    });
  }
}

/**
 * Verify webhook signature using HMAC SHA256
 */
function verifyWebhookSignature(
  payload: string,
  signature: string,
  secret: string
): boolean {
  try {
    const hmac = crypto.createHmac('sha256', secret);
    const expectedSignature = hmac.update(payload).digest('hex');
    return signature === expectedSignature;
  } catch (error) {
    console.error('[RevenueCat] Signature verification error:', error);
    return false;
  }
}

/**
 * Handle subscription activation (purchase, renewal, reactivation)
 */
async function handleSubscriptionActive(webhook: RevenueCatWebhook) {
  const userId = webhook.event.app_user_id;
  const expiresAt = webhook.event.expiration_at_ms
    ? new Date(webhook.event.expiration_at_ms).toISOString()
    : null;

  // Determine tier based on entitlements
  const tier = webhook.event.entitlement_ids.includes('premium') ? 'premium' : 'free';

  console.log(`[RevenueCat] Updating user ${userId} to ${tier}, expires: ${expiresAt}`);

  // Update user in database
  const { error } = await supabase
    .from('users')
    .update({
      tier,
      subscription_status: 'active',
      subscription_expires_at: expiresAt,
    })
    .eq('id', userId);

  if (error) {
    console.error(`[RevenueCat] Error updating user ${userId}:`, error);
    throw error;
  }

  console.log(`[RevenueCat] ✅ User ${userId} upgraded to ${tier}`);
}

/**
 * Handle subscription cancellation (but not expired yet)
 */
async function handleCancellation(webhook: RevenueCatWebhook) {
  const userId = webhook.event.app_user_id;
  const expiresAt = webhook.event.expiration_at_ms
    ? new Date(webhook.event.expiration_at_ms).toISOString()
    : null;

  console.log(`[RevenueCat] User ${userId} cancelled, will expire: ${expiresAt}`);

  // Update status to cancelled but keep premium tier until expiration
  const { error } = await supabase
    .from('users')
    .update({
      subscription_status: 'cancelled',
      subscription_expires_at: expiresAt,
    })
    .eq('id', userId);

  if (error) {
    console.error(`[RevenueCat] Error updating user ${userId}:`, error);
    throw error;
  }

  console.log(`[RevenueCat] ⚠️ User ${userId} subscription cancelled (active until ${expiresAt})`);
}

/**
 * Handle subscription inactivation (expired, billing issue)
 */
async function handleSubscriptionInactive(webhook: RevenueCatWebhook) {
  const userId = webhook.event.app_user_id;

  console.log(`[RevenueCat] User ${userId} subscription expired/inactive`);

  // Downgrade to free tier
  const { error } = await supabase
    .from('users')
    .update({
      tier: 'free',
      subscription_status: 'inactive',
      subscription_expires_at: null,
    })
    .eq('id', userId);

  if (error) {
    console.error(`[RevenueCat] Error updating user ${userId}:`, error);
    throw error;
  }

  console.log(`[RevenueCat] ⬇️ User ${userId} downgraded to free`);
}
