import { Context } from 'hono';
import { Env } from '../types';
import { resetDailyCredits } from '../lib/credit-system';

/**
 * POST /api/cron/reset-credits
 * Reset daily free credits for all users
 * Called by Cloudflare cron trigger at midnight UTC
 */
export async function cronHandler(c: Context<{ Bindings: Env }>): Promise<Response> {
  // Verify cron secret (for manual triggers or security)
  const cronSecret = c.req.header('x-cron-secret');

  // Allow internal calls (from scheduled handler) or valid secret
  const isInternal = c.req.url.includes('internal');
  const hasValidSecret = cronSecret === c.env.CRON_SECRET;

  if (!isInternal && !hasValidSecret) {
    return c.json({ error: 'Unauthorized' }, 401);
  }

  try {
    const db = c.env.DB;

    // Reset daily credits for all users
    const usersReset = await resetDailyCredits(db);

    console.log(`Daily credit reset complete: ${usersReset} users reset`);

    return c.json({
      success: true,
      message: 'Daily credits reset',
      usersReset,
      timestamp: new Date().toISOString(),
    });
  } catch (error) {
    console.error('Cron reset error:', error);
    return c.json({
      error: 'Failed to reset credits',
      message: error instanceof Error ? error.message : 'Unknown error',
    }, 500);
  }
}
