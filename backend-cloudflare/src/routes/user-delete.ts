import { Context } from 'hono';
import { Env } from '../types';
import { authMiddleware } from '../middleware/auth';
import { getUserById } from '../lib/database';

/**
 * DELETE /api/user/delete
 * Permanently delete user account and all associated data.
 * CASCADE foreign keys handle profiles, credits, purchases, and usage history.
 */
export async function userDeleteRoute(c: Context<{ Bindings: Env }>): Promise<Response> {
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

    // Verify user exists
    const dbUser = await getUserById(db, user.sub);
    if (!dbUser) {
      return c.json({ error: 'User not found' }, 404);
    }

    // Delete user — CASCADE handles all related tables
    await db.prepare('DELETE FROM users WHERE id = ?').bind(user.sub).run();

    return c.json({ success: true });
  } catch (error) {
    console.error('User delete error:', error);
    return c.json({ error: 'Failed to delete account' }, 500);
  }
}
