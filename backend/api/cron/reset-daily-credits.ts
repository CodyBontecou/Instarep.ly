import { VercelRequest, VercelResponse } from '@vercel/node';
import { resetDailyCredits } from '../../lib/credit-system';

/**
 * Cron job to reset daily free credits at midnight UTC
 *
 * This endpoint should be called daily at 00:00 UTC via Vercel Cron
 * or an external cron service.
 *
 * Security: Requires CRON_SECRET environment variable
 */
export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  // Verify the request is authorized
  const authHeader = req.headers.authorization;
  const cronSecret = process.env.CRON_SECRET;

  if (!cronSecret) {
    console.error('CRON_SECRET not configured');
    return res.status(500).json({ error: 'Cron secret not configured' });
  }

  if (authHeader !== `Bearer ${cronSecret}`) {
    console.warn('Unauthorized cron attempt');
    return res.status(401).json({ error: 'Unauthorized' });
  }

  try {
    console.log('[Cron] Starting daily credit reset...');
    await resetDailyCredits();
    console.log('[Cron] Daily credit reset completed successfully');

    return res.status(200).json({
      success: true,
      message: 'Daily credits reset successfully',
      timestamp: new Date().toISOString(),
    });
  } catch (error) {
    console.error('[Cron] Daily reset error:', error);
    return res.status(500).json({
      success: false,
      error: 'Reset failed',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
