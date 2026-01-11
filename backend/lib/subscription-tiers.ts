/**
 * Subscription configuration for Instarep.ly
 *
 * Business model: Premium-only with 7-day free trial
 * - No free tier
 * - 7-day free trial that converts to monthly premium
 * - Monthly and yearly subscription options
 */

export interface SubscriptionTier {
  id: 'premium';
  name: string;
  price: {
    monthly: number;
    yearly: number;
  };
  trialDays: number;
  features: string[];
}

/**
 * Premium subscription configuration
 */
export const SUBSCRIPTION_CONFIG: SubscriptionTier = {
  id: 'premium',
  name: 'Premium',
  price: {
    monthly: 4.99,
    yearly: 49.99,
  },
  trialDays: 7,
  features: [
    'Unlimited AI-generated replies',
    'All tones and styles',
    'Custom instructions',
    'Extended reply length (up to 2000 chars)',
    'Priority support',
  ],
};

/**
 * Valid subscription product IDs
 */
export const VALID_PRODUCT_IDS = ['premium_monthly', 'premium_yearly'] as const;

/**
 * Check if a product ID is a valid subscription product
 */
export function isValidSubscriptionProduct(productId: string): boolean {
  return VALID_PRODUCT_IDS.includes(
    productId as (typeof VALID_PRODUCT_IDS)[number]
  );
}
