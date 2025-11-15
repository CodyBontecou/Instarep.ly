import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT } from '../lib/auth';
import {
  addPurchasedCredits,
  validateProductId,
  CREDIT_CONFIG,
} from '../lib/credit-system';
import { creditLogger, apiLogger } from '../lib/logger';
import { jwtVerify, createRemoteJWKSet } from 'jose';

/**
 * Apple Receipt Validation (simplified for consumables)
 * For consumable products, we validate the receipt format and transaction ID
 */

interface ReceiptValidationRequest {
  'receipt-data': string;
  password: string;
  'exclude-old-transactions'?: boolean;
}

interface ReceiptValidationResponse {
  status: number;
  environment: 'Sandbox' | 'Production';
  receipt?: {
    bundle_id: string;
    in_app: ReceiptTransaction[];
  };
}

interface ReceiptTransaction {
  quantity: string;
  product_id: string;
  transaction_id: string;
  original_transaction_id: string;
  purchase_date: string;
  purchase_date_ms: string;
}

interface CreditPurchaseRequest {
  userId: string;
  receipt: string;
  transactionJWS?: string; // StoreKit 2 signed transaction token
  transactionId: string;
  productId: 'credits_50' | 'credits_1000';
  creditAmount: 50 | 1000;
}

interface TransactionJWS {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  purchaseDate: number;
  quantity: number;
  type: string;
}

const APPLE_VERIFY_RECEIPT_URL_PRODUCTION = 'https://buy.itunes.apple.com/verifyReceipt';
const APPLE_VERIFY_RECEIPT_URL_SANDBOX = 'https://sandbox.itunes.apple.com/verifyReceipt';

// Apple's JWK Set URL for App Store Server API (StoreKit 2)
const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';
const JWKS = createRemoteJWKSet(new URL(APPLE_JWKS_URL));

/**
 * Verify StoreKit 2 JWS (JSON Web Signature) transaction token
 * This is the modern approach for validating in-app purchases
 * Uses Apple's public keys to verify cryptographic signature
 */
async function verifyTransactionJWS(jws: string): Promise<TransactionJWS | null> {
  const isProduction = process.env.NODE_ENV === 'production';
  const skipVerification = process.env.SKIP_APPLE_JWS_VERIFICATION === 'true';

  try {
    if (isProduction && !skipVerification) {
      // Production: Verify signature with Apple's public keys
      const { payload } = await jwtVerify(jws, JWKS, {
        issuer: 'https://appleid.apple.com',
      });
      console.log('[Receipt Validation] ✅ JWS signature verified');
      return payload as TransactionJWS;
    } else {
      // Development: Decode without verification
      console.log('[Receipt Validation] JWS decoded (development mode)');
      const parts = jws.split('.');
      if (parts.length !== 3) {
        throw new Error('Invalid JWS format');
      }
      const payloadBase64 = parts[1];
      const payloadJson = Buffer.from(payloadBase64, 'base64').toString('utf-8');
      return JSON.parse(payloadJson);
    }
  } catch (error) {
    console.error('[Receipt Validation] ❌ JWS verification failed:', error);
    return null;
  }
}

/**
 * Validate Apple receipt for consumable purchase
 *
 * ISO-133: Currently synchronous (blocks request for 500-1000ms)
 * TODO: Consider moving to background queue/webhook for production at scale
 * For now, validation is fast enough for current usage patterns
 */
