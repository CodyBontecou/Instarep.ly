import { Hono } from 'hono';
import { Env } from '../types';
import {
  getPurchaseByTransactionId,
  updatePurchaseStatus,
  getUserCredits,
  updateUserCredits,
  ensureUserCredits,
} from '../lib/database';
import { addPurchasedCredits } from '../lib/credit-system';

export const webhookRoutes = new Hono<{ Bindings: Env }>();

// Credit packages mapping
const CREDIT_PACKAGES: Record<string, number> = {
  'credits_10': 10,
  'credits_50': 50,
  'credits_100': 100,
  'credits_500': 500,
};

/**
 * POST /api/webhooks/apple
 * Handle Apple App Store Server Notifications V2
 */
webhookRoutes.post('/apple', async (c) => {
  try {
    const body = await c.req.json();
    const { signedPayload } = body;

    if (!signedPayload) {
      return c.json({ error: 'Missing signedPayload' }, 400);
    }

    // Decode the JWS (we're not fully verifying in this example)
    // In production, verify the signature using Apple's certificates
    const parts = signedPayload.split('.');
    if (parts.length !== 3) {
      return c.json({ error: 'Invalid JWS format' }, 400);
    }

    const payload = JSON.parse(atob(parts[1]));
    const { notificationType, data } = payload;

    console.log('Apple webhook received:', notificationType);

    const db = c.env.DB;

    // Handle different notification types
    switch (notificationType) {
      case 'DID_CHANGE_RENEWAL_STATUS':
      case 'DID_RENEW':
      case 'SUBSCRIBED':
        // Handle subscription events if we add subscriptions
        console.log('Subscription event:', notificationType);
        break;

      case 'CONSUMPTION_REQUEST':
        // Apple is requesting consumption info
        console.log('Consumption request received');
        break;

      case 'ONE_TIME_CHARGE':
        // Handle one-time purchase (credits)
        await handleOneTimePurchase(db, data);
        break;

      case 'REFUND':
      case 'REFUND_DECLINED':
        // Handle refund events
        await handleRefund(db, data, notificationType === 'REFUND');
        break;

      default:
        console.log('Unhandled notification type:', notificationType);
    }

    return c.json({ success: true });
  } catch (error) {
    console.error('Apple webhook error:', error);
    return c.json({ error: 'Webhook processing failed' }, 500);
  }
});

/**
 * Handle one-time purchase from webhook
 */
async function handleOneTimePurchase(db: D1Database, data: any): Promise<void> {
  const transactionInfo = data.signedTransactionInfo;
  if (!transactionInfo) return;

  // Decode transaction info
  const parts = transactionInfo.split('.');
  if (parts.length !== 3) return;

  const transaction = JSON.parse(atob(parts[1]));
  const { transactionId, productId, appAccountToken } = transaction;

  // appAccountToken should be the user_id we set during purchase
  const userId = appAccountToken;
  if (!userId) {
    console.error('No user ID in transaction');
    return;
  }

  // Get credits for product
  const credits = CREDIT_PACKAGES[productId];
  if (!credits) {
    console.error('Unknown product:', productId);
    return;
  }

  // Add credits (handles deduplication)
  const result = await addPurchasedCredits(db, {
    userId,
    transactionId,
    productId,
    creditAmount: credits,
    receiptData: '',
  });

  if (result.alreadyProcessed) {
    console.log(`Transaction ${transactionId} already processed`);
    return;
  }

  console.log(`Added ${credits} credits for user ${userId}`);
}

/**
 * Handle refund from webhook
 */
async function handleRefund(db: D1Database, data: any, wasRefunded: boolean): Promise<void> {
  if (!wasRefunded) return;

  const transactionInfo = data.signedTransactionInfo;
  if (!transactionInfo) return;

  const parts = transactionInfo.split('.');
  if (parts.length !== 3) return;

  const transaction = JSON.parse(atob(parts[1]));
  const { transactionId } = transaction;

  // Find the purchase
  const purchase = await getPurchaseByTransactionId(db, transactionId);
  if (!purchase) return;

  // Mark as refunded
  await updatePurchaseStatus(db, transactionId, 'refunded');

  // Remove credits (don't go negative)
  const credits = await getUserCredits(db, purchase.user_id);
  if (credits) {
    const newBalance = Math.max(0, credits.credit_balance - purchase.credits_purchased);
    await updateUserCredits(db, purchase.user_id, { credit_balance: newBalance });
  }

  console.log(`Refund processed for transaction ${transactionId}`);
}
