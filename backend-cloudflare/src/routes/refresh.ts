import { Context } from 'hono';
import { Env } from '../types';
import { authMiddleware, generateToken } from '../middleware/auth';
import { getUserById } from '../lib/database';

/**
 * POST /api/refresh
 * Refresh the JWT token
 */
export async function refreshRoute(c: Context<{ Bindings: Env }>): Promise<Response> {
  // Run auth middleware
  const authResult = await new Promise<Response | void>((resolve) => {
    authMiddleware(c, async () => resolve()).then(resolve);
  });

  if (authResult instanceof Response) {
    return authResult;
  }

  try {
    const user = c.get('user');
    const db = c.env.DB;

    // Verify user still exists
    const dbUser = await getUserById(db, user.sub);

    if (!dbUser) {
      return c.json({ error: 'User not found' }, 404);
    }

    // Generate new token
    const token = await generateToken(
      c.env,
      dbUser.id,
      dbUser.email || undefined,
      dbUser.apple_user_id ? 'apple' : dbUser.google_user_id ? 'google' : undefined
    );

    return c.json({
      token,
      user: {
        id: dbUser.id,
        email: dbUser.email,
        tier: dbUser.tier,
      },
    });
  } catch (error) {
    console.error('Token refresh error:', error);
    return c.json({ error: 'Failed to refresh token' }, 500);
  }
}
