import { Context, Next } from 'hono';
import { Env, AuthUser } from '../types';
import * as jose from 'jose';

// Extend Hono's context to include user
declare module 'hono' {
  interface ContextVariableMap {
    user: AuthUser;
  }
}

/**
 * Auth middleware - validates JWT token and sets user in context
 * Supports both new tokens (sub) and legacy Vercel tokens (userId)
 */
export async function authMiddleware(
  c: Context<{ Bindings: Env }>,
  next: Next
): Promise<Response | void> {
  const authHeader = c.req.header('Authorization');

  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return c.json({ error: 'Missing or invalid authorization header' }, 401);
  }

  const token = authHeader.substring(7);

  try {
    const secret = new TextEncoder().encode(c.env.JWT_SECRET);
    const { payload } = await jose.jwtVerify(token, secret);

    // Support both 'sub' (new tokens) and 'userId' (legacy Vercel tokens)
    const userId = (payload.sub || payload.userId) as string | undefined;
    
    if (!userId) {
      return c.json({ error: 'Invalid token: missing user ID' }, 401);
    }

    // Set user in context for downstream handlers
    c.set('user', {
      sub: userId,
      email: payload.email as string | undefined,
      provider: payload.provider as string | undefined,
      iat: payload.iat,
      exp: payload.exp,
    });

    await next();
  } catch (error) {
    if (error instanceof jose.errors.JWTExpired) {
      return c.json({ error: 'Token expired' }, 401);
    }
    console.error('JWT verification error:', error);
    return c.json({ error: 'Invalid token' }, 401);
  }
}

/**
 * Optional auth middleware - sets user if valid token, continues otherwise
 */
export async function optionalAuthMiddleware(
  c: Context<{ Bindings: Env }>,
  next: Next
): Promise<Response | void> {
  const authHeader = c.req.header('Authorization');

  if (authHeader && authHeader.startsWith('Bearer ')) {
    const token = authHeader.substring(7);

    try {
      const secret = new TextEncoder().encode(c.env.JWT_SECRET);
      const { payload } = await jose.jwtVerify(token, secret);

      if (payload.sub) {
        c.set('user', {
          sub: payload.sub,
          email: payload.email as string | undefined,
          provider: payload.provider as string | undefined,
          iat: payload.iat,
          exp: payload.exp,
        });
      }
    } catch (error) {
      // Token invalid, but we continue without user
      console.log('Optional auth failed:', error);
    }
  }

  await next();
}

/**
 * Generate a JWT token for a user
 * Includes both 'sub' and 'userId' for compatibility with legacy tokens
 */
export async function generateToken(
  env: Env,
  userId: string,
  email?: string,
  provider?: string
): Promise<string> {
  const secret = new TextEncoder().encode(env.JWT_SECRET);

  const token = await new jose.SignJWT({
    sub: userId,
    userId: userId, // Legacy field for Vercel compatibility
    email,
    provider,
    type: 'access', // Legacy field
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuedAt()
    .setExpirationTime('30d')
    .sign(secret);

  return token;
}
