import { VercelRequest, VercelResponse } from '@vercel/node';
import { supabase } from '../../lib/supabase';
import { addPurchasedCredits } from '../../lib/credit-system';
import { getCreditAmountByProductId } from '../../lib/subscription-tiers';

/**
 * Apple App Store Server Notifications V2
 * https://developer.apple.com/documentation/appstoreservernotifications
 *
 * Apple sends signed JWS (JSON Web Signature) notifications
 * We validate and process purchase events (credit packs)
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
  };
  version: string;
  signedDate: number;
}

interface TransactionInfo {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  purchaseDate: number;
  quantity: number;
  type: 'Auto-Renewable Subscription' | 'Non-Consumable' | 'Consumable';
  revocationDate?: number;
  revocationReason?: number;
}

/**
 * Determine if an error is retryable (transient) or permanent
 */
function isRetryableError(error: Error): boolean {
  const errorMessage = error.message.toLowerCase();

  // Network/database errors - retryable
  if (errorMessage.includes('timeout')) return true;
  if (errorMessage.includes('econnreset')) return true;
  if (errorMessage.includes('econnrefused')) return true;
  if (errorMessage.includes('network')) return true;
  if (errorMessage.includes('database')) return true;
  if (errorMessage.includes('unavailable')) return true;

  // Parsing/validation errors - non-retryable
  if (errorMessage.includes('invalid')) return false;
  if (errorMessage.includes('parse')) return false;
  if (errorMessage.includes('malformed')) return false;

  // Default to retryable for unknown errors (safer to retry)
  return true;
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

    // Decode transaction info if present
    let transactionInfo: TransactionInfo | null = null;

    if (payload.data.signedTransactionInfo) {
      transactionInfo = decodeJWS(payload.data.signedTransactionInfo);
    }

    // Process notification based on type
    await processNotification(payload, transactionInfo);

    // Store notification UUID to prevent duplicates
    await storeNotificationUUID(payload.notificationUUID);

    return res.status(200).json({ received: true });
  } catch (error) {
    console.error('[Apple] Webhook error:', error);

    // Differentiate between retryable and non-retryable errors
    // Apple will retry webhooks that return 5xx status codes (up to 6 times over 72 hours)
    // Apple will NOT retry webhooks that return 4xx status codes
    if (error instanceof Error) {
      if (isRetryableError(error)) {
        // Return 503 (Service Unavailable) for transient errors
        // This signals Apple to retry the webhook
        return res.status(503).json({
          error: 'Service temporarily unavailable',
          message: error.message,
          retryable: true
        });
      } else {
        // Return 400 (Bad Request) for permanent errors
        // This signals Apple NOT to retry (data is invalid)
        return res.status(400).json({
          error: 'Bad request',
          message: error.message,
          retryable: false
        });
      }
    }

    // Unknown error type - default to retryable
    return res.status(503).json({
      error: 'Service temporarily unavailable',
      message: 'Unknown error',
      retryable: true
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
 * Find transaction with retry logic to handle race conditions
 * Retries with exponential backoff when transaction not found (webhook arriving before purchase endpoint)
 */
async function findTransactionWithRetry(
  transactionId: string,
  maxRetries: number = 3
): Promise<{ user_id: string; product_id: string; credit_amount: number } | null> {
  const initialDelayMs = 500;

  for (let attempt = 0; attempt < maxRetries; attempt++) {
    const { data: transaction, error } = await supabase
      .from('credit_transactions')
      .select('user_id, product_id, credit_amount')
      .eq('transaction_id', transactionId)
      .single();

    if (!error && transaction) {
      if (attempt > 0) {
        console.log(`[Apple] Transaction ${transactionId} found on attempt ${attempt + 1}`);
      }
      return transaction;
    }

    // If not the last attempt, wait before retrying
    if (attempt < maxRetries - 1) {
      const delayMs = initialDelayMs * Math.pow(2, attempt); // 500ms, 1s, 2s
      console.log(`[Apple] Transaction ${transactionId} not found, retrying in ${delayMs}ms (attempt ${attempt + 1}/${maxRetries})`);
      await new Promise(resolve => setTimeout(resolve, delayMs));
    }
  }

  console.log(`[Apple] Transaction ${transactionId} not found after ${maxRetries} attempts - purchase may not have been processed via direct API yet`);
  return null;
}

/**
 * Process notification based on type
 */
async function processNotification(
  payload: DecodedPayload,
  transactionInfo: TransactionInfo | null
): Promise<void> {
  if (!transactionInfo) {
    console.log('[Apple] No transaction info, skipping');
    return;
  }

  // Only process consumable purchases (credit packs)
  if (transactionInfo.type !== 'Consumable') {
    console.log(`[Apple] Ignoring non-consumable transaction type: ${transactionInfo.type}`);
    return;
  }

  // Find user by looking up the transaction in credit_transactions table with retry
  // The /api/credit-purchase endpoint creates this record when processing purchases
  // Retry logic handles race condition where webhook arrives before purchase endpoint completes
  const transaction = await findTransactionWithRetry(transactionInfo.transactionId);

  if (!transaction) {
    console.log(`[Apple] User not found for transaction ${transactionInfo.transactionId} after retries - skipping notification`);
    return;
  }

  const userId = transaction.user_id;

  switch (payload.notificationType) {
    case 'CONSUMPTION_REQUEST':
    case 'ONE_TIME_CHARGE':
      // Consumable purchase completed
      // Use idempotent credit addition (will skip if already processed)
      console.log(`[Apple] Processing ${payload.notificationType} for user ${userId}, transaction ${transactionInfo.transactionId}`);
      await handleCreditPurchase(userId, transactionInfo);
      break;

    case 'REFUND':
      // Refund issued for credit purchase
      await handleRefund(userId, transactionInfo);
      break;

    case 'REVOKE':
      // Purchase revoked (Family Sharing)
      await handleRefund(userId, transactionInfo);
      break;

    default:
      console.log(`[Apple] Unhandled notification type for consumables: ${payload.notificationType}`);
  }
}

/**
 * Handle credit purchase
 */
async function handleCreditPurchase(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  const creditInfo = getCreditAmountByProductId(transactionInfo.productId);

  if (!creditInfo) {
    console.error(`[Apple] Unknown product ID: ${transactionInfo.productId}`);
    return;
  }

  // Add credits using idempotent function (will skip if transaction already processed)
  try {
    const result = await addPurchasedCredits({
      userId,
      transactionId: transactionInfo.transactionId,
      productId: transactionInfo.productId,
      creditAmount: creditInfo.credits,
      receiptData: '', // Webhook doesn't have receipt data
    });

    if (result.alreadyProcessed) {
      console.log(`[Apple] Credits already added for transaction ${transactionInfo.transactionId} (idempotent check)`);
    } else {
      console.log(`[Apple] Added ${creditInfo.credits} credits to user ${userId} for ${transactionInfo.productId} (new balance: ${result.creditBalance})`);
    }
  } catch (error) {
    console.error('[Apple] Failed to add credits:', error);
  }
}

/**
 * Handle refund - remove credits
 */
async function handleRefund(
  userId: string,
  transactionInfo: TransactionInfo
): Promise<void> {
  const creditInfo = getCreditAmountByProductId(transactionInfo.productId);

  if (!creditInfo) {
    console.error(`[Apple] Unknown product ID for refund: ${transactionInfo.productId}`);
    return;
  }

  // Remove credits from user's balance (but don't go negative)
  try {
    const { data: user } = await supabase
      .from('users')
      .select('credit_balance')
      .eq('id', userId)
      .single();

    if (user) {
      const newBalance = Math.max(0, user.credit_balance - creditInfo.credits);

      await supabase
        .from('users')
        .update({ credit_balance: newBalance })
        .eq('id', userId);

      console.log(`[Apple] Removed ${creditInfo.credits} credits from user ${userId} due to refund (new balance: ${newBalance})`);
    }
  } catch (error) {
    console.error('[Apple] Failed to handle refund:', error);
  }
}
