import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT, getUserStats } from '../lib/auth';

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

    // Get user stats (now async)
    const stats = await getUserStats(userId);

    if (!stats) {
      return res.status(404).json({
        error: 'User not found',
      });
    }

    // Return stats
    return res.status(200).json({
      usage: stats,
    });
  } catch (error) {
    console.error('User stats error:', error);

    if (error instanceof Error && error.message.includes('Invalid or expired token')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
