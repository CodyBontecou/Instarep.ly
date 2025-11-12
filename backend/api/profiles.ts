import { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT } from '../lib/auth';
import {
  getUserProfiles,
  createProfile,
  updateProfile,
  deleteProfile,
  setDefaultProfile,
  getProfile,
} from '../lib/supabase';

export default async function handler(req: VercelRequest, res: VercelResponse) {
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

    // Handle different HTTP methods
    switch (req.method) {
      case 'GET':
        return await handleGetProfiles(userId, res);

      case 'POST':
        return await handleCreateProfile(userId, req.body, res);

      case 'PUT':
        return await handleUpdateProfile(userId, req.body, res);

      case 'DELETE':
        return await handleDeleteProfile(userId, req.body, res);

      default:
        return res.status(405).json({ error: 'Method not allowed' });
    }
  } catch (error) {
    console.error('Profiles API error:', error);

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

async function handleGetProfiles(userId: string, res: VercelResponse) {
  try {
    const profiles = await getUserProfiles(userId);

    // ISO-133: Add Cache-Control header for client-side caching
    res.setHeader('Cache-Control', 'private, max-age=60');

    return res.status(200).json({ profiles });
  } catch (error) {
    console.error('Error fetching profiles:', error);
    return res.status(500).json({
      error: 'Failed to fetch profiles',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}

async function handleCreateProfile(userId: string, body: any, res: VercelResponse) {
  try {
    console.log('Creating profile for user:', userId, 'with data:', { name: body.name, preset: body.preset });
    const { name, preset, maxLength, includeEmojis, customPrompt, language, isDefault } = body;

    // Validate required fields
    if (!name || !preset) {
      console.error('Validation error: Missing required fields', { name, preset });
      return res.status(400).json({
        error: 'Validation error',
        message: 'Name and preset are required',
      });
    }

    // Validate name length
    if (name.length > 255) {
      return res.status(400).json({
        error: 'Validation error',
        message: 'Name must be 255 characters or less',
      });
    }

    // ISO-133: Validate custom prompt length to prevent large payloads
    if (customPrompt && customPrompt.length > 10000) {
      return res.status(400).json({
        error: 'Validation error',
        message: 'Custom prompt must be 10,000 characters or less',
      });
    }

    const profile = await createProfile({
      userId,
      name,
      preset,
      maxLength: maxLength ?? 100,
      includeEmojis: includeEmojis ?? true,
      customPrompt,
      language: language ?? 'en',
      isDefault: isDefault ?? false,
    });

    return res.status(201).json({ profile });
  } catch (error) {
    console.error('Error creating profile:', error);

    // Check for unique constraint violation (duplicate name)
    if (error instanceof Error && error.message.includes('unique_user_profile_name')) {
      return res.status(409).json({
        error: 'Profile with this name already exists',
        message: 'You already have a profile with this name',
      });
    }

    return res.status(500).json({
      error: 'Failed to create profile',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}

async function handleUpdateProfile(userId: string, body: any, res: VercelResponse) {
  try {
    const { profileId, name, preset, maxLength, includeEmojis, customPrompt, language, isDefault } = body;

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

    // Validate name length if provided
    if (name && name.length > 255) {
      return res.status(400).json({
        error: 'Validation error',
        message: 'Name must be 255 characters or less',
      });
    }

    // ISO-133: Validate custom prompt length to prevent large payloads
    if (customPrompt && customPrompt.length > 10000) {
      return res.status(400).json({
        error: 'Validation error',
        message: 'Custom prompt must be 10,000 characters or less',
      });
    }

    const profile = await updateProfile({
      profileId,
      userId,
      name,
      preset,
      maxLength,
      includeEmojis,
      customPrompt,
      language,
      isDefault,
    });

    return res.status(200).json({ profile });
  } catch (error) {
    console.error('Error updating profile:', error);

    // Check for unique constraint violation (duplicate name)
    if (error instanceof Error && error.message.includes('unique_user_profile_name')) {
      return res.status(409).json({
        error: 'Profile with this name already exists',
        message: 'You already have a profile with this name',
      });
    }

    return res.status(500).json({
      error: 'Failed to update profile',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}

async function handleDeleteProfile(userId: string, body: any, res: VercelResponse) {
  try {
    const { profileId } = body;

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

    // Allow deletion of all profiles - users can use base app defaults
    await deleteProfile(profileId, userId);

    return res.status(200).json({ success: true });
  } catch (error) {
    console.error('Error deleting profile:', error);
    return res.status(500).json({
      error: 'Failed to delete profile',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
