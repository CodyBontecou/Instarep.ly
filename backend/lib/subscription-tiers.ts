/**
 * DEPRECATED: This file is kept for backward compatibility during migration.
 * The app now uses a credit-based system instead of subscriptions.
 * See lib/credit-system.ts for the new credit configuration.
 */

export interface SubscriptionTier {
  id: 'free' | 'premium';
  name: string;
  monthlyLimit: number;
  price?: {
    monthly: number;
    yearly: number;
  };
  features: string[];
}

/**
 * @deprecated Use CREDIT_CONFIG from lib/credit-system.ts instead
 */
export const SUBSCRIPTION_TIERS: Record<string, SubscriptionTier> = {
  free: {
    id: 'free',
    name: 'Free',
    monthlyLimit: 30, // Legacy: now 10 credits per day
    features: [
      '10 AI-generated replies per day',
      'All tones and styles',
      'Standard support',
    ],
  },
  premium: {
    id: 'premium',
    name: 'Premium (Legacy)',
    monthlyLimit: 1000, // Legacy: now credit-based purchases
    price: {
      monthly: 4.99,
      yearly: 49.99,
    },
    features: [
      'Purchase credits that never expire',
      '$0.99 for 50 credits',
      '$9.99 for 1000 credits',
      'All tones and styles',
      'Standard support',
    ],
  },
};

/**
 * @deprecated Use getDailyFreeRemaining from lib/credit-system.ts instead
 */
export function getTierLimit(tier: 'free' | 'premium'): number {
  return SUBSCRIPTION_TIERS[tier].monthlyLimit;
}

/**
 * @deprecated Credit purchases use product IDs: credits_50, credits_1000
 */
export function getTierByProductId(productId: string): 'free' | 'premium' {
  // Map Apple product IDs to tiers
  // These must match the product IDs defined in StoreKitService.swift
  if (
    productId === 'premium_monthly' ||
    productId === 'premium_yearly' ||
    productId.includes('premium')
  ) {
    return 'premium';
  }
  return 'free';
}

/**
 * Map new credit product IDs to credit amounts
 */
export function getCreditAmountByProductId(
  productId: string
): { credits: number; price: number } | null {
  if (productId === 'credits_50') {
    return { credits: 50, price: 0.99 };
  }
  if (productId === 'credits_1000') {
    return { credits: 1000, price: 9.99 };
  }
  return null;
}
