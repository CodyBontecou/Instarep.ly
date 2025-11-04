# Upstash Redis Integration Guide

This guide walks you through replacing the in-memory rate limiting with Upstash Redis for persistent, distributed rate limiting across serverless instances.

## Why Upstash Redis?

- **Serverless-native**: Perfect for Vercel serverless functions
- **Pay-per-request**: Only pay for what you use
- **Global replication**: Low latency worldwide
- **REST API**: Works with edge functions and serverless
- **Persistent**: Rate limits survive cold starts

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Create Upstash Account](#create-upstash-account)
3. [Install Dependencies](#install-dependencies)
4. [Create Redis Client](#create-redis-client)
5. [Update Rate Limiting Logic](#update-rate-limiting-logic)
6. [Update User Storage](#update-user-storage)
7. [Environment Variables](#environment-variables)
8. [Testing](#testing)
9. [Cost Estimation](#cost-estimation)

---

## Prerequisites

- Upstash account (free tier available)
- Existing backend deployed on Vercel
- Node.js project with TypeScript

---

## Create Upstash Account

### Step 1: Sign Up

1. Go to [https://upstash.com](https://upstash.com)
2. Click "Sign Up" (free tier available)
3. Sign in with GitHub or email

### Step 2: Create Redis Database

1. Click "Create Database"
2. Configure:
   - **Name**: `instarep-ly-production`
   - **Type**: Regional (or Global for better latency)
   - **Region**: Choose closest to your users
   - **TLS**: Enabled (recommended)
3. Click "Create"

### Step 3: Get Credentials

After creation, you'll see:
- **UPSTASH_REDIS_REST_URL**: `https://your-db.upstash.io`
- **UPSTASH_REDIS_REST_TOKEN**: `AXxxx...`

Copy these for later use.

---

## Install Dependencies

```bash
cd backend
npm install @upstash/redis
npm install --save-dev @types/node
```

**Update `package.json`:**

```json
{
  "dependencies": {
    "openai": "^4.67.3",
    "jsonwebtoken": "^9.0.2",
    "jose": "^5.1.0",
    "@upstash/redis": "^1.28.0"
  }
}
```

---

## Create Redis Client

Create a new file: `backend/lib/redis.ts`

```typescript
import { Redis } from '@upstash/redis';

// Initialize Upstash Redis client
export const redis = new Redis({
  url: process.env.UPSTASH_REDIS_REST_URL!,
  token: process.env.UPSTASH_REDIS_REST_TOKEN!,
});

// Rate limiting helpers
export const RATE_LIMIT_WINDOW = 60; // 1 minute in seconds
export const MAX_REQUESTS_PER_WINDOW = 10;

/**
 * Check and increment rate limit for a device
 * @param deviceId Unique device identifier
 * @returns { allowed: boolean, remaining: number, retryAfter?: number }
 */
export async function checkDeviceRateLimit(deviceId: string): Promise<{
  allowed: boolean;
  remaining: number;
  retryAfter?: number;
}> {
  const key = `ratelimit:device:${deviceId}`;

  // Get current count
  const current = await redis.get<number>(key);

  if (current === null) {
    // First request, set counter with expiration
    await redis.setex(key, RATE_LIMIT_WINDOW, 1);
    return {
      allowed: true,
      remaining: MAX_REQUESTS_PER_WINDOW - 1,
    };
  }

  if (current >= MAX_REQUESTS_PER_WINDOW) {
    // Get TTL to calculate retry-after
    const ttl = await redis.ttl(key);
    return {
      allowed: false,
      remaining: 0,
      retryAfter: ttl > 0 ? ttl : RATE_LIMIT_WINDOW,
    };
  }

  // Increment counter
  await redis.incr(key);

  return {
    allowed: true,
    remaining: MAX_REQUESTS_PER_WINDOW - current - 1,
  };
}

/**
 * Get user data from Redis
 */
export async function getUserFromRedis(userId: string) {
  const key = `user:${userId}`;
  return await redis.get(key);
}

/**
 * Set user data in Redis
 */
export async function setUserInRedis(userId: string, userData: any, expirationDays = 30) {
  const key = `user:${userId}`;
  const expirationSeconds = expirationDays * 24 * 60 * 60;
  await redis.setex(key, expirationSeconds, JSON.stringify(userData));
}

/**
 * Increment user usage count
 */
export async function incrementUserUsage(userId: string): Promise<number> {
  const currentMonth = new Date().toISOString().slice(0, 7); // YYYY-MM
  const key = `usage:${userId}:${currentMonth}`;

  const count = await redis.incr(key);

  // Set expiration to end of next month (to allow querying past month)
  if (count === 1) {
    const now = new Date();
    const endOfNextMonth = new Date(now.getFullYear(), now.getMonth() + 2, 1);
    const ttl = Math.floor((endOfNextMonth.getTime() - now.getTime()) / 1000);
    await redis.expire(key, ttl);
  }

  return count;
}

/**
 * Get user usage for current month
 */
export async function getUserUsage(userId: string): Promise<number> {
  const currentMonth = new Date().toISOString().slice(0, 7); // YYYY-MM
  const key = `usage:${userId}:${currentMonth}`;
  const count = await redis.get<number>(key);
  return count ?? 0;
}

/**
 * Check if user can make request (within monthly limit)
 */
export async function canUserMakeRequest(
  userId: string,
  tier: 'free' | 'premium' = 'free'
): Promise<{
  allowed: boolean;
  usageCount: number;
  usageLimit: number;
  remainingRequests: number;
  resetAt: number;
}> {
  const limits = {
    free: 50,
    premium: 1000,
  };

  const usageCount = await getUserUsage(userId);
  const usageLimit = limits[tier];
  const remainingRequests = Math.max(0, usageLimit - usageCount);

  // Calculate reset timestamp (1st of next month)
  const now = new Date();
  const resetDate = new Date(now.getFullYear(), now.getMonth() + 1, 1);
  const resetAt = resetDate.getTime();

  return {
    allowed: usageCount < usageLimit,
    usageCount,
    usageLimit,
    remainingRequests,
    resetAt,
  };
}
```

---

## Update Rate Limiting Logic

**Update `backend/api/generate-reply.ts`:**

```typescript
import { VercelRequest, VercelResponse } from '@vercel/node';
import OpenAI from 'openai';
import { verifyJWT, getUserStats } from '../lib/auth';
import {
  checkDeviceRateLimit,
  incrementUserUsage,
  canUserMakeRequest,
} from '../lib/redis';

// Initialize OpenAI client
const openai = new OpenAI({
  apiKey: process.env.OPENAI_API_KEY,
});

interface ReplyRequest {
  comment: string;
  deviceId?: string;
  settings?: {
    tone?: string;
    style?: string;
    maxLength?: number;
    includeEmojis?: boolean;
    customPrompt?: string;
  };
}

// ... (keep buildSystemPrompt function)

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify authentication
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing or invalid authorization header',
      });
    }

    const token = authHeader.substring(7);
    let userId: string;
    try {
      const decoded = verifyJWT(token);
      userId = decoded.userId;
    } catch (error) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    const body = req.body as ReplyRequest;

    if (!body.comment || typeof body.comment !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid comment field' });
    }

    // Check user usage limits (from Redis)
    const usageCheck = await canUserMakeRequest(userId, 'free');
    if (!usageCheck.allowed) {
      const resetDate = new Date(usageCheck.resetAt).toLocaleDateString();
      return res.status(429).json({
        error: 'Usage limit exceeded',
        message: `You've reached your monthly limit of ${usageCheck.usageLimit} requests. Resets on ${resetDate}.`,
        remainingRequests: 0,
        resetAt: usageCheck.resetAt,
      });
    }

    // Check device rate limit (from Redis)
    const deviceId = body.deviceId || (req.headers['x-forwarded-for'] as string) || 'unknown';
    const rateLimit = await checkDeviceRateLimit(deviceId);

    if (!rateLimit.allowed) {
      return res.status(429).json({
        error: 'Rate limit exceeded',
        retryAfter: rateLimit.retryAfter,
        message: `Too many requests. Please try again in ${rateLimit.retryAfter} seconds.`,
      });
    }

    // Build system prompt
    const systemPrompt = buildSystemPrompt(body.settings);

    // Call OpenAI API
    const completion = await openai.chat.completions.create({
      model: 'gpt-4o-mini',
      messages: [
        { role: 'system', content: systemPrompt },
        {
          role: 'user',
          content: `Generate a reply to this comment: "${body.comment}"`,
        },
      ],
      max_tokens: 150,
      temperature: 0.7,
    });

    const reply = completion.choices[0]?.message?.content?.trim();

    if (!reply) {
      throw new Error('No reply generated');
    }

    // Increment user usage count in Redis
    const newUsageCount = await incrementUserUsage(userId);

    // Get updated limits
    const updatedCheck = await canUserMakeRequest(userId, 'free');

    return res.status(200).json({
      reply,
      usage: {
        promptTokens: completion.usage?.prompt_tokens,
        completionTokens: completion.usage?.completion_tokens,
        totalTokens: completion.usage?.total_tokens,
      },
      userUsage: {
        remainingRequests: updatedCheck.remainingRequests,
        resetAt: updatedCheck.resetAt,
      },
    });
  } catch (error) {
    console.error('Error generating reply:', error);

    if (error instanceof OpenAI.APIError) {
      return res.status(error.status || 500).json({
        error: 'OpenAI API error',
        message: error.message,
      });
    }

    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}

function buildSystemPrompt(settings?: ReplyRequest['settings']): string {
  if (settings?.customPrompt) {
    return settings.customPrompt;
  }

  let prompt = 'You are a helpful assistant that generates thoughtful, engaging replies to social media comments.';

  if (settings?.tone) {
    prompt += ` Use a ${settings.tone} tone.`;
  }

  if (settings?.style) {
    prompt += ` Write in a ${settings.style} style.`;
  }

  if (settings?.includeEmojis) {
    prompt += ' You may include relevant emojis to make the reply more engaging.';
  } else {
    prompt += ' Do not use emojis.';
  }

  if (settings?.maxLength) {
    prompt += ` Keep the reply under ${settings.maxLength} characters.`;
  }

  return prompt;
}
```

---

## Update User Storage

**Update `backend/lib/auth.ts`** to use Redis instead of in-memory Map:

```typescript
import jwt from 'jsonwebtoken';
import { jwtVerify, createRemoteJWKSet } from 'jose';
import {
  getUserUsage,
  canUserMakeRequest,
  setUserInRedis,
  getUserFromRedis,
} from './redis';

const JWT_SECRET = process.env.JWT_SECRET || 'your-secret-key-change-in-production';
const JWT_EXPIRATION = '30d';
const APPLE_JWKS_URI = 'https://appleid.apple.com/auth/keys';

interface User {
  id: string;
  email?: string;
  createdAt: number;
  lastLoginAt: number;
  tier: 'free' | 'premium';
}

// Verify Apple Sign In identity token
export async function verifyAppleToken(identityToken: string): Promise<{
  userId: string;
  email?: string;
}> {
  try {
    const JWKS = createRemoteJWKSet(new URL(APPLE_JWKS_URI));

    const { payload } = await jwtVerify(identityToken, JWKS, {
      issuer: 'https://appleid.apple.com',
      audience: process.env.APPLE_CLIENT_ID || 'your-app-bundle-id',
    });

    const userId = payload.sub as string;
    const email = payload.email as string | undefined;

    return { userId, email };
  } catch (error) {
    throw new Error('Invalid Apple Sign In token');
  }
}

// Generate JWT token
export function generateJWT(userId: string): string {
  return jwt.sign(
    {
      userId,
      type: 'access',
    },
    JWT_SECRET,
    {
      expiresIn: JWT_EXPIRATION,
    }
  );
}

// Verify JWT token
export function verifyJWT(token: string): { userId: string } {
  try {
    const decoded = jwt.verify(token, JWT_SECRET) as { userId: string };
    return { userId: decoded.userId };
  } catch (error) {
    throw new Error('Invalid or expired token');
  }
}

// Get or create user (now using Redis)
export async function getOrCreateUser(userId: string, email?: string): Promise<User> {
  let user = await getUserFromRedis(userId) as User | null;

  if (!user) {
    const now = Date.now();
    user = {
      id: userId,
      email,
      createdAt: now,
      lastLoginAt: now,
      tier: 'free',
    };
    await setUserInRedis(userId, user);
  } else {
    user.lastLoginAt = Date.now();
    await setUserInRedis(userId, user);
  }

  return user;
}

// Get user stats
export async function getUserStats(userId: string): Promise<{
  usageCount: number;
  usageLimit: number;
  remainingRequests: number;
  resetAt: number;
  tier: string;
} | null> {
  const user = await getUserFromRedis(userId) as User | null;
  if (!user) return null;

  const stats = await canUserMakeRequest(userId, user.tier);

  return {
    usageCount: stats.usageCount,
    usageLimit: stats.usageLimit,
    remainingRequests: stats.remainingRequests,
    resetAt: stats.resetAt,
    tier: user.tier,
  };
}
```

---

## Environment Variables

### Add to Vercel

```bash
vercel env add UPSTASH_REDIS_REST_URL
# Paste: https://your-db.upstash.io

vercel env add UPSTASH_REDIS_REST_TOKEN
# Paste: AXxxx...
```

Select "Production", "Preview", and "Development" for each.

### Update `.env.example`

```bash
# OpenAI API Key
OPENAI_API_KEY=sk-your-openai-api-key-here

# JWT Secret
JWT_SECRET=your-super-secret-jwt-key-change-this-in-production

# Apple Sign In
APPLE_CLIENT_ID=com.bontecou.InstaReply

# Upstash Redis
UPSTASH_REDIS_REST_URL=https://your-db.upstash.io
UPSTASH_REDIS_REST_TOKEN=AXxxx...
```

### Update `vercel.json`

```json
{
  "version": 2,
  "builds": [
    {
      "src": "api/**/*.ts",
      "use": "@vercel/node"
    }
  ],
  "routes": [
    {
      "src": "/api/(.*)",
      "dest": "/api/$1"
    }
  ],
  "env": {
    "OPENAI_API_KEY": "@openai-api-key",
    "JWT_SECRET": "@jwt-secret",
    "APPLE_CLIENT_ID": "@apple-client-id",
    "UPSTASH_REDIS_REST_URL": "@upstash-redis-rest-url",
    "UPSTASH_REDIS_REST_TOKEN": "@upstash-redis-rest-token"
  }
}
```

---

## Testing

### Local Testing

1. **Update `.env` file:**

```bash
UPSTASH_REDIS_REST_URL=https://your-db.upstash.io
UPSTASH_REDIS_REST_TOKEN=AXxxx...
```

2. **Start development server:**

```bash
npm run dev
```

3. **Test rate limiting:**

```bash
# Make 15 requests quickly (should get rate limited after 10)
for i in {1..15}; do
  curl -X POST http://localhost:3000/api/generate-reply \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer your-jwt-token" \
    -d '{"comment":"test","deviceId":"test-device"}' \
    && echo "\nRequest $i"
done
```

### Verify in Upstash Console

1. Go to [Upstash Console](https://console.upstash.com)
2. Click on your database
3. Go to "Data Browser"
4. You should see keys like:
   - `ratelimit:device:test-device`
   - `usage:user-id:2025-11`
   - `user:user-id`

### Production Testing

1. Deploy to Vercel:

```bash
npm run deploy
```

2. Test with your iOS app
3. Monitor Redis usage in Upstash console

---

## Cost Estimation

### Upstash Free Tier

- **Commands**: 10,000 per day
- **Storage**: 256 MB
- **Bandwidth**: 1 GB

### Estimated Usage

**Per Request:**
- Device rate limit check: ~3 commands (GET, INCR, TTL)
- User usage check: ~2 commands (GET)
- User usage increment: ~2 commands (INCR, EXPIRE)
- **Total: ~7 commands per request**

**With 1000 users making 50 requests/month each:**
- Total requests: 50,000/month
- Total commands: 350,000/month (~11,667/day)
- **Cost**: Free tier sufficient, or ~$3/month on paid tier

### When to Upgrade

Upgrade to paid tier ($0.40 per 100K commands) when:
- Daily commands exceed 10,000
- Need higher throughput
- Need more storage for user data

---

## Monitoring

### View Usage

1. Go to [Upstash Console](https://console.upstash.com)
2. Select your database
3. Check "Metrics" tab for:
   - Commands per second
   - Storage usage
   - Latency

### Set up Alerts

In Upstash console:
1. Go to "Alerts"
2. Create alert for:
   - Command count approaching limit
   - High latency (>100ms)
   - Error rate

---

## Troubleshooting

### Error: "Connection refused"

- Check `UPSTASH_REDIS_REST_URL` is correct
- Verify token has not expired
- Check Upstash dashboard for service status

### High Latency

- Use Global database instead of Regional
- Enable connection pooling
- Check Vercel function region matches Redis region

### Rate Limit Not Working

- Verify Redis keys are being set (check Data Browser)
- Check TTL is being set correctly
- Ensure deviceId is consistent across requests

---

## Next Steps

✅ **You've completed Upstash Redis integration!**

Consider these additional improvements:

1. **Add Redis caching** for user data to reduce database calls
2. **Implement sliding window** rate limiting for smoother UX
3. **Add usage analytics** by aggregating Redis data
4. **Set up monitoring** with Upstash alerts
5. **Migrate to Supabase** for persistent user storage

---

## Additional Resources

- [Upstash Redis Documentation](https://docs.upstash.com/redis)
- [Upstash Rate Limiting](https://upstash.com/docs/redis/features/ratelimiting)
- [Vercel + Upstash Integration](https://vercel.com/integrations/upstash)
