import {
  getUserCredits,
  ensureUserCredits,
  updateUserCredits,
  getPurchaseByTransactionId,
  createPurchase,
  logUsage,
  resetAllDailyCredits,
} from './database';

/**
 * Credit System Configuration
 */
export const CREDIT_CONFIG = {
  DAILY_FREE_LIMIT: 3,
  PRODUCTS: {
    credits_50: {
      creditAmount: 50,
      price: 0.99,
    },
    credits_1000: {
      creditAmount: 1000,
      price: 9.99,
    },
  },
} as const;

/**
 * Credit balance and statistics
 */
export interface CreditStats {
  creditBalance: number;
  dailyFreeUsed: number;
  dailyFreeLimit: number;
  dailyResetAt: number;
  totalUsedToday: number;
  hasCredits: boolean;
}

/**
 * Credit deduction result
 */
export interface CreditDeductionResult {
  success: boolean;
  creditBalance: number;
  dailyFreeUsed: number;
  dailyFreeLimit: number;
  dailyResetAt: number;
  totalUsedToday: number;
  hasCredits: boolean;
  errorMessage?: string;
}

/**
 * Credit purchase result
 */
export interface CreditPurchaseResult {
  success: boolean;
  creditBalance: number;
  transactionId: string;
  alreadyProcessed: boolean;
  errorMessage?: string;
}

/**
 * Get today's date in YYYY-MM-DD format
 */
function getToday(): string {
  return new Date().toISOString().split('T')[0];
}

/**
 * Get the reset timestamp for tomorrow midnight UTC
 */
function getTomorrowMidnight(): number {
  const tomorrow = new Date();
  tomorrow.setUTCDate(tomorrow.getUTCDate() + 1);
  tomorrow.setUTCHours(0, 0, 0, 0);
  return tomorrow.getTime();
}

/**
 * Check if daily credits need to be reset
 */
function needsDailyReset(lastResetDate: string): boolean {
  const today = getToday();
  return lastResetDate < today;
}

/**
 * Check user's credit balance and daily free credits
 */
export async function checkUserCredits(
  db: D1Database,
  userId: string,
  email?: string
): Promise<CreditStats> {
  const credits = await ensureUserCredits(db, userId, email);
  const today = getToday();

  // Check if we need to reset daily credits
  let dailyFreeUsed = credits.daily_free_used;
  if (needsDailyReset(credits.daily_reset_date)) {
    // Reset daily credits
    dailyFreeUsed = 0;
    await updateUserCredits(db, userId, {
      daily_free_used: 0,
      daily_reset_date: today,
    });
  }

  const dailyFreeRemaining = Math.max(0, CREDIT_CONFIG.DAILY_FREE_LIMIT - dailyFreeUsed);
  const hasCredits = dailyFreeRemaining > 0 || credits.credit_balance > 0;

  return {
    creditBalance: credits.credit_balance,
    dailyFreeUsed,
    dailyFreeLimit: CREDIT_CONFIG.DAILY_FREE_LIMIT,
    dailyResetAt: getTomorrowMidnight(),
    totalUsedToday: dailyFreeUsed,
    hasCredits,
  };
}

/**
 * Deduct one credit from user (free first, then paid)
 */
