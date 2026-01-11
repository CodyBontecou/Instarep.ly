import type { VercelRequest, VercelResponse } from '@vercel/node';
import {
  verifyAppleJWS,
  validateBundleId,
  isSubscriptionTransaction,
  getExpirationDate,
} from '../lib/apple-verification';
import { upsertSubscription } from '../lib/subscription-system';
import { apiLogger as logger } from '../lib/logger';

const BUNDLE_ID = 'com.isotech.InstaReply';

interface VerifySubscriptionRequest {
  deviceId: string;
  transactionJWS: string;
}

interface VerifySubscriptionResponse {
  success: boolean;
  expiresAt?: string;
  error?: string;
}

export default async function handler(
  req: VercelRequest,
  res: VercelResponse
) {
  // Only allow POST
  if (req.method !== 'POST') {
    return res.status(405).json({
      success: false,
      error: 'Method not allowed',
    });
  }

  try {
    const { deviceId, transactionJWS } = req.body as VerifySubscriptionRequest;

    // Validate request
    if (!deviceId || typeof deviceId !== 'string') {
      return res.status(400).json({
        success: false,
        error: 'Missing or invalid deviceId',
      });
    }

    if (!transactionJWS || typeof transactionJWS !== 'string') {
      return res.status(400).json({
        success: false,
        error: 'Missing or invalid transactionJWS',
      });
    }

    // Verify the JWS token with Apple
    let transaction;
    try {
      transaction = await verifyAppleJWS(transactionJWS);
    } catch (error) {
      logger.error('Failed to verify Apple JWS', {
        error: error instanceof Error ? error.message : 'Unknown error',
        deviceId,
      });
      return res.status(400).json({
        success: false,
        error: 'Invalid transaction signature',
      });
    }

    // Validate bundle ID
    if (!validateBundleId(transaction, BUNDLE_ID)) {
      logger.error('Bundle ID mismatch', {
        expected: BUNDLE_ID,
        received: transaction.bundleId,
        deviceId,
      });
      return res.status(400).json({
        success: false,
        error: 'Invalid bundle ID',
      });
    }

    // Ensure this is a subscription transaction
    if (!isSubscriptionTransaction(transaction)) {
      logger.error('Not a subscription transaction', {
        type: transaction.type,
        deviceId,
      });
      return res.status(400).json({
        success: false,
        error: 'Not a subscription transaction',
      });
    }

    // Get expiration date
    const expiresAt = getExpirationDate(transaction);
    if (!expiresAt) {
      logger.error('No expiration date in transaction', {
        transactionId: transaction.transactionId,
        deviceId,
      });
      return res.status(400).json({
        success: false,
        error: 'No expiration date in transaction',
      });
    }

    // Save subscription to database
    await upsertSubscription(
      deviceId,
      transaction.originalTransactionId,
      transaction.productId,
      expiresAt
    );

    logger.info('Subscription verified and saved', {
      deviceId,
      productId: transaction.productId,
      originalTransactionId: transaction.originalTransactionId,
      expiresAt: expiresAt.toISOString(),
      environment: transaction.environment,
    });

    return res.status(200).json({
      success: true,
      expiresAt: expiresAt.toISOString(),
    });
  } catch (error) {
    logger.error('Unexpected error in verify-subscription', {
      error: error instanceof Error ? error.message : 'Unknown error',
    });
    return res.status(500).json({
      success: false,
      error: 'Internal server error',
    });
  }
}
