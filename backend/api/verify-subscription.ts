import type { VercelRequest, VercelResponse } from '@vercel/node';
import { upsertSubscription } from '../lib/subscription-system';
import { apiLogger as logger } from '../lib/logger';

/**
 * Verify and save subscription from iOS client
 *
 * The client (iOS StoreKit 2) verifies the transaction locally before calling this endpoint.
 * We trust the client for immediate activation; App Store Server Notifications
 * will verify and update subscription status for renewals/expirations/revocations.
 */

interface VerifySubscriptionRequest {
  deviceId: string;
  originalTransactionId: string;
  productId: string;
  expiresAt?: string;
}

interface VerifySubscriptionResponse {
  success: boolean;
  expiresAt?: string;
  error?: string;
}

// Valid product IDs for subscriptions
const VALID_PRODUCT_IDS = ['premium_monthly', 'premium_yearly'];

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
    const {
      deviceId,
      originalTransactionId,
      productId,
      expiresAt,
    } = req.body as VerifySubscriptionRequest;

    // Validate request
    if (!deviceId || typeof deviceId !== 'string') {
      return res.status(400).json({
        success: false,
        error: 'Missing or invalid deviceId',
      });
    }

    if (!originalTransactionId || typeof originalTransactionId !== 'string') {
      return res.status(400).json({
        success: false,
        error: 'Missing or invalid originalTransactionId',
      });
    }

    if (!productId || typeof productId !== 'string') {
      return res.status(400).json({
        success: false,
        error: 'Missing or invalid productId',
      });
    }

    // Validate product ID is one of our subscription products
    if (!VALID_PRODUCT_IDS.includes(productId)) {
      logger.error('Invalid product ID', {
        productId,
        deviceId,
        validProducts: VALID_PRODUCT_IDS,
      });
      return res.status(400).json({
        success: false,
        error: 'Invalid product ID',
      });
    }

    // Parse expiration date
    let expirationDate: Date;
    if (expiresAt) {
      expirationDate = new Date(expiresAt);
      if (isNaN(expirationDate.getTime())) {
        return res.status(400).json({
          success: false,
          error: 'Invalid expiresAt date format',
        });
      }
    } else {
      // Default expiration based on product type
      const now = new Date();
      if (productId === 'premium_yearly') {
        expirationDate = new Date(now.getTime() + 365 * 24 * 60 * 60 * 1000);
      } else {
        expirationDate = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
      }
    }

    // Save subscription to database
    await upsertSubscription(
      deviceId,
      originalTransactionId,
      productId,
      expirationDate
    );

    logger.info('Subscription verified and saved', {
      deviceId,
      productId,
      originalTransactionId,
      expiresAt: expirationDate.toISOString(),
    });

    return res.status(200).json({
      success: true,
      expiresAt: expirationDate.toISOString(),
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
