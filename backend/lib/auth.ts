import jwt from 'jsonwebtoken';
import { jwtVerify, createRemoteJWKSet } from 'jose';
import {
  getOrCreateUser as supabaseGetOrCreateUser,
  canUserMakeRequest as supabaseCanUserMakeRequest,
  incrementUserUsage as supabaseIncrementUsage,
  getUserStats as supabaseGetUserStats,
} from './supabase';

// JWT secret - MUST be set as environment variable in production
const JWT_SECRET = process.env.JWT_SECRET || 'your-secret-key-change-in-production';
const JWT_ACCESS_EXPIRATION = '15m'; // Access tokens expire after 15 minutes
const JWT_REFRESH_EXPIRATION = '30d'; // Refresh tokens expire after 30 days

// Apple's public key endpoint for verifying Sign in with Apple tokens
const APPLE_JWKS_URI = 'https://appleid.apple.com/auth/keys';

// Google's public key endpoint for verifying Google Sign-In tokens
const GOOGLE_JWKS_URI = 'https://www.googleapis.com/oauth2/v3/certs';

// JWKS cache with TTL to avoid fetching keys on every request (ISO-128)
// Apple and Google rarely change their signing keys, so 24-hour cache is safe
interface JWKSCache {
  jwks: ReturnType<typeof createRemoteJWKSet>;
  expiresAt: number;
}

const JWKS_CACHE_TTL = 24 * 60 * 60 * 1000; // 24 hours in milliseconds
const jwksCache = new Map<string, JWKSCache>();

/**
 * Get cached JWKS or create new one with TTL
 * Performance improvement: Eliminates 100-200ms latency per auth request
 */
function getCachedJWKS(uri: string): ReturnType<typeof createRemoteJWKSet> {
  const now = Date.now();
  const cached = jwksCache.get(uri);

  if (cached && now < cached.expiresAt) {
    return cached.jwks;
  }

  // Create new JWKS and cache it
  const jwks = createRemoteJWKSet(new URL(uri));
  jwksCache.set(uri, {
    jwks,
    expiresAt: now + JWKS_CACHE_TTL,
  });

  return jwks;
}

// Usage limits (now managed by Supabase)
export const USAGE_LIMITS = {
  free: 30, // 30 requests per month
  premium: 1000, // 1000 requests per month
};

// Verify Apple Sign In identity token
export async function verifyAppleToken(identityToken: string): Promise<{
  userId: string;
  email?: string;
}> {
  try {
    // Use cached JWKS to eliminate 100-200ms latency (ISO-128)
    const JWKS = getCachedJWKS(APPLE_JWKS_URI);

    const { payload } = await jwtVerify(identityToken, JWKS, {
      issuer: 'https://appleid.apple.com',
      audience: process.env.APPLE_CLIENT_ID || 'your-app-bundle-id',
    });

    // Extract user info from Apple's token
    const userId = payload.sub as string;
    const email = payload.email as string | undefined;

    return { userId, email };
  } catch (error) {
    throw new Error('Invalid Apple Sign In token');
  }
}

// Verify Google Sign In identity token
export async function verifyGoogleToken(identityToken: string): Promise<{
  userId: string;
  email?: string;
}> {
  try {
    // Use cached JWKS to eliminate 100-200ms latency (ISO-128)
    const JWKS = getCachedJWKS(GOOGLE_JWKS_URI);

    const { payload } = await jwtVerify(identityToken, JWKS, {
      issuer: ['https://accounts.google.com', 'accounts.google.com'],
      audience: process.env.GOOGLE_CLIENT_ID,
    });

    // Extract user info from Google's token
    const userId = payload.sub as string;
    const email = payload.email as string | undefined;

    return { userId, email };
  } catch (error) {
    console.error('Google token verification error:', error);
    throw new Error('Invalid Google Sign In token');
  }
}

// Generate JWT access token for authenticated user
export function generateJWT(userId: string): string {
  return jwt.sign(
    {
      userId,
      type: 'access',
    },
    JWT_SECRET,
    {
      expiresIn: JWT_ACCESS_EXPIRATION,
    }
  );
}

// Generate JWT refresh token for authenticated user
export function generateRefreshToken(userId: string): string {
  return jwt.sign(
    {
      userId,
      type: 'refresh',
    },
    JWT_SECRET,
    {
      expiresIn: JWT_REFRESH_EXPIRATION,
    }
  );
}

// Verify JWT token
export function verifyJWT(token: string): { userId: string; type?: string } {
  try {
    const decoded = jwt.verify(token, JWT_SECRET) as { userId: string; type?: string };
    return { userId: decoded.userId, type: decoded.type };
  } catch (error) {
    throw new Error('Invalid or expired token');
  }
}

// Export Supabase functions (wrapper for consistency with existing API)
export const getOrCreateUser = supabaseGetOrCreateUser;
export const canUserMakeRequest = supabaseCanUserMakeRequest;
export const incrementUserUsage = supabaseIncrementUsage;
export const getUserStats = supabaseGetUserStats;
