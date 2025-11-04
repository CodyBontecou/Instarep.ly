import type { VercelRequest, VercelResponse } from '@vercel/node';
import jwt from 'jsonwebtoken';
import { updateUserTier, getUserStats } from '../lib/supabase';

const JWT_SECRET = process.env.JWT_SECRET || 'your-secret-key';

interface JWTPayload {
  userId: string;
  email?: string;
  provider?: string;
}

/**
 * POST /api/sync-subscription
 *
 * Immediately syncs subscription status with the backend after a StoreKit purchase.
 * This prevents the delay waiting for Apple's webhook and ensures usage stats
 * update immediately after subscription.
 *
 * Body:
 * - hasActiveSubscription: boolean - Whether user has active subscription from StoreKit
 */
export default async function handler(
  req: VercelRequest,
  res: VercelResponse
) {
  // Only allow POST
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Extract JWT from Authorization header
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ error: 'Missing or invalid authorization header' });
    }

    const token = authHeader.substring(7);

    // Verify JWT and extract userId
    let userId: string;
    try {
      const decoded = jwt.verify(token, JWT_SECRET) as JWTPayload;
      userId = decoded.userId;
    } catch (err) {
      return res.status(401).json({ error: 'Invalid or expired token' });
    }

    // Get subscription status from request body
    const { hasActiveSubscription } = req.body;

    if (typeof hasActiveSubscription !== 'boolean') {
      return res.status(400).json({
        error: 'Invalid request body',
        message: 'hasActiveSubscription must be a boolean'
      });
    }

    // Update user tier based on subscription status
    const newTier = hasActiveSubscription ? 'premium' : 'free';

    console.log(`Syncing subscription for user ${userId}: tier=${newTier}`);

    await updateUserTier(userId, newTier);

    // Fetch updated user stats to return
    const stats = await getUserStats(userId);

    if (!stats) {
      return res.status(404).json({ error: 'User stats not found' });
    }

    return res.status(200).json({
      success: true,
      tier: newTier,
      stats: {
        usageCount: stats.usageCount,
        usageLimit: stats.usageLimit,
        remainingRequests: stats.remainingRequests,
        resetAt: stats.resetAt,
        tier: stats.tier,
      },
    });

  } catch (error) {
    console.error('Error syncing subscription:', error);
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error'
    });
  }
}
