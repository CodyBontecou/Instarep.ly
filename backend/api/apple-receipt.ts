import { VercelRequest, VercelResponse } from '@vercel/node';
import { validateReceipt, formatSubscriptionForDB } from '../lib/apple-receipt-validator';
import { supabase, getUser } from '../lib/supabase';
import { verifyJWT } from '../lib/auth';

interface ReceiptRequest {
  userId: string;
  receipt: string; // Base64 encoded receipt data
  transactionId: string;
  productId: string;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify JWT token
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ error: 'Missing or invalid authorization header' });
    }

    const token = authHeader.substring(7);
    let decodedToken;
    try {
      decodedToken = verifyJWT(token);
    } catch (error) {
      return res.status(401).json({ error: 'Invalid or expired token' });
    }

    const body = req.body as ReceiptRequest;

    // Validate request
    if (!body.receipt || typeof body.receipt !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid receipt field' });
    }

    if (!body.userId || typeof body.userId !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid userId field' });
    }

    // Verify user ID matches token
    if (decodedToken.userId !== body.userId) {
      return res.status(403).json({ error: 'User ID does not match token' });
    }

    // Verify user exists
    const user = await getUser(body.userId);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    // Get Apple shared secret from environment
    const sharedSecret = process.env.APPLE_SHARED_SECRET;
    if (!sharedSecret) {
      console.error('[Receipt] Missing APPLE_SHARED_SECRET environment variable');
      return res.status(500).json({ error: 'Server configuration error' });
    }

    // Validate receipt with Apple
    console.log(`[Receipt] Validating receipt for user ${body.userId}, product ${body.productId}`);
    const subscription = await validateReceipt(body.receipt, sharedSecret);

    // Format for database
    const dbUpdate = formatSubscriptionForDB(subscription);

    // Update user subscription in database
    const { data: updatedUser, error: updateError } = await supabase
      .from('users')
      .update(dbUpdate)
      .eq('id', body.userId)
      .select()
      .single();

    if (updateError) {
      console.error('[Receipt] Failed to update user subscription:', updateError);
      return res.status(500).json({ error: 'Failed to update subscription status' });
    }

    console.log(`[Receipt] Updated user ${body.userId} subscription: ${subscription.tier}, expires ${subscription.expiresAt}`);

    // Return updated subscription info
    return res.status(200).json({
      success: true,
      subscription: {
        tier: subscription.tier,
        isActive: subscription.isActive,
        expiresAt: subscription.expiresAt?.toISOString() || null,
        productId: subscription.productId,
        isTrialPeriod: subscription.isTrialPeriod,
        isCancelled: subscription.isCancelled
      },
      user: {
        id: updatedUser.id,
        email: updatedUser.email,
        tier: updatedUser.tier,
        subscription_status: updatedUser.subscription_status,
        subscription_expires_at: updatedUser.subscription_expires_at
      }
    });
  } catch (error: any) {
    console.error('[Receipt] Error processing receipt:', error);
    return res.status(500).json({
      error: 'Failed to process receipt',
      message: error.message
    });
  }
}
