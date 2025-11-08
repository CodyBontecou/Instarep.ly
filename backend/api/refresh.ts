import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT, generateJWT, getUserStats } from '../lib/auth';
import { getUser } from '../lib/supabase';

interface RefreshTokenRequest {
  refreshToken: string;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const body = req.body as RefreshTokenRequest;

    if (!body.refreshToken || typeof body.refreshToken !== 'string') {
      return res.status(400).json({
        error: 'Missing or invalid refreshToken field',
      });
    }

    // Verify the refresh token
    const decoded = verifyJWT(body.refreshToken);

    // Check if this is actually a refresh token
    if (decoded.type !== 'refresh') {
      return res.status(401).json({
        error: 'Invalid token type',
        message: 'The provided token is not a refresh token',
      });
    }

    // Get user data
    const user = await getUser(decoded.userId);
    if (!user) {
      return res.status(404).json({
        error: 'User not found',
        message: 'The user associated with this token no longer exists',
      });
    }

    // Generate new access token
    const newAccessToken = generateJWT(decoded.userId);

    // Get user stats
    const stats = await getUserStats(decoded.userId);

    // Return the new access token with user data (matches auth endpoint format)
    return res.status(200).json({
      accessToken: newAccessToken,
      refreshToken: body.refreshToken, // Keep same refresh token
      expiresIn: 900, // 15 minutes in seconds
      user: {
        id: user.id,
        email: user.email,
        name: user.email?.split('@')[0] || null,
        tier: user.tier,
        createdAt: new Date(user.created_at).getTime(),
      },
      usage: stats,
    });
  } catch (error) {
    console.error('Token refresh error:', error);

    // Handle specific errors
    if (error instanceof Error) {
      if (error.message.includes('Invalid or expired token')) {
        return res.status(401).json({
          error: 'Invalid refresh token',
          message: 'The refresh token has expired or is invalid. Please sign in again.',
        });
      }
    }

    // Generic error response
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
