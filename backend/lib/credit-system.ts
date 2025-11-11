import { supabase } from './supabase';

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
 * Credit deduction result (ISO-127: Enhanced to return full stats)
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
 * Check user's credit balance and daily free credits
 */
export async function checkUserCredits(userId: string): Promise<CreditStats> {
  const { data, error } = await supabase.rpc('check_user_credits', {
    p_user_id: userId,
  });

  if (error) {
    console.error('Error checking user credits:', error);
    throw new Error('Failed to check user credits');
  }

  // Handle array or single result
  const result = Array.isArray(data) ? data[0] : data;

  return {
    creditBalance: result.credit_balance,
    dailyFreeUsed: result.daily_free_used,
    dailyFreeLimit: result.daily_free_limit,
    dailyResetAt: result.daily_reset_at,
    totalUsedToday: result.total_used_today,
    hasCredits: result.has_credits,
  };
}

/**
 * Deduct one credit from user (free first, then paid)
 * ISO-127: Returns full credit stats to eliminate subsequent checkUserCredits call
 */
export async function deductCredit(userId: string): Promise<CreditDeductionResult> {
  const { data, error } = await supabase.rpc('deduct_credit', {
    p_user_id: userId,
  });

  if (error) {
    console.error('Error deducting credit:', error);
    throw new Error('Failed to deduct credit');
  }

  // Handle array or single result
  const result = Array.isArray(data) ? data[0] : data;

  return {
    success: result.success,
    creditBalance: result.credit_balance,
    dailyFreeUsed: result.daily_free_used,
    dailyFreeLimit: result.daily_free_limit,
    dailyResetAt: result.daily_reset_at,
    totalUsedToday: result.total_used_today,
    hasCredits: result.has_credits,
    errorMessage: result.error_message,
  };
}

/**
 * Add purchased credits to user balance
 */
export async function addPurchasedCredits(params: {
  userId: string;
  transactionId: string;
  productId: string;
  creditAmount: number;
  receiptData: string;
}): Promise<CreditPurchaseResult> {
  const { data, error } = await supabase.rpc('add_purchased_credits', {
    p_user_id: params.userId,
    p_transaction_id: params.transactionId,
    p_product_id: params.productId,
    p_credit_amount: params.creditAmount,
    p_receipt_data: params.receiptData,
  });

  if (error) {
    console.error('Error adding purchased credits:', error);
    throw new Error('Failed to add purchased credits');
  }

  // Handle array or single result
  const result = Array.isArray(data) ? data[0] : data;

  return {
    success: result.success,
    creditBalance: result.new_balance, // Database returns 'new_balance'
    transactionId: params.transactionId, // Use the input transaction ID
    alreadyProcessed: result.already_processed,
    errorMessage: undefined, // Not returned by database function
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
 * Calculate next midnight UTC timestamp
 */
export function getNextMidnightUTC(): number {
  const now = new Date();
  const nextMidnight = new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1, 0, 0, 0, 0)
  );
  return nextMidnight.getTime();
}

/**
 * Reset daily credits for all users (called by cron)
 */
export async function resetDailyCredits(): Promise<void> {
  const { error } = await supabase.rpc('reset_daily_credits');

  if (error) {
    console.error('Error resetting daily credits:', error);
    throw new Error('Failed to reset daily credits');
  }
}
