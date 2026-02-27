import { Context, Next } from 'hono';
import { Env } from '../types';

interface RateLimitConfig {
  windowMs: number; // Time window in milliseconds
  maxRequests: number; // Max requests per window
  keyPrefix?: string; // Key prefix for different rate limit types
}

interface RateLimitData {
  count: number;
  resetAt: number;
}

/**
 * Rate limiting middleware using Cloudflare KV
 */
export function rateLimitMiddleware(config: RateLimitConfig) {
  return async function (
    c: Context<{ Bindings: Env }>,
    next: Next
  ): Promise<Response | void> {
    const user = c.get('user');
    const identifier = user?.sub || c.req.header('cf-connecting-ip') || 'anonymous';
    const prefix = config.keyPrefix || 'ratelimit';
    const key = `${prefix}:${identifier}`;

    try {
      const kv = c.env.RATE_LIMIT_KV;
      const now = Date.now();

      // Get current rate limit data
      const dataStr = await kv.get(key);
      let data: RateLimitData;

      if (dataStr) {
        data = JSON.parse(dataStr);

        // Check if window has expired
        if (now > data.resetAt) {
          // Start new window
          data = { count: 1, resetAt: now + config.windowMs };
        } else if (data.count >= config.maxRequests) {
          // Rate limit exceeded
          const retryAfter = Math.ceil((data.resetAt - now) / 1000);

          return c.json(
            {
              error: 'Rate limit exceeded',
              retry_after_seconds: retryAfter,
            },
            429,
            {
              'Retry-After': String(retryAfter),
              'X-RateLimit-Limit': String(config.maxRequests),
              'X-RateLimit-Remaining': '0',
              'X-RateLimit-Reset': String(Math.floor(data.resetAt / 1000)),
            }
          );
        } else {
          // Increment counter
          data.count++;
        }
      } else {
        // First request in window
        data = { count: 1, resetAt: now + config.windowMs };
      }

      // Store updated data with TTL
      const ttlSeconds = Math.ceil(config.windowMs / 1000);
      await kv.put(key, JSON.stringify(data), { expirationTtl: ttlSeconds });

      // Set rate limit headers
      c.header('X-RateLimit-Limit', String(config.maxRequests));
      c.header('X-RateLimit-Remaining', String(config.maxRequests - data.count));
      c.header('X-RateLimit-Reset', String(Math.floor(data.resetAt / 1000)));

      await next();
    } catch (error) {
      console.error('Rate limit error:', error);
      // On error, allow the request (fail open)
      await next();
    }
  };
}

/**
 * Check rate limit without middleware (for use in handlers)
 */
export async function checkRateLimit(
  kv: KVNamespace,
  identifier: string,
  config: RateLimitConfig
): Promise<{ allowed: boolean; remaining: number; resetAt: number }> {
  const prefix = config.keyPrefix || 'ratelimit';
  const key = `${prefix}:${identifier}`;
  const now = Date.now();

  const dataStr = await kv.get(key);
  let data: RateLimitData;

  if (dataStr) {
    data = JSON.parse(dataStr);

    if (now > data.resetAt) {
      data = { count: 1, resetAt: now + config.windowMs };
    } else if (data.count >= config.maxRequests) {
      return {
        allowed: false,
        remaining: 0,
        resetAt: data.resetAt,
      };
    } else {
      data.count++;
    }
  } else {
    data = { count: 1, resetAt: now + config.windowMs };
  }

  const ttlSeconds = Math.ceil(config.windowMs / 1000);
  await kv.put(key, JSON.stringify(data), { expirationTtl: ttlSeconds });

  return {
    allowed: true,
    remaining: config.maxRequests - data.count,
    resetAt: data.resetAt,
  };
}
