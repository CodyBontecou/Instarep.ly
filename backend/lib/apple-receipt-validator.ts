/**
 * Apple App Store Receipt Validator
 *
 * Validates App Store receipts using Apple's verifyReceipt API
 * Handles both sandbox and production environments
 */

interface ReceiptValidationRequest {
  'receipt-data': string
  password: string // App-specific shared secret
  'exclude-old-transactions'?: boolean
}

interface ReceiptValidationResponse {
  status: number
  environment: 'Sandbox' | 'Production'
  receipt?: {
    bundle_id: string
    application_version: string
    in_app: ReceiptTransaction[]
  }
  latest_receipt_info?: ReceiptTransaction[]
  pending_renewal_info?: PendingRenewalInfo[]
  is_retryable?: boolean
}

interface ReceiptTransaction {
  quantity: string
  product_id: string
  transaction_id: string
  original_transaction_id: string
  purchase_date: string
  purchase_date_ms: string
  expires_date?: string
  expires_date_ms?: string
  is_trial_period?: string
  is_in_intro_offer_period?: string
  web_order_line_item_id?: string
  cancellation_date?: string
  cancellation_date_ms?: string
}

interface PendingRenewalInfo {
  auto_renew_product_id: string
  auto_renew_status: string
  expiration_intent?: string
  is_in_billing_retry_period?: string
  product_id: string
}

interface ValidatedSubscription {
  isActive: boolean
  productId: string
  expiresAt: Date | null
  transactionId: string
  originalTransactionId: string
  isTrialPeriod: boolean
  isCancelled: boolean
  tier: 'free' | 'premium'
}

const APPLE_VERIFY_RECEIPT_URL_PRODUCTION = 'https://buy.itunes.apple.com/verifyReceipt'
const APPLE_VERIFY_RECEIPT_URL_SANDBOX = 'https://sandbox.itunes.apple.com/verifyReceipt'

/**
 * Validate an App Store receipt
 */
export async function validateReceipt(
  receiptData: string,
  sharedSecret: string
): Promise<ValidatedSubscription> {
  // Try production first
  let response = await callAppleVerifyReceipt(
    receiptData,
    sharedSecret,
    APPLE_VERIFY_RECEIPT_URL_PRODUCTION
  )

  // If status is 21007, receipt is from sandbox, retry with sandbox URL
  if (response.status === 21007) {
    console.log('[Receipt] Receipt is from sandbox, retrying with sandbox URL')
    response = await callAppleVerifyReceipt(
      receiptData,
      sharedSecret,
      APPLE_VERIFY_RECEIPT_URL_SANDBOX
    )
  }

  // Validate status code
  if (response.status !== 0) {
    throw new Error(`Receipt validation failed with status ${response.status}: ${getStatusMessage(response.status)}`)
  }

  // Parse subscription info from receipt
  return parseSubscriptionInfo(response)
}

/**
 * Call Apple's verifyReceipt API
 */
async function callAppleVerifyReceipt(
  receiptData: string,
  sharedSecret: string,
  url: string
): Promise<ReceiptValidationResponse> {
  const requestBody: ReceiptValidationRequest = {
    'receipt-data': receiptData,
    password: sharedSecret,
    'exclude-old-transactions': true
  }

  const response = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json'
    },
    body: JSON.stringify(requestBody)
  })

  if (!response.ok) {
    throw new Error(`Apple API returned ${response.status}: ${response.statusText}`)
  }

  return response.json()
}

/**
 * Parse subscription information from validated receipt
 */
function parseSubscriptionInfo(response: ReceiptValidationResponse): ValidatedSubscription {
  // Get latest transaction info
  const latestInfo = response.latest_receipt_info?.[0] || response.receipt?.in_app[0]

  if (!latestInfo) {
    // No subscription found
    return {
      isActive: false,
      productId: '',
      expiresAt: null,
      transactionId: '',
      originalTransactionId: '',
      isTrialPeriod: false,
      isCancelled: false,
      tier: 'free'
    }
  }

  // Check if subscription is active
  const expiresAtMs = latestInfo.expires_date_ms ? parseInt(latestInfo.expires_date_ms) : null
  const expiresAt = expiresAtMs ? new Date(expiresAtMs) : null
  const isActive = expiresAt ? expiresAt.getTime() > Date.now() : false

  // Check if cancelled
  const isCancelled = !!latestInfo.cancellation_date_ms

  // Check if trial period
  const isTrialPeriod = latestInfo.is_trial_period === 'true'

  // Determine tier from product ID
  const tier = isActive ? getTierFromProductId(latestInfo.product_id) : 'free'

  return {
    isActive,
    productId: latestInfo.product_id,
    expiresAt,
    transactionId: latestInfo.transaction_id,
    originalTransactionId: latestInfo.original_transaction_id,
    isTrialPeriod,
    isCancelled,
    tier
  }
}

/**
 * Get subscription tier from Apple product ID
 */
function getTierFromProductId(productId: string): 'free' | 'premium' {
  // Map product IDs to tiers
  // These should match the product IDs defined in StoreKitService.swift
  if (productId.includes('premium')) {
    return 'premium'
  }
  return 'free'
}

/**
 * Get human-readable message for Apple status codes
 */
function getStatusMessage(status: number): string {
  const messages: Record<number, string> = {
    0: 'Success',
    21000: 'The App Store could not read the JSON object you provided',
    21002: 'The data in the receipt-data property was malformed or missing',
    21003: 'The receipt could not be authenticated',
    21004: 'The shared secret you provided does not match the shared secret on file',
    21005: 'The receipt server is not currently available',
    21006: 'This receipt is valid but the subscription has expired',
    21007: 'This receipt is from the test environment, but it was sent to production',
    21008: 'This receipt is from the production environment, but it was sent to test',
    21009: 'Internal data access error',
    21010: 'The user account cannot be found or has been deleted'
  }

  return messages[status] || `Unknown status code: ${status}`
}

/**
 * Format subscription for database storage
 */
export function formatSubscriptionForDB(subscription: ValidatedSubscription) {
  return {
    tier: subscription.tier,
    subscription_status: subscription.isActive ? 'active' : subscription.isCancelled ? 'cancelled' : 'inactive',
    subscription_expires_at: subscription.expiresAt?.toISOString() || null
  }
}
