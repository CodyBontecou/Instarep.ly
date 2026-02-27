import { Hono } from 'hono';
import { Env, rowToProfile } from '../types';
import { authMiddleware } from '../middleware/auth';
import {
  getProfilesByUserId,
  getProfileById,
  getDefaultProfile,
  createProfile,
  updateProfile,
  deleteProfile,
  setDefaultProfile,
} from '../lib/database';

export const profileRoutes = new Hono<{ Bindings: Env }>();

// Apply auth to all profile routes
profileRoutes.use('*', authMiddleware);

/**
 * GET /api/profiles
 * List all profiles for the current user
 */
profileRoutes.get('/', async (c) => {
  try {
    const user = c.get('user');
    const db = c.env.DB;

    const profileRows = await getProfilesByUserId(db, user.sub);
    const profiles = profileRows.map(rowToProfile);

    return c.json({ profiles });
  } catch (error) {
    console.error('Profiles error:', error);
    return c.json({ error: 'Failed to fetch profiles' }, 500);
  }
});

/**
 * GET /api/profiles/default
 * Get the default profile for the current user
 */
profileRoutes.get('/default', async (c) => {
  try {
    const user = c.get('user');
    const db = c.env.DB;

    const profileRow = await getDefaultProfile(db, user.sub);

    if (!profileRow) {
      return c.json({ error: 'No default profile found' }, 404);
    }

    return c.json({ profile: rowToProfile(profileRow) });
  } catch (error) {
    console.error('Profile fetch error:', error);
    return c.json({ error: 'Failed to fetch profile' }, 500);
  }
});

/**
 * GET /api/profiles/:id
 * Get a specific profile
 */
profileRoutes.get('/:id', async (c) => {
  try {
    const user = c.get('user');
    const profileId = c.req.param('id');
    const db = c.env.DB;

    const profileRow = await getProfileById(db, profileId, user.sub);

    if (!profileRow) {
      return c.json({ error: 'Profile not found' }, 404);
    }

    return c.json({ profile: rowToProfile(profileRow) });
  } catch (error) {
    console.error('Profile fetch error:', error);
    return c.json({ error: 'Failed to fetch profile' }, 500);
  }
});

/**
 * POST /api/profiles
 * Create a new profile
 */
profileRoutes.post('/', async (c) => {
  try {
    const user = c.get('user');
    const body = await c.req.json();
    const {
      name,
      preset = 'Friendly & Conversational',
      max_length = 280,
      include_emojis = true,
      custom_prompt,
      language = 'en',
      is_default = false,
    } = body;

    if (!name) {
      return c.json({ error: 'Name is required' }, 400);
    }

    const db = c.env.DB;

    const profileRow = await createProfile(db, user.sub, {
      name,
      preset,
      max_length,
      include_emojis,
      custom_prompt: custom_prompt || undefined,
      language,
      is_default,
    });

    return c.json({ profile: rowToProfile(profileRow) }, 201);
  } catch (error) {
    console.error('Profile creation error:', error);
    return c.json({ error: 'Failed to create profile' }, 500);
  }
});

/**
 * PUT /api/profiles/:id
 * Update a profile
 */
profileRoutes.put('/:id', async (c) => {
  try {
    const user = c.get('user');
    const profileId = c.req.param('id');
    const body = await c.req.json();
    const { name, preset, max_length, include_emojis, custom_prompt, language, is_default } = body;

    const db = c.env.DB;

    // Verify ownership
    const existing = await getProfileById(db, profileId, user.sub);
    if (!existing) {
      return c.json({ error: 'Profile not found' }, 404);
    }

    const profileRow = await updateProfile(db, profileId, user.sub, {
      name,
      preset,
      max_length,
      include_emojis,
      custom_prompt,
      language,
      is_default,
    });

    if (!profileRow) {
      return c.json({ error: 'Failed to update profile' }, 500);
    }

    return c.json({ profile: rowToProfile(profileRow) });
  } catch (error) {
    console.error('Profile update error:', error);
    return c.json({ error: 'Failed to update profile' }, 500);
  }
});

/**
 * DELETE /api/profiles/:id
 * Delete a profile
 */
profileRoutes.delete('/:id', async (c) => {
  try {
    const user = c.get('user');
    const profileId = c.req.param('id');
    const db = c.env.DB;

    // Check if profile exists and belongs to user
    const profile = await getProfileById(db, profileId, user.sub);
    if (!profile) {
      return c.json({ error: 'Profile not found' }, 404);
    }

    const success = await deleteProfile(db, profileId, user.sub);
    if (!success) {
      return c.json({ error: 'Failed to delete profile' }, 500);
    }

    return c.json({ success: true });
  } catch (error) {
    console.error('Profile deletion error:', error);
    return c.json({ error: 'Failed to delete profile' }, 500);
  }
});

/**
 * POST /api/profiles/:id/default
 * Set a profile as the default
 */
profileRoutes.post('/:id/default', async (c) => {
  try {
    const user = c.get('user');
    const profileId = c.req.param('id');
    const db = c.env.DB;

    const profileRow = await setDefaultProfile(db, profileId, user.sub);

    if (!profileRow) {
      return c.json({ error: 'Failed to set default profile' }, 500);
    }

    return c.json({ profile: rowToProfile(profileRow) });
  } catch (error) {
    console.error('Set default error:', error);
    return c.json({ error: 'Failed to set default profile' }, 500);
  }
});
