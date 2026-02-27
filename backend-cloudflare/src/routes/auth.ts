import { Hono } from 'hono';
import { Env } from '../types';
import { getUserById, createUser, updateUserLastLogin } from '../lib/database';
import { checkUserCredits, getDailyFreeRemaining, getTotalAvailableCredits } from '../lib/credit-system';
import { generateToken } from '../middleware/auth';
import * as jose from 'jose';

export const authRoutes = new Hono<{ Bindings: Env }>();

// JWKS URIs for token verification
const APPLE_JWKS_URI = 'https://appleid.apple.com/auth/keys';
const GOOGLE_JWKS_URI = 'https://www.googleapis.com/oauth2/v3/certs';

// Simple JWKS cache
type JWKS = ReturnType<typeof jose.createRemoteJWKSet>;
const jwksCache = new Map<string, { jwks: JWKS; expiresAt: number }>();
const JWKS_CACHE_TTL = 24 * 60 * 60 * 1000; // 24 hours

function getCachedJWKS(uri: string): JWKS {
  const now = Date.now();
  const cached = jwksCache.get(uri);

  if (cached && now < cached.expiresAt) {
    return cached.jwks;
  }

  const jwks = jose.createRemoteJWKSet(new URL(uri));
  jwksCache.set(uri, { jwks, expiresAt: now + JWKS_CACHE_TTL });
  return jwks;
}

/**
 * Verify Apple Sign In identity token
 */
async function verifyAppleToken(identityToken: string, clientId: string): Promise<{ userId: string; email?: string }> {
  const JWKS = getCachedJWKS(APPLE_JWKS_URI);
  const { payload } = await jose.jwtVerify(identityToken, JWKS, {
    issuer: 'https://appleid.apple.com',
    audience: clientId,
  });
  return {
    userId: payload.sub as string,
    email: payload.email as string | undefined,
  };
}

/**
 * Verify Google Sign In identity token
 */
async function verifyGoogleToken(identityToken: string): Promise<{ userId: string; email?: string }> {
  const JWKS = getCachedJWKS(GOOGLE_JWKS_URI);
  const { payload } = await jose.jwtVerify(identityToken, JWKS, {
    issuer: ['https://accounts.google.com', 'accounts.google.com'],
  });
  return {
    userId: payload.sub as string,
    email: payload.email as string | undefined,
  };
}

/**
 * Get or create user in database
 */
async function getOrCreateUser(
  db: D1Database,
  userId: string,
  email?: string,
  provider: 'apple' | 'google' = 'apple'
) {
  // Try to get existing user
  const existingUser = await getUserById(db, userId);

  if (existingUser) {
    // Update last login
    await updateUserLastLogin(db, userId);
    return existingUser;
  }

  // Create new user
  return createUser(db, { id: userId, email, provider });
}

/**
 * Get user stats including credit info
 */
async function getUserStats(db: D1Database, userId: string) {
  try {
    const creditStats = await checkUserCredits(db, userId);
    return {
      usageCount: creditStats.totalUsedToday,
      usageLimit: creditStats.dailyFreeLimit + creditStats.creditBalance,
      remainingRequests: getTotalAvailableCredits(creditStats),
      resetAt: creditStats.dailyResetAt,
    };
  } catch (error) {
    console.error('Error getting user stats:', error);
    return null;
  }
}

/**
 * POST /api/auth
 * Authenticate user with Apple/Google Sign In
 */
authRoutes.post('/', async (c) => {
  try {
    const body = await c.req.json();
    const { identityToken, provider = 'apple' } = body;

    if (!identityToken || typeof identityToken !== 'string') {
      return c.json({ error: 'Missing or invalid identityToken field' }, 400);
    }

    const db = c.env.DB;
    let userId: string;
    let email: string | undefined;

    // Verify token based on provider
    try {
      if (provider === 'google') {
        const result = await verifyGoogleToken(identityToken);
        userId = result.userId;
        email = result.email;
      } else {
        // Default to Apple
        const result = await verifyAppleToken(identityToken, c.env.APPLE_CLIENT_ID);
        userId = result.userId;
        email = result.email;
      }
    } catch (verifyError) {
      console.error('Token verification error:', verifyError);
      return c.json({
        error: 'Authentication failed',
        message: `Invalid ${provider === 'google' ? 'Google' : 'Apple'} Sign In token`,
      }, 401);
    }

    // Get or create user
    const user = await getOrCreateUser(db, userId, email, provider as 'apple' | 'google');

    // Generate JWT tokens
    const accessToken = await generateToken(c.env, userId, email, provider);

    // Get user stats
    const stats = await getUserStats(db, userId);

    return c.json({
      token: accessToken, // iOS primary field
      accessToken, // Alternative field
      refreshToken: accessToken, // Using same token for simplicity
      expiresIn: 2592000, // 30 days in seconds
      user: {
        id: user.id,
        email: user.email,
        name: user.email?.split('@')[0] || null,
        tier: user.tier,
        createdAt: new Date(user.created_at).getTime(),
      },
      usage: stats,
    });
  } catch (error) {
    console.error('Auth error:', error);
    return c.json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    }, 500);
  }
});
