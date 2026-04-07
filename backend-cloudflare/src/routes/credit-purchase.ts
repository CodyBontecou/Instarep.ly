import { Context } from 'hono';
import { Env } from '../types';
import { authMiddleware } from '../middleware/auth';
import {
  addPurchasedCredits,
  validateProductId,
  checkUserCredits,
  getDailyFreeRemaining,
} from '../lib/credit-system';

/**
 * POST /api/credit-purchase
 * Verify and process credit purchase from iOS app
 */
export async function creditPurchaseRoute(c: Context<{ Bindings: Env }>): Promise<Response> {
  // Run auth middleware
  const authResult = await new Promise<Response | void>((resolve) => {
    authMiddleware(c, async () => resolve()).then(resolve);
  });

  if (authResult instanceof Response) {
    return authResult;
  }

  try {
    const user = c.get('user');
    const body = await c.req.json();
    const { transactionId, productId, receiptData } = body;

    if (!transactionId || !productId) {
      return c.json({ error: 'Missing transactionId or productId' }, 400);
    }

    // Validate product ID
    const productValidation = validateProductId(productId);
    if (!productValidation.valid || !productValidation.creditAmount) {
      return c.json({ error: 'Invalid productId' }, 400);
    }

    const db = c.env.DB;

    // Add credits
    const result = await addPurchasedCredits(db, {
      userId: user.sub,
      transactionId,
      productId,
      creditAmount: productValidation.creditAmount,
      receiptData: receiptData || '',
    });

    if (result.alreadyProcessed) {
      return c.json({ error: 'Transaction already processed', creditBalance: result.creditBalance }, 409);
    }

    if (!result.success) {
      return c.json({ error: 'Failed to process purchase' }, 500);
    }

    // Get updated credit stats
    const creditStats = await checkUserCredits(db, user.sub);

    return c.json({
      success: true,
      creditsAdded: productValidation.creditAmount,
      creditBalance: creditStats.creditBalance,
      dailyFreeUsed: creditStats.dailyFreeUsed,
      dailyFreeLimit: creditStats.dailyFreeLimit,
      dailyResetAt: creditStats.dailyResetAt,
      totalAvailable:
        getDailyFreeRemaining(creditStats) + creditStats.creditBalance,
    });
  } catch (error) {
    console.error('Credit purchase error:', error);
    return c.json({ error: 'Failed to process purchase' }, 500);
  }
}
