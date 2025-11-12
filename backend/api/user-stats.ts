import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT } from '../lib/auth';
import { checkUserCredits, getDailyFreeRemaining } from '../lib/credit-system';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow GET requests
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Get authorization header
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing or invalid authorization header',
      });
    }

    // Extract and verify token
    const token = authHeader.substring(7); // Remove 'Bearer ' prefix
    const { userId } = verifyJWT(token);

    // Get credit stats
    const stats = await checkUserCredits(userId);

    // ISO-133: Add Cache-Control header for client-side caching
    res.setHeader('Cache-Control', 'private, max-age=60');

    // Return credit-based stats
    return res.status(200).json({
      creditBalance: stats.creditBalance,
      dailyFreeUsed: stats.dailyFreeUsed,
      dailyFreeLimit: stats.dailyFreeLimit,
      dailyResetAt: stats.dailyResetAt,
      totalUsedToday: stats.totalUsedToday,
    });
  } catch (error) {
    console.error('User stats error:', error);

    if (error instanceof Error && error.message.includes('Invalid or expired token')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    if (error instanceof Error && error.message.includes('User not found')) {
      return res.status(404).json({
        error: 'User not found',
      });
    }

    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
