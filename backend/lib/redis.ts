import { Redis } from '@upstash/redis';

/**
 * Upstash Redis client for distributed rate limiting (ISO-128)
 *
 * This replaces in-memory rate limiting to work across serverless instances.
 * Requires UPSTASH_REDIS_REST_URL and UPSTASH_REDIS_REST_TOKEN environment variables.
 *
 * Set up Upstash Redis at: https://console.upstash.com/
 */

// Optional Redis client - gracefully degrades if not configured
let redis: Redis | null = null;

try {
  if (process.env.UPSTASH_REDIS_REST_URL && process.env.UPSTASH_REDIS_REST_TOKEN) {
    redis = new Redis({
      url: process.env.UPSTASH_REDIS_REST_URL.trim(),
      token: process.env.UPSTASH_REDIS_REST_TOKEN.trim(),
    });
    console.log('[Redis] Connected to Upstash Redis for distributed rate limiting');
  } else {
    console.warn(
      '[Redis] UPSTASH_REDIS_REST_URL or UPSTASH_REDIS_REST_TOKEN not set. ' +
      'Distributed rate limiting disabled. Set up Redis at https://console.upstash.com/'
    );
  }
} catch (error) {
  console.error('[Redis] Failed to initialize Redis client:', error);
}

/**
 * Check rate limit using Redis
 * Falls back to allowing request if Redis is unavailable
 */
export async function checkRateLimit(
  key: string,
  maxRequests: number,
  windowMs: number
): Promise<{ allowed: boolean; retryAfter?: number }> {
  // If Redis is not configured, allow the request (graceful degradation)
  if (!redis) {
    return { allowed: true };
  }

  try {
    const now = Date.now();
    const windowKey = `ratelimit:${key}`;

    // Use Redis pipeline for atomic operations
    const pipeline = redis.pipeline();
    pipeline.get(windowKey);
    const results = await pipeline.exec();

    const data = results[0] as { count: number; resetTime: number } | null;

    if (!data || now > data.resetTime) {
      // Create new window
      const newData = {
        count: 1,
        resetTime: now + windowMs,
      };
      await redis.set(windowKey, JSON.stringify(newData), {
        px: windowMs, // Expire after window
      });
      return { allowed: true };
    }

    if (data.count >= maxRequests) {
      const retryAfter = Math.ceil((data.resetTime - now) / 1000);
      return { allowed: false, retryAfter };
    }

    // Increment count
    const updatedData = {
      count: data.count + 1,
      resetTime: data.resetTime,
    };
    await redis.set(windowKey, JSON.stringify(updatedData), {
      px: data.resetTime - now, // Keep same expiry
    });

    return { allowed: true };
  } catch (error) {
    console.error('[Redis] Rate limit check failed:', error);
    // On error, allow the request (fail open)
    return { allowed: true };
  }
}

export { redis };
