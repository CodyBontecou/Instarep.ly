import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT } from '../../lib/auth';
import { setDefaultProfile, getProfile } from '../../lib/supabase';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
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

    const { profileId } = req.body;

    // Validate required fields
    if (!profileId) {
      return res.status(400).json({
        error: 'Validation error',
        message: 'Profile ID is required',
      });
    }

    // Check if profile exists and belongs to user
    const existingProfile = await getProfile(profileId, userId);
    if (!existingProfile) {
      return res.status(404).json({
        error: 'Profile not found',
        message: 'Profile does not exist or does not belong to you',
      });
    }

    const profile = await setDefaultProfile(profileId, userId);

    return res.status(200).json({ profile });
  } catch (error) {
    console.error('Set default profile error:', error);

    if (error instanceof Error && error.message.includes('Invalid or expired token')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    return res.status(500).json({
      error: 'Failed to set default profile',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