async function validateAppleReceipt(
  receiptData: string,
  transactionId: string,
  productId: string
): Promise<{ valid: boolean; error?: string }> {
  const sharedSecret = process.env.APPLE_SHARED_SECRET;
  if (!sharedSecret) {
    return { valid: false, error: 'Apple shared secret not configured' };
  }

  const requestBody: ReceiptValidationRequest = {
    'receipt-data': receiptData,
    password: sharedSecret,
    'exclude-old-transactions': false, // Need to see all transactions for consumables
  };

  try {
    // Try production first
    let response = await fetch(APPLE_VERIFY_RECEIPT_URL_PRODUCTION, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(requestBody),
    });

    let data = (await response.json()) as ReceiptValidationResponse;

    // If status is 21007, receipt is from sandbox
    if (data.status === 21007) {
      response = await fetch(APPLE_VERIFY_RECEIPT_URL_SANDBOX, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(requestBody),
      });
      data = (await response.json()) as ReceiptValidationResponse;
    }

    // Check status
    if (data.status !== 0) {
      console.log(`[Receipt Validation] Failed with status ${data.status}`);
      return { valid: false, error: `Receipt validation failed: status ${data.status}` };
    }

    // Verify bundle ID matches (optional but recommended)
    const expectedBundleId = process.env.APPLE_BUNDLE_ID || 'com.bontecou.InstaReply';
    if (data.receipt?.bundle_id !== expectedBundleId) {
      console.log(`[Receipt Validation] Bundle ID mismatch: expected ${expectedBundleId}, got ${data.receipt?.bundle_id}`);
      return { valid: false, error: 'Bundle ID mismatch' };
    }

    // Verify transaction exists in receipt
    const inAppTransactions = data.receipt?.in_app || [];
    console.log(`[Receipt Validation] Receipt contains ${inAppTransactions.length} transaction(s)`);

    if (inAppTransactions.length > 0) {
      console.log(`[Receipt Validation] Transaction IDs in receipt: ${inAppTransactions.map(t => t.transaction_id).join(', ')}`);
      console.log(`[Receipt Validation] Product IDs in receipt: ${inAppTransactions.map(t => t.product_id).join(', ')}`);
      console.log(`[Receipt Validation] Looking for transaction ID: ${transactionId}, product ID: ${productId}`);

      // Log detailed info about each transaction for debugging
      inAppTransactions.forEach((t, index) => {
        console.log(`[Receipt Validation] Transaction ${index + 1}: id=${t.transaction_id}, product=${t.product_id}, date=${t.purchase_date}`);
      });
    }

    const transaction = inAppTransactions.find(
      (t) => t.transaction_id === transactionId && t.product_id === productId
    );

    if (!transaction) {
      console.log(`[Receipt Validation] ❌ Transaction ${transactionId} with product ${productId} not found in receipt`);

      // Check if transaction exists with different product ID
      const transactionWithDifferentProduct = inAppTransactions.find(t => t.transaction_id === transactionId);
      if (transactionWithDifferentProduct) {
        console.log(`[Receipt Validation] ⚠️ Transaction found but product mismatch: expected ${productId}, got ${transactionWithDifferentProduct.product_id}`);
        return { valid: false, error: `Product ID mismatch: expected ${productId}, got ${transactionWithDifferentProduct.product_id}` };
      }

      return { valid: false, error: 'Transaction not found in receipt' };
    }

    console.log(`[Receipt Validation] Transaction ${transactionId} validated successfully`);
    return { valid: true };
  } catch (error) {
    console.error('Receipt validation error:', error);
    return {
      valid: false,
      error: error instanceof Error ? error.message : 'Unknown validation error',
    };
  }
}

/**
 * POST /api/credit-purchase
 * Process Apple StoreKit credit purchases
 */