export async function deductCredit(
  db: D1Database,
  userId: string
): Promise<CreditDeductionResult> {
  const credits = await ensureUserCredits(db, userId);
  const today = getToday();

  // Check if we need to reset daily credits
  let dailyFreeUsed = credits.daily_free_used;
  if (needsDailyReset(credits.daily_reset_date)) {
    dailyFreeUsed = 0;
    await updateUserCredits(db, userId, {
      daily_free_used: 0,
      daily_reset_date: today,
    });
  }

  const dailyFreeRemaining = Math.max(0, CREDIT_CONFIG.DAILY_FREE_LIMIT - dailyFreeUsed);
  let creditBalance = credits.credit_balance;

  // Try to use free credit first
  if (dailyFreeRemaining > 0) {
    dailyFreeUsed += 1;
    await updateUserCredits(db, userId, {
      daily_free_used: dailyFreeUsed,
    });
  } else if (creditBalance > 0) {
    // Use paid credit
    creditBalance -= 1;
    await updateUserCredits(db, userId, {
      credit_balance: creditBalance,
    });
  } else {
    // No credits available
    return {
      success: false,
      creditBalance,
      dailyFreeUsed,
      dailyFreeLimit: CREDIT_CONFIG.DAILY_FREE_LIMIT,
      dailyResetAt: getTomorrowMidnight(),
      totalUsedToday: dailyFreeUsed,
      hasCredits: false,
      errorMessage: 'No credits available',
    };
  }

  const newDailyFreeRemaining = Math.max(0, CREDIT_CONFIG.DAILY_FREE_LIMIT - dailyFreeUsed);
  const hasCredits = newDailyFreeRemaining > 0 || creditBalance > 0;

  return {
    success: true,
    creditBalance,
    dailyFreeUsed,
    dailyFreeLimit: CREDIT_CONFIG.DAILY_FREE_LIMIT,
    dailyResetAt: getTomorrowMidnight(),
    totalUsedToday: dailyFreeUsed,
    hasCredits,
  };
}

/**
 * Add purchased credits to user balance
 */
export async function addPurchasedCredits(
  db: D1Database,
  params: {
    userId: string;
    transactionId: string;
    productId: string;
    creditAmount: number;
    receiptData: string;
  }
): Promise<CreditPurchaseResult> {
  // Check for duplicate transaction
  const existingPurchase = await getPurchaseByTransactionId(db, params.transactionId);
  if (existingPurchase) {
    const credits = await ensureUserCredits(db, params.userId);
    return {
      success: true,
      creditBalance: credits.credit_balance,
      transactionId: params.transactionId,
      alreadyProcessed: true,
    };
  }

  // Create purchase record
  await createPurchase(db, {
    user_id: params.userId,
    transaction_id: params.transactionId,
    product_id: params.productId,
    credits_purchased: params.creditAmount,
    receipt_data: params.receiptData,
  });

  // Update user's credit balance
  const credits = await ensureUserCredits(db, params.userId);
  const newBalance = credits.credit_balance + params.creditAmount;
  await updateUserCredits(db, params.userId, {
    credit_balance: newBalance,
  });

  return {
    success: true,
    creditBalance: newBalance,
    transactionId: params.transactionId,
    alreadyProcessed: false,
  };
}

/**
 * Validate product ID and get credit amount
 */
export function validateProductId(productId: string): {
  valid: boolean;
  creditAmount?: number;
} {
  if (productId === 'credits_50') {
    return { valid: true, creditAmount: CREDIT_CONFIG.PRODUCTS.credits_50.creditAmount };
  }
  if (productId === 'credits_1000') {
    return { valid: true, creditAmount: CREDIT_CONFIG.PRODUCTS.credits_1000.creditAmount };
  }
  return { valid: false };
}

/**
 * Get daily free credits remaining
 */
export function getDailyFreeRemaining(stats: CreditStats): number {
  return Math.max(0, stats.dailyFreeLimit - stats.dailyFreeUsed);
}

/**
 * Get total available credits (free + paid)
 */
export function getTotalAvailableCredits(stats: CreditStats): number {
  return getDailyFreeRemaining(stats) + stats.creditBalance;
}

/**
 * Log usage to history table
 */
export async function logUsageHistory(
  db: D1Database,
  params: {
    userId: string;
    endpoint: string;
    tokensUsed?: number;
    deviceId?: string;
    ipAddress?: string;
    userAgent?: string;
    success: boolean;
    errorMessage?: string;
  }
): Promise<void> {
  try {
    await logUsage(db, {
      user_id: params.userId,
      endpoint: params.endpoint,
      tokens_used: params.tokensUsed,
      device_id: params.deviceId,
      ip_address: params.ipAddress,
      user_agent: params.userAgent,
      success: params.success,
      error_message: params.errorMessage,
    });
  } catch (error) {
    console.error('Error logging usage history:', error);
    // Don't throw - logging shouldn't break the request
  }
}

/**
 * Reset daily credits for all users (called by cron)
 */
export async function resetDailyCredits(db: D1Database): Promise<number> {
  return resetAllDailyCredits(db);
}
