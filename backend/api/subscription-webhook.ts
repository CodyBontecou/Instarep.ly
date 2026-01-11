import type { VercelRequest, VercelResponse } from '@vercel/node';
import {
  verifyAppleNotification,
  extractTransactionFromNotification,
  getExpirationDate,
  AppleNotificationPayload,
} from '../lib/apple-verification';
import {
  upsertSubscription,
  expireSubscription,
  revokeSubscription,
  getSubscriptionByTransactionId,
} from '../lib/subscription-system';
import { webhookLogger as logger } from '../lib/logger';

/**
 * App Store Server Notifications V2 Webhook Handler
 *
 * Handles subscription lifecycle events from Apple:
 * - SUBSCRIBED: Initial purchase or resubscribe
 * - DID_RENEW: Successful renewal
 * - EXPIRED: Subscription expired
 * - DID_FAIL_TO_RENEW: Renewal failed
 * - REVOKE: Family sharing access revoked
 * - REFUND: Subscription was refunded
 */

interface WebhookRequest {
  signedPayload: string;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const { signedPayload } = req.body as WebhookRequest;

    if (!signedPayload || typeof signedPayload !== 'string') {
      logger.error('Missing signedPayload in webhook request');
      return res.status(400).json({ error: 'Missing signedPayload' });
    }

    // Verify the notification
    let notification: AppleNotificationPayload;
    try {
      notification = await verifyAppleNotification(signedPayload);
    } catch (error) {
      logger.error('Failed to verify Apple notification', {
        error: error instanceof Error ? error.message : 'Unknown error',
      });
      return res.status(400).json({ error: 'Invalid notification signature' });
    }

    logger.info('Received App Store notification', {
      notificationType: notification.notificationType,
      subtype: notification.subtype,
      notificationUUID: notification.notificationUUID,
      environment: notification.data?.environment,
    });

    // Handle the notification based on type
    await handleNotification(notification);

    // Always return 200 to acknowledge receipt
    return res.status(200).json({ success: true });
  } catch (error) {
    logger.error('Unexpected error in subscription-webhook', {
      error: error instanceof Error ? error.message : 'Unknown error',
    });
    // Still return 200 to prevent Apple from retrying
    // Log the error for investigation
    return res.status(200).json({ success: true, note: 'Error logged' });
  }
}

async function handleNotification(notification: AppleNotificationPayload): Promise<void> {
  const { notificationType, subtype } = notification;

  // Extract transaction info if available
  const transaction = await extractTransactionFromNotification(notification);

  switch (notificationType) {
    case 'SUBSCRIBED':
    case 'DID_RENEW':
      // Subscription created or renewed
      await handleSubscriptionActive(notification, transaction);
      break;

    case 'EXPIRED':
    case 'DID_FAIL_TO_RENEW':
    case 'GRACE_PERIOD_EXPIRED':
      // Subscription ended
      await handleSubscriptionExpired(notification, transaction);
      break;

    case 'REVOKE':
    case 'REFUND':
      // Subscription revoked/refunded
      await handleSubscriptionRevoked(notification, transaction);
      break;

    case 'DID_CHANGE_RENEWAL_STATUS':
      // User changed auto-renew status - log but don't change subscription
      logger.info('Renewal status changed', {
        subtype,
        notificationUUID: notification.notificationUUID,
      });
      break;

    case 'DID_CHANGE_RENEWAL_PREF':
      // User changed to different subscription plan - will take effect at renewal
      logger.info('Renewal preference changed', {
        subtype,
        notificationUUID: notification.notificationUUID,
      });
      break;

    case 'OFFER_REDEEMED':
      // User redeemed an offer
      await handleSubscriptionActive(notification, transaction);
      break;

    case 'RENEWAL_EXTENDED':
    case 'RENEWAL_EXTENSION':
      // Subscription extended (e.g., due to billing issue resolution)
      await handleSubscriptionActive(notification, transaction);
      break;

    case 'TEST':
      // Test notification from App Store Connect
      logger.info('Received test notification from Apple');
      break;

    default:
      logger.warn('Unhandled notification type', {
        notificationType,
        subtype,
      });
  }
}

async function handleSubscriptionActive(
  notification: AppleNotificationPayload,
  transaction: Awaited<ReturnType<typeof extractTransactionFromNotification>>
): Promise<void> {
  if (!transaction) {
    logger.error('No transaction info in active subscription notification', {
      notificationType: notification.notificationType,
      notificationUUID: notification.notificationUUID,
    });
    return;
  }

  const expiresAt = getExpirationDate(transaction);
  if (!expiresAt) {
    logger.error('No expiration date in transaction', {
      transactionId: transaction.transactionId,
    });
    return;
  }

  // Get existing subscription to find device ID
  const existing = await getSubscriptionByTransactionId(transaction.originalTransactionId);

  if (!existing) {
    // This is a new subscription from webhook - we don't have the device ID yet
    // The device will sync when the app calls verify-subscription
    logger.info('New subscription from webhook, waiting for device sync', {
      originalTransactionId: transaction.originalTransactionId,
      productId: transaction.productId,
      expiresAt: expiresAt.toISOString(),
    });
    return;
  }

  // Update existing subscription
  await upsertSubscription(
    existing.device_id,
    transaction.originalTransactionId,
    transaction.productId,
    expiresAt
  );

  logger.info('Subscription updated via webhook', {
    deviceId: existing.device_id,
    productId: transaction.productId,
    expiresAt: expiresAt.toISOString(),
    notificationType: notification.notificationType,
  });
}

async function handleSubscriptionExpired(
  notification: AppleNotificationPayload,
  transaction: Awaited<ReturnType<typeof extractTransactionFromNotification>>
): Promise<void> {
  if (!transaction) {
    logger.error('No transaction info in expired subscription notification', {
      notificationType: notification.notificationType,
      notificationUUID: notification.notificationUUID,
    });
    return;
  }

  await expireSubscription(transaction.originalTransactionId);

  logger.info('Subscription expired via webhook', {
    originalTransactionId: transaction.originalTransactionId,
    notificationType: notification.notificationType,
    subtype: notification.subtype,
  });
}

async function handleSubscriptionRevoked(
  notification: AppleNotificationPayload,
  transaction: Awaited<ReturnType<typeof extractTransactionFromNotification>>
): Promise<void> {
  if (!transaction) {
    logger.error('No transaction info in revoked subscription notification', {
      notificationType: notification.notificationType,
      notificationUUID: notification.notificationUUID,
    });
    return;
  }

  await revokeSubscription(transaction.originalTransactionId);

  logger.info('Subscription revoked via webhook', {
    originalTransactionId: transaction.originalTransactionId,
    notificationType: notification.notificationType,
    subtype: notification.subtype,
  });
}
