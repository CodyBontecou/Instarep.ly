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

export const SUBSCRIPTION_TIERS: Record<string, SubscriptionTier> = {
  free: {
    id: 'free',
    name: 'Free',
    monthlyLimit: 50,
    features: [
      '50 AI-generated replies per month',
      'Basic tones and styles',
      'Standard support',
    ],
  },
  premium: {
    id: 'premium',
    name: 'Premium',
    monthlyLimit: 1000,
    price: {
      monthly: 4.99,
      yearly: 49.99,
    },
    features: [
      '1,000 AI-generated replies per month',
      'All tones and styles',
      'Custom prompts',
      'Priority support',
      'Early access to new features',
    ],
  },
};

export function getTierLimit(tier: 'free' | 'premium'): number {
  return SUBSCRIPTION_TIERS[tier].monthlyLimit;
}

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
