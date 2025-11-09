import type { VercelRequest, VercelResponse } from '@vercel/node';
import { verifyJWT } from '../../lib/auth';
import { supabase } from '../../lib/supabase';

/**
 * DELETE /api/user/delete
 *
 * Permanently delete a user's account and all associated data.
 * This action is irreversible.
 *
 * Requires: Bearer token authentication
 *
 * Deletes:
 * - User account from users table
 * - All usage history records
 * - Monthly usage records
 * - Any associated notification records
 *
 * Returns:
 * - 200: Account deleted successfully
 * - 401: Invalid or missing token
 * - 500: Server error
 */
export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow DELETE method
  if (req.method !== 'DELETE') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify authentication
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ error: 'Missing or invalid authorization header' });
    }

    const token = authHeader.substring(7);
    const decoded = verifyJWT(token);

    if (!decoded || !decoded.userId) {
      return res.status(401).json({ error: 'Invalid token' });
    }

    const userId = decoded.userId;

    // Delete all user-related data in a transaction-like manner
    // Note: Supabase's cascade delete should handle related records if configured

    // 1. Delete usage history
    const { error: usageHistoryError } = await supabase
      .from('usage_history')
      .delete()
      .eq('user_id', userId);

    if (usageHistoryError) {
      console.error('Error deleting usage history:', usageHistoryError);
      // Continue deletion even if this fails - we want to ensure user record is deleted
    }

    // 2. Delete monthly usage records
    const { error: usageError } = await supabase
      .from('usage')
      .delete()
      .eq('user_id', userId);

    if (usageError) {
      console.error('Error deleting usage records:', usageError);
      // Continue deletion
    }

    // 3. Delete any Apple notification records associated with this user
    const { error: notificationsError } = await supabase
      .from('apple_notifications')
      .delete()
      .eq('user_id', userId);

    if (notificationsError) {
      console.error('Error deleting Apple notifications:', notificationsError);
      // Continue deletion
    }

    // 4. Finally, delete the user account itself
    const { error: userError } = await supabase
      .from('users')
      .delete()
      .eq('id', userId);

    if (userError) {
      console.error('Error deleting user:', userError);
      return res.status(500).json({
        error: 'Failed to delete account',
        details: userError.message
      });
    }

    // Successfully deleted
    return res.status(200).json({
      success: true,
      message: 'Account deleted successfully'
    });

  } catch (error) {
    console.error('Account deletion error:', error);
    return res.status(500).json({
      error: 'Internal server error',
      details: error instanceof Error ? error.message : 'Unknown error'
    });
  }
}
