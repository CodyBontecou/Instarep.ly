import { VercelRequest, VercelResponse } from '@vercel/node';
import {
  verifyAppleToken,
  verifyGoogleToken,
  generateJWT,
  getOrCreateUser,
  getUserStats,
} from '../lib/auth';

interface AuthRequest {
  identityToken: string; // Apple or Google Sign In identity token
  provider?: string; // 'apple' or 'google'
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const body = req.body as AuthRequest;

    // Validate request
    if (!body.identityToken || typeof body.identityToken !== 'string') {
      return res.status(400).json({
        error: 'Missing or invalid identityToken field',
      });
    }

    // Determine which provider to use (default to Apple for backward compatibility)
    const provider = body.provider || 'apple';

    let userId: string;
    let email: string | undefined;

    // Verify token based on provider
    if (provider === 'google') {
      const result = await verifyGoogleToken(body.identityToken);
      userId = result.userId;
      email = result.email;
    } else {
      // Default to Apple
      const result = await verifyAppleToken(body.identityToken);
      userId = result.userId;
      email = result.email;
    }

    // Get or create user
    const user = await getOrCreateUser(userId, email, provider as 'apple' | 'google');

    // Generate JWT token for this user
    const accessToken = generateJWT(userId);

    // Get user stats (now async)
    const stats = await getUserStats(userId);

    // Return success response (matches iOS AuthResponse model)
    return res.status(200).json({
      token: accessToken,
      user: {
        id: user.id,
        email: user.email,
        name: user.email?.split('@')[0] || null, // Use email prefix as name
      },
    });
  } catch (error) {
    console.error('Authentication error:', error);

    // Handle specific errors
    if (error instanceof Error) {
      if (error.message.includes('Invalid Apple Sign In token') ||
          error.message.includes('Invalid Google Sign In token')) {
        return res.status(401).json({
          error: 'Authentication failed',
          message: error.message,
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
