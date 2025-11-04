import { VercelRequest, VercelResponse } from '@vercel/node';
import {
  verifyAppleToken,
  generateJWT,
  getOrCreateUser,
  getUserStats,
} from '../lib/auth';

interface AuthRequest {
  identityToken: string; // Apple Sign In identity token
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

    // Verify Apple Sign In token
    const { userId, email } = await verifyAppleToken(body.identityToken);

    // Get or create user (now async)
    const user = await getOrCreateUser(userId, email);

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
      if (error.message.includes('Invalid Apple Sign In token')) {
        return res.status(401).json({
          error: 'Authentication failed',
          message: 'Invalid Apple Sign In token',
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
