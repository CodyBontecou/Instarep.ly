import { VercelRequest, VercelResponse } from '@vercel/node';
import { supabase } from '../../lib/supabase';
import { addPurchasedCredits } from '../../lib/credit-system';
import { getCreditAmountByProductId } from '../../lib/subscription-tiers';
import { jwtVerify, createRemoteJWKSet } from 'jose';
import { webhookLogger, creditLogger } from '../../lib/logger';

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
  const startTime = Date.now();

  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const notification = req.body as AppleNotification;

    if (!notification.signedPayload) {
      webhookLogger.warn('Missing signedPayload in Apple webhook');
      return res.status(400).json({ error: 'Missing signedPayload' });
    }

    // Verify and decode the signed payload using Apple's public keys
    // In production, signature verification is enforced for security
    const payload = await verifyAndDecodeJWS(notification.signedPayload);

    webhookLogger.webhook({
      provider: 'apple',
      type: payload.notificationType,
      status: 'received',
      context: {
        subtype: payload.subtype,
        uuid: payload.notificationUUID,
        environment: payload.data.environment,
      },
    });

    // Check for duplicate notifications using UUID
    const isDuplicate = await checkDuplicateNotification(payload.notificationUUID);
    if (isDuplicate) {
      webhookLogger.webhook({
        provider: 'apple',
        type: payload.notificationType,
        status: 'duplicate',
        context: { uuid: payload.notificationUUID },
      });
      return res.status(200).json({ received: true, duplicate: true });
    }

    // Decode transaction info if present
    let transactionInfo: TransactionInfo | null = null;

    if (payload.data.signedTransactionInfo) {
      transactionInfo = await verifyAndDecodeJWS(payload.data.signedTransactionInfo);
    }

    // Process notification based on type
    await processNotification(payload, transactionInfo);

    // Store notification UUID to prevent duplicates
    await storeNotificationUUID(payload.notificationUUID);

    // Log successful processing with performance metrics
    const durationMs = Date.now() - startTime;
    webhookLogger.webhook({
      provider: 'apple',
      type: payload.notificationType,
      status: 'processed',
      context: {
        uuid: payload.notificationUUID,
        durationMs,
      },
    });

    return res.status(200).json({ received: true });
  } catch (error) {
    const durationMs = Date.now() - startTime;
    webhookLogger.error('Apple webhook processing failed', error, { durationMs });

    // Differentiate between retryable and non-retryable errors
    // Apple will retry webhooks that return 5xx status codes (up to 6 times over 72 hours)
    // Apple will NOT retry webhooks that return 4xx status codes
    if (error instanceof Error) {
      if (isRetryableError(error)) {
        // Return 503 (Service Unavailable) for transient errors
        // This signals Apple to retry the webhook
        webhookLogger.security({
          type: 'suspicious_activity',
          message: 'Retryable webhook error',
          context: { error: error.message, retryable: true },
        });

        return res.status(503).json({
          error: 'Service temporarily unavailable',
          message: error.message,
          retryable: true
        });
      } else {
        // Return 400 (Bad Request) for permanent errors
        // This signals Apple NOT to retry (data is invalid)
        webhookLogger.security({
          type: 'invalid_signature',
          message: 'Non-retryable webhook error',
          context: { error: error.message, retryable: false },
        });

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
 * Apple's JWK Set URL for App Store Server API
 * https://developer.apple.com/documentation/appstoreservernotifications/jwsdecodedheader
 */
const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';
const JWKS = createRemoteJWKSet(new URL(APPLE_JWKS_URL));

/**
 * Verify and decode JWS (JSON Web Signature) using Apple's public keys
 * Production: Verifies signature for security
 * Development: Can skip verification for testing
 */
async function verifyAndDecodeJWS(jws: string): Promise<any> {
  const isProduction = process.env.NODE_ENV === 'production';
  const skipVerification = process.env.SKIP_APPLE_JWS_VERIFICATION === 'true';

  // In production, ALWAYS verify unless explicitly disabled (dangerous!)
  if (isProduction && !skipVerification) {
    try {
      const { payload } = await jwtVerify(jws, JWKS, {
        issuer: 'https://appleid.apple.com',
      });
      console.log('[Apple] ✓ JWS signature verified');
      return payload;
    } catch (error) {
      console.error('[Apple] ❌ JWS signature verification failed:', error);
      throw new Error('Invalid JWS signature');
    }
  }

  // Development mode: Basic decoding without verification
  // WARNING: Only use in development/testing!
  if (!isProduction || skipVerification) {
    if (skipVerification) {
      console.warn('[Apple] ⚠️ WARNING: Skipping JWS verification (DANGEROUS in production!)');
    } else {
      console.log('[Apple] Development mode: Decoding JWS without verification');
    }

    const parts = jws.split('.');
    if (parts.length !== 3) {
      throw new Error('Invalid JWS format');
    }

    const payload = parts[1];
    const decodedPayload = Buffer.from(payload, 'base64').toString('utf-8');
    return JSON.parse(decodedPayload);
  }

  throw new Error('JWS verification configuration error');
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
    webhookLogger.error('Unknown product ID in webhook', undefined, {
      productId: transactionInfo.productId,
      transactionId: transactionInfo.transactionId,
    });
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
      webhookLogger.info('Credits already added (idempotent)', {
        userId,
        transactionId: transactionInfo.transactionId,
        creditAmount: creditInfo.credits,
        balance: result.creditBalance,
      });
    } else {
      creditLogger.creditTransaction({
        action: 'purchase',
        userId,
        transactionId: transactionInfo.transactionId,
        creditAmount: creditInfo.credits,
        balance: result.creditBalance,
        source: 'webhook',
      });
    }
  } catch (error) {
    webhookLogger.error('Failed to add credits via webhook', error, {
      userId,
      transactionId: transactionInfo.transactionId,
    });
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
