import * as jose from 'jose';

/**
 * Apple JWS Verification Utility
 *
 * Verifies StoreKit 2 JWS tokens using Apple's public keys.
 * Supports both production and sandbox environments.
 */

// Apple's JWKS endpoints
const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';

// Cache for Apple's public keys
let jwksCache: jose.JWTVerifyGetKey | null = null;
let jwksCacheTime: number = 0;
const JWKS_CACHE_TTL = 60 * 60 * 1000; // 1 hour

/**
 * StoreKit 2 Transaction payload structure
 */
export interface AppleTransactionPayload {
  transactionId: string;
  originalTransactionId: string;
  bundleId: string;
  productId: string;
  purchaseDate: number; // milliseconds since epoch
  originalPurchaseDate: number;
  expiresDate?: number; // milliseconds since epoch (for subscriptions)
  quantity: number;
  type: 'Auto-Renewable Subscription' | 'Non-Consumable' | 'Consumable' | 'Non-Renewing Subscription';
  appAccountToken?: string;
  inAppOwnershipType: 'PURCHASED' | 'FAMILY_SHARED';
  signedDate: number;
  environment: 'Production' | 'Sandbox';
  transactionReason?: 'PURCHASE' | 'RENEWAL';
  storefront: string;
  storefrontId: string;
  price?: number;
  currency?: string;
  offerType?: number;
  offerIdentifier?: string;
}

/**
 * App Store Server Notification V2 payload structure
 */
export interface AppleNotificationPayload {
  notificationType:
    | 'CONSUMPTION_REQUEST'
    | 'DID_CHANGE_RENEWAL_PREF'
    | 'DID_CHANGE_RENEWAL_STATUS'
    | 'DID_FAIL_TO_RENEW'
    | 'DID_RENEW'
    | 'EXPIRED'
    | 'GRACE_PERIOD_EXPIRED'
    | 'OFFER_REDEEMED'
    | 'PRICE_INCREASE'
    | 'REFUND'
    | 'REFUND_DECLINED'
    | 'REFUND_REVERSED'
    | 'RENEWAL_EXTENDED'
    | 'RENEWAL_EXTENSION'
    | 'REVOKE'
    | 'SUBSCRIBED'
    | 'TEST';
  subtype?:
    | 'INITIAL_BUY'
    | 'RESUBSCRIBE'
    | 'DOWNGRADE'
    | 'UPGRADE'
    | 'AUTO_RENEW_ENABLED'
    | 'AUTO_RENEW_DISABLED'
    | 'VOLUNTARY'
    | 'BILLING_RETRY'
    | 'PRICE_INCREASE'
    | 'GRACE_PERIOD'
    | 'BILLING_RECOVERY'
    | 'PENDING'
    | 'ACCEPTED'
    | 'SUMMARY'
    | 'FAILURE';
  notificationUUID: string;
  data?: {
    appAppleId?: number;
    bundleId: string;
    bundleVersion?: string;
    environment: 'Production' | 'Sandbox';
    signedTransactionInfo?: string;
    signedRenewalInfo?: string;
  };
  version: string;
  signedDate: number;
}

/**
 * Get or create cached JWKS client for Apple's public keys
 */
async function getJwksClient(): Promise<jose.JWTVerifyGetKey> {
  const now = Date.now();

  if (jwksCache && now - jwksCacheTime < JWKS_CACHE_TTL) {
    return jwksCache;
  }

  jwksCache = jose.createRemoteJWKSet(new URL(APPLE_JWKS_URL));
  jwksCacheTime = now;

  return jwksCache;
}

/**
 * Verify an Apple JWS token and return the decoded payload
 * @param jwsToken - The JWS token from StoreKit 2
 * @returns The decoded transaction payload
 * @throws Error if verification fails
 */
export async function verifyAppleJWS(jwsToken: string): Promise<AppleTransactionPayload> {
  try {
    const jwks = await getJwksClient();

    const { payload } = await jose.jwtVerify(jwsToken, jwks, {
      algorithms: ['ES256'],
    });

    // Cast and return the payload
    return payload as unknown as AppleTransactionPayload;
  } catch (error) {
    if (error instanceof jose.errors.JWSSignatureVerificationFailed) {
      throw new Error('Invalid Apple JWS signature');
    }
    if (error instanceof jose.errors.JWTExpired) {
      throw new Error('Apple JWS token has expired');
    }
    console.error('Error verifying Apple JWS:', error);
    throw new Error('Failed to verify Apple JWS token');
  }
}

/**
 * Verify an App Store Server Notification V2 signed payload
 * @param signedPayload - The signed payload from Apple's webhook
 * @returns The decoded notification payload
 * @throws Error if verification fails
 */
export async function verifyAppleNotification(
  signedPayload: string
): Promise<AppleNotificationPayload> {
  try {
    const jwks = await getJwksClient();

    const { payload } = await jose.jwtVerify(signedPayload, jwks, {
      algorithms: ['ES256'],
    });

    return payload as unknown as AppleNotificationPayload;
  } catch (error) {
    console.error('Error verifying Apple notification:', error);
    throw new Error('Failed to verify Apple notification');
  }
}

/**
 * Extract the transaction info from a notification and verify it
 * @param notification - The verified notification payload
 * @returns The decoded transaction payload, or null if no transaction info
 */
export async function extractTransactionFromNotification(
  notification: AppleNotificationPayload
): Promise<AppleTransactionPayload | null> {
  if (!notification.data?.signedTransactionInfo) {
    return null;
  }

  return verifyAppleJWS(notification.data.signedTransactionInfo);
}

/**
 * Validate that a transaction is for our app
 * @param transaction - The decoded transaction payload
 * @param expectedBundleId - The expected bundle ID
 * @returns true if valid
 */
export function validateBundleId(
  transaction: AppleTransactionPayload,
  expectedBundleId: string
): boolean {
  return transaction.bundleId === expectedBundleId;
}

/**
 * Check if a transaction is a subscription
 */
export function isSubscriptionTransaction(transaction: AppleTransactionPayload): boolean {
  return (
    transaction.type === 'Auto-Renewable Subscription' ||
    transaction.type === 'Non-Renewing Subscription'
  );
}

/**
 * Get expiration date from a subscription transaction
 * @param transaction - The decoded transaction payload
 * @returns The expiration Date, or null if not a subscription
 */
export function getExpirationDate(transaction: AppleTransactionPayload): Date | null {
  if (!transaction.expiresDate) {
    return null;
  }
  return new Date(transaction.expiresDate);
}
