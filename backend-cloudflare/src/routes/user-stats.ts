import { Context } from 'hono';
import { Env } from '../types';
import { authMiddleware } from '../middleware/auth';
import { getUserById } from '../lib/database';
import { checkUserCredits, getDailyFreeRemaining, getTotalAvailableCredits } from '../lib/credit-system';

/**
 * GET /api/user-stats
 * Get current user's stats including credits
 */
export async function userStatsRoute(c: Context<{ Bindings: Env }>): Promise<Response> {
  // Run auth middleware manually
  const authResult = await new Promise<Response | void>((resolve) => {
    authMiddleware(c, async () => resolve()).then(resolve);
  });

  if (authResult instanceof Response) {
    return authResult;
  }

  try {
    const user = c.get('user');
    const db = c.env.DB;

    // Get credit stats (will auto-create user if migrating from old backend)
    const creditStats = await checkUserCredits(db, user.sub, user.email);

    // Get user tier
    const userData = await getUserById(db, user.sub);

    return c.json({
      // Credit stats (new system)
      creditBalance: creditStats.creditBalance,
      dailyFreeUsed: creditStats.dailyFreeUsed,
      dailyFreeLimit: creditStats.dailyFreeLimit,
      dailyResetAt: creditStats.dailyResetAt,
      totalUsedToday: creditStats.totalUsedToday,
      hasCredits: creditStats.hasCredits,
      dailyFreeRemaining: getDailyFreeRemaining(creditStats),
      totalAvailable: getTotalAvailableCredits(creditStats),
      // Legacy fields for backward compatibility
      usageCount: creditStats.totalUsedToday,
      usageLimit: creditStats.dailyFreeLimit + creditStats.creditBalance,
      remainingRequests: getTotalAvailableCredits(creditStats),
      tier: userData?.tier || 'free',
    });
  } catch (error) {
    console.error('User stats error:', error);
    return c.json({ error: 'Failed to fetch user stats' }, 500);
  }
}