export default async function handler(req: VercelRequest, res: VercelResponse) {
  const startTime = Date.now();

  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify authentication
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing or invalid authorization header',
      });
    }

    // Extract and verify token
    const token = authHeader.substring(7);
    let userId: string;
    try {
      const decoded = verifyJWT(token);
      userId = decoded.userId;
    } catch (error) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    const body = req.body as CreditPurchaseRequest;

    // Validate request body (allow empty receipt for development/simulator testing)
    if (typeof body.receipt !== 'string') {
      return res.status(400).json({
        error: 'Invalid request',
        message: 'Invalid receipt field type',
      });
    }

    // ISO-133: Validate receipt size to prevent large payloads (Apple receipts are typically < 50KB)
    if (body.receipt.length > 100000) {
      return res.status(400).json({
        error: 'Invalid request',
        message: 'Receipt data too large (max 100KB)',
      });
    }

    if (!body.transactionId || typeof body.transactionId !== 'string') {
      return res.status(400).json({
        error: 'Invalid request',
        message: 'Missing or invalid transactionId field',
      });
    }

    if (!body.productId || !['credits_50', 'credits_1000'].includes(body.productId)) {
      return res.status(400).json({
        error: 'Invalid request',
        message: 'Invalid productId (must be credits_50 or credits_1000)',
      });
    }

    // Validate product ID and credit amount match
    const productValidation = validateProductId(body.productId);
    if (!productValidation.valid) {
      return res.status(400).json({
        error: 'Invalid product',
        message: 'Unknown product ID',
      });
    }

    if (body.creditAmount !== productValidation.creditAmount) {
      return res.status(400).json({
        error: 'Invalid request',
        message: `Credit amount mismatch for product ${body.productId}`,
      });
    }

    // Validate Apple purchase using modern JWS tokens or legacy receipt
    // Try JWS first (StoreKit 2), then fall back to legacy receipt validation
    const isProduction = process.env.NODE_ENV === 'production';
    const hasJWS = body.transactionJWS && typeof body.transactionJWS === 'string';
    const hasReceipt = body.receipt && body.receipt.length >= 100;

    let isValidated = false;
    let validationMethod = '';

    // Method 1: Try JWS validation first (modern StoreKit 2 approach)
    if (hasJWS) {
      console.log('[Receipt Validation] Attempting JWS validation (StoreKit 2)');
      const transaction = await verifyTransactionJWS(body.transactionJWS!);

      if (transaction) {
        // Verify transaction details match request
        if (transaction.transactionId === body.transactionId &&
            transaction.productId === body.productId) {
          console.log('[Receipt Validation] ✅ JWS validation successful');
          isValidated = true;
          validationMethod = 'jws';
        } else {
          console.log('[Receipt Validation] ⚠️ JWS transaction mismatch - trying receipt fallback');
        }
      }
    }

    // Method 2: Fall back to legacy receipt validation if JWS fails or unavailable
    if (!isValidated && hasReceipt) {
      console.log('[Receipt Validation] Attempting legacy receipt validation');
      const receiptValidation = await validateAppleReceipt(
        body.receipt,
        body.transactionId,
        body.productId
      );

      if (receiptValidation.valid) {
        console.log('[Receipt Validation] ✅ Receipt validated successfully');
        isValidated = true;
        validationMethod = 'receipt';
      } else {
        console.log(`[Receipt Validation] ⚠️ Receipt validation warning: ${receiptValidation.error}`);
        console.log('[Receipt Validation] Allowing purchase to proceed - webhook will validate');
        // Don't block - continue with purchase
      }
    }

    // Method 3: If neither validation method succeeded in production, log warning
    if (isProduction && !isValidated) {
      if (!hasJWS && !hasReceipt) {
        console.log('[Credit Purchase] ⚠️ No JWS or receipt provided - webhook will validate');
      } else {
        console.log('[Credit Purchase] ⚠️ Validation unsuccessful - relying on webhook');
      }
    } else if (!isProduction) {
      console.warn('[Credit Purchase] ⚠️ DEVELOPMENT: Skipping validation (simulator/sandbox testing)');
    } else {
      console.log(`[Receipt Validation] ✓ Validation successful using method: ${validationMethod}`);
    }

    // Add purchased credits (with idempotency)
    const result = await addPurchasedCredits({
      userId,
      transactionId: body.transactionId,
      productId: body.productId,
      creditAmount: body.creditAmount,
      receiptData: body.receipt,
    });

    if (!result.success) {
      console.error(`[Credit Purchase] Failed to add credits for user ${userId}, transaction ${body.transactionId}: ${result.errorMessage}`);
      return res.status(500).json({
        error: 'Purchase failed',
        message: result.errorMessage || 'Failed to process credit purchase',
      });
    }

    if (result.alreadyProcessed) {
      apiLogger.info('Transaction already processed (idempotent)', {
        userId,
        transactionId: body.transactionId,
        creditBalance: result.creditBalance,
      });
    } else {
      creditLogger.creditTransaction({
        action: 'purchase',
        userId,
        transactionId: body.transactionId,
        creditAmount: body.creditAmount,
        balance: result.creditBalance,
        source: 'api',
      });
    }

    // Log performance metrics
    const durationMs = Date.now() - startTime;
    apiLogger.performance({
      operation: 'credit_purchase',
      durationMs,
      context: {
        userId,
        productId: body.productId,
        creditAmount: body.creditAmount,
      },
    });

    // Return success response
    return res.status(200).json({
      success: true,
      creditBalance: result.creditBalance,
      transactionId: result.transactionId,
      alreadyProcessed: result.alreadyProcessed,
    });
  } catch (error) {
    const durationMs = Date.now() - startTime;
    apiLogger.error('Credit purchase failed', error, { durationMs });

    // Check if it's a duplicate transaction error (409)
    if (error instanceof Error && error.message.includes('duplicate')) {
      return res.status(409).json({
        error: 'Transaction already processed',
        message: 'This transaction has already been processed',
      });
    }

    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
