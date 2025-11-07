import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT, generateJWT, generateRefreshToken } from '../lib/auth';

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

    // Generate new access token
    const newAccessToken = generateJWT(decoded.userId);

    // Return the new access token (keep the same refresh token)
    return res.status(200).json({
      accessToken: newAccessToken,
      refreshToken: body.refreshToken, // Keep same refresh token
      expiresIn: 900, // 15 minutes in seconds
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
