# Supabase Database Migration Guide

This guide walks you through migrating from in-memory user storage to Supabase PostgreSQL for persistent, scalable user data management.

## Why Supabase?

- **PostgreSQL database**: Powerful, reliable, and scalable
- **Built-in auth**: Multiple providers (Apple, Google, Email)
- **Real-time subscriptions**: WebSocket support for live updates
- **Auto-generated APIs**: REST and GraphQL endpoints
- **Free tier**: 500MB database, 2GB bandwidth
- **Row Level Security (RLS)**: Built-in data security

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Create Supabase Project](#create-supabase-project)
3. [Database Schema Setup](#database-schema-setup)
4. [Install Dependencies](#install-dependencies)
5. [Create Supabase Client](#create-supabase-client)
6. [Update Backend Code](#update-backend-code)
7. [Data Migration](#data-migration)
8. [Testing](#testing)
9. [Security & RLS](#security--rls)

---

## Prerequisites

- Supabase account (free tier available)
- Existing backend with in-memory or Redis storage
- Node.js project with TypeScript

---

## Create Supabase Project

### Step 1: Sign Up

1. Go to [https://supabase.com](https://supabase.com)
2. Click "Start your project"
3. Sign in with GitHub

### Step 2: Create New Project

1. Click "New Project"
2. Configure:
   - **Organization**: Create or select
   - **Name**: `instarep-ly-production`
   - **Database Password**: Generate strong password (save it!)
   - **Region**: Choose closest to your users
   - **Pricing Plan**: Free (or Pro for production)
3. Click "Create new project"
4. Wait ~2 minutes for provisioning

### Step 3: Get API Credentials

After creation, go to Settings → API:

- **Project URL**: `https://xxxxx.supabase.co`
- **anon/public key**: `eyJhbG...` (for client-side)
- **service_role key**: `eyJhbG...` (for server-side, keep secret!)

Copy the `service_role` key for backend use.

---

## Database Schema Setup

### Step 1: Create Users Table

Go to SQL Editor in Supabase dashboard and run:

```sql
-- Create users table
CREATE TABLE public.users (
  id TEXT PRIMARY KEY,  -- Apple user ID or auth provider ID
  email TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_login_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  tier TEXT NOT NULL DEFAULT 'free' CHECK (tier IN ('free', 'premium')),

  -- Metadata
  apple_user_id TEXT,
  google_user_id TEXT,

  -- RevenueCat integration (for future)
  revenuecat_customer_id TEXT,
  subscription_status TEXT,
  subscription_expires_at TIMESTAMPTZ,

  -- Indexes
  UNIQUE(email),
  UNIQUE(apple_user_id),
  UNIQUE(google_user_id)
);

-- Create index on email for faster lookups
CREATE INDEX idx_users_email ON public.users(email);
CREATE INDEX idx_users_apple_id ON public.users(apple_user_id);
CREATE INDEX idx_users_tier ON public.users(tier);

-- Add comment
COMMENT ON TABLE public.users IS 'User accounts and subscription information';
```

### Step 2: Create Usage Table

```sql
-- Create usage tracking table
CREATE TABLE public.usage (
  id BIGSERIAL PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  request_count INTEGER NOT NULL DEFAULT 1,
  year_month TEXT NOT NULL,  -- Format: YYYY-MM
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- Constraints
  UNIQUE(user_id, year_month)
);

-- Create indexes
CREATE INDEX idx_usage_user_id ON public.usage(user_id);
CREATE INDEX idx_usage_year_month ON public.usage(year_month);
CREATE INDEX idx_usage_user_month ON public.usage(user_id, year_month);

-- Add comment
COMMENT ON TABLE public.usage IS 'Monthly usage tracking per user';
```

### Step 3: Create Usage History Table

```sql
-- Create detailed usage history for analytics
CREATE TABLE public.usage_history (
  id BIGSERIAL PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  endpoint TEXT NOT NULL,  -- e.g., '/api/generate-reply'
  tokens_used INTEGER,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- Request metadata
  device_id TEXT,
  ip_address INET,
  user_agent TEXT,

  -- Response metadata
  success BOOLEAN NOT NULL DEFAULT TRUE,
  error_message TEXT
);

-- Create indexes
CREATE INDEX idx_usage_history_user_id ON public.usage_history(user_id);
CREATE INDEX idx_usage_history_created_at ON public.usage_history(created_at);
CREATE INDEX idx_usage_history_user_date ON public.usage_history(user_id, created_at);

-- Add comment
COMMENT ON TABLE public.usage_history IS 'Detailed usage logs for analytics and debugging';
```

### Step 4: Create Functions

```sql
-- Function to increment usage count
CREATE OR REPLACE FUNCTION increment_usage(
  p_user_id TEXT,
  p_year_month TEXT
) RETURNS INTEGER AS $$
DECLARE
  v_count INTEGER;
BEGIN
  INSERT INTO public.usage (user_id, year_month, request_count)
  VALUES (p_user_id, p_year_month, 1)
  ON CONFLICT (user_id, year_month)
  DO UPDATE SET
    request_count = public.usage.request_count + 1,
    updated_at = NOW()
  RETURNING request_count INTO v_count;

  RETURN v_count;
END;
$$ LANGUAGE plpgsql;

-- Function to get current month usage
CREATE OR REPLACE FUNCTION get_current_usage(
  p_user_id TEXT
) RETURNS INTEGER AS $$
DECLARE
  v_count INTEGER;
  v_year_month TEXT;
BEGIN
  v_year_month := TO_CHAR(NOW(), 'YYYY-MM');

  SELECT request_count INTO v_count
  FROM public.usage
  WHERE user_id = p_user_id
    AND year_month = v_year_month;

  RETURN COALESCE(v_count, 0);
END;
$$ LANGUAGE plpgsql;

-- Function to check if user can make request
CREATE OR REPLACE FUNCTION can_user_make_request(
  p_user_id TEXT
) RETURNS TABLE(
  allowed BOOLEAN,
  usage_count INTEGER,
  usage_limit INTEGER,
  remaining_requests INTEGER,
  reset_at TIMESTAMPTZ
) AS $$
DECLARE
  v_tier TEXT;
  v_limit INTEGER;
  v_count INTEGER;
  v_reset TIMESTAMPTZ;
BEGIN
  -- Get user tier
  SELECT tier INTO v_tier
  FROM public.users
  WHERE id = p_user_id;

  -- Set limit based on tier
  v_limit := CASE
    WHEN v_tier = 'premium' THEN 1000
    ELSE 50
  END;

  -- Get current usage
  v_count := get_current_usage(p_user_id);

  -- Calculate reset date (first day of next month)
  v_reset := DATE_TRUNC('month', NOW() + INTERVAL '1 month');

  RETURN QUERY SELECT
    v_count < v_limit AS allowed,
    v_count AS usage_count,
    v_limit AS usage_limit,
    GREATEST(0, v_limit - v_count) AS remaining_requests,
    v_reset AS reset_at;
END;
$$ LANGUAGE plpgsql;
```

### Step 5: Create Triggers

```sql
-- Trigger to update last_login_at automatically
CREATE OR REPLACE FUNCTION update_last_login()
RETURNS TRIGGER AS $$
BEGIN
  NEW.last_login_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_update_last_login
BEFORE UPDATE ON public.users
FOR EACH ROW
EXECUTE FUNCTION update_last_login();

-- Trigger to update updated_at on usage table
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_usage_updated_at
BEFORE UPDATE ON public.usage
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();
```

---

## Install Dependencies

```bash
cd backend
npm install @supabase/supabase-js
```

**Update `package.json`:**

```json
{
  "dependencies": {
    "openai": "^4.67.3",
    "jsonwebtoken": "^9.0.2",
    "jose": "^5.1.0",
    "@upstash/redis": "^1.28.0",
    "@supabase/supabase-js": "^2.39.0"
  }
}
```

---

## Create Supabase Client

Create a new file: `backend/lib/supabase.ts`

```typescript
import { createClient } from '@supabase/supabase-js';

// Initialize Supabase client (server-side with service role)
export const supabase = createClient(
  process.env.SUPABASE_URL!,
  process.env.SUPABASE_SERVICE_ROLE_KEY!,
  {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  }
);

// Database types
export interface User {
  id: string;
  email?: string;
  created_at: string;
  last_login_at: string;
  tier: 'free' | 'premium';
  apple_user_id?: string;
  google_user_id?: string;
  revenuecat_customer_id?: string;
  subscription_status?: string;
  subscription_expires_at?: string;
}

export interface Usage {
  id: number;
  user_id: string;
  request_count: number;
  year_month: string;
  created_at: string;
  updated_at: string;
}

export interface UsageHistory {
  id: number;
  user_id: string;
  endpoint: string;
  tokens_used?: number;
  created_at: string;
  device_id?: string;
  ip_address?: string;
  user_agent?: string;
  success: boolean;
  error_message?: string;
}

// User management functions

/**
 * Get or create user
 */
export async function getOrCreateUser(
  userId: string,
  email?: string,
  provider: 'apple' | 'google' | 'email' = 'apple'
): Promise<User> {
  // Try to get existing user
  const { data: existingUser, error: fetchError } = await supabase
    .from('users')
    .select('*')
    .eq('id', userId)
    .single();

  if (existingUser) {
    // Update last login
    const { data: updatedUser } = await supabase
      .from('users')
      .update({ last_login_at: new Date().toISOString() })
      .eq('id', userId)
      .select()
      .single();

    return updatedUser || existingUser;
  }

  // Create new user
  const providerField = `${provider}_user_id`;
  const newUser = {
    id: userId,
    email,
    tier: 'free' as const,
    [providerField]: userId,
  };

  const { data, error } = await supabase
    .from('users')
    .insert(newUser)
    .select()
    .single();

  if (error) {
    console.error('Error creating user:', error);
    throw new Error('Failed to create user');
  }

  return data;
}

/**
 * Get user by ID
 */
export async function getUser(userId: string): Promise<User | null> {
  const { data, error } = await supabase
    .from('users')
    .select('*')
    .eq('id', userId)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      // Not found
      return null;
    }
    throw error;
  }

  return data;
}

/**
 * Update user tier
 */
export async function updateUserTier(
  userId: string,
  tier: 'free' | 'premium'
): Promise<User> {
  const { data, error } = await supabase
    .from('users')
    .update({ tier })
    .eq('id', userId)
    .select()
    .single();

  if (error) throw error;
  return data;
}

// Usage tracking functions

/**
 * Increment usage count for current month
 */
export async function incrementUserUsage(userId: string): Promise<number> {
  const yearMonth = new Date().toISOString().slice(0, 7); // YYYY-MM

  const { data, error } = await supabase.rpc('increment_usage', {
    p_user_id: userId,
    p_year_month: yearMonth,
  });

  if (error) {
    console.error('Error incrementing usage:', error);
    throw error;
  }

  return data;
}

/**
 * Get current month usage
 */
export async function getCurrentUsage(userId: string): Promise<number> {
  const { data, error } = await supabase.rpc('get_current_usage', {
    p_user_id: userId,
  });

  if (error) {
    console.error('Error getting usage:', error);
    return 0;
  }

  return data || 0;
}

/**
 * Check if user can make request
 */
export async function canUserMakeRequest(userId: string): Promise<{
  allowed: boolean;
  usageCount: number;
  usageLimit: number;
  remainingRequests: number;
  resetAt: number;
}> {
  const { data, error } = await supabase.rpc('can_user_make_request', {
    p_user_id: userId,
  });

  if (error) {
    console.error('Error checking user limits:', error);
    throw error;
  }

  const result = Array.isArray(data) ? data[0] : data;

  return {
    allowed: result.allowed,
    usageCount: result.usage_count,
    usageLimit: result.usage_limit,
    remainingRequests: result.remaining_requests,
    resetAt: new Date(result.reset_at).getTime(),
  };
}

/**
 * Log usage to history table (for analytics)
 */
export async function logUsageHistory(params: {
  userId: string;
  endpoint: string;
  tokensUsed?: number;
  deviceId?: string;
  ipAddress?: string;
  userAgent?: string;
  success: boolean;
  errorMessage?: string;
}): Promise<void> {
  const { error } = await supabase.from('usage_history').insert({
    user_id: params.userId,
    endpoint: params.endpoint,
    tokens_used: params.tokensUsed,
    device_id: params.deviceId,
    ip_address: params.ipAddress,
    user_agent: params.userAgent,
    success: params.success,
    error_message: params.errorMessage,
  });

  if (error) {
    console.error('Error logging usage history:', error);
    // Don't throw - logging shouldn't break the request
  }
}

/**
 * Get user stats
 */
export async function getUserStats(userId: string): Promise<{
  usageCount: number;
  usageLimit: number;
  remainingRequests: number;
  resetAt: number;
  tier: string;
} | null> {
  const user = await getUser(userId);
  if (!user) return null;

  const stats = await canUserMakeRequest(userId);

  return {
    usageCount: stats.usageCount,
    usageLimit: stats.usageLimit,
    remainingRequests: stats.remainingRequests,
    resetAt: stats.resetAt,
    tier: user.tier,
  };
}

/**
 * Get usage analytics for a user
 */
export async function getUserAnalytics(
  userId: string,
  months: number = 6
): Promise<Array<{ month: string; count: number }>> {
  const { data, error } = await supabase
    .from('usage')
    .select('year_month, request_count')
    .eq('user_id', userId)
    .order('year_month', { ascending: false })
    .limit(months);

  if (error) {
    console.error('Error fetching analytics:', error);
    return [];
  }

  return data.map((item) => ({
    month: item.year_month,
    count: item.request_count,
  }));
}
```

---

## Update Backend Code

### Update `backend/lib/auth.ts`

Replace in-memory storage with Supabase:

```typescript
import jwt from 'jsonwebtoken';
import { jwtVerify, createRemoteJWKSet } from 'jose';
import {
  getOrCreateUser,
  getUser,
  canUserMakeRequest as supabaseCanUserMakeRequest,
  incrementUserUsage as supabaseIncrementUsage,
  getUserStats as supabaseGetUserStats,
} from './supabase';

const JWT_SECRET = process.env.JWT_SECRET || 'your-secret-key-change-in-production';
const JWT_EXPIRATION = '30d';
const APPLE_JWKS_URI = 'https://appleid.apple.com/auth/keys';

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
  return jwt.sign({ userId, type: 'access' }, JWT_SECRET, {
    expiresIn: JWT_EXPIRATION,
  });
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

// Export Supabase functions (wrapper for consistency)
export const createOrUpdateUser = getOrCreateUser;
export const canUserMakeRequest = supabaseCanUserMakeRequest;
export const incrementUserUsage = supabaseIncrementUsage;
export const getUserStats = supabaseGetUserStats;
```

### Update `backend/api/generate-reply.ts`

```typescript
import { VercelRequest, VercelResponse } from '@vercel/node';
import OpenAI from 'openai';
import { verifyJWT } from '../lib/auth';
import {
  canUserMakeRequest,
  incrementUserUsage,
  getUserStats,
  logUsageHistory,
} from '../lib/supabase';
import { checkDeviceRateLimit } from '../lib/redis'; // Keep Redis for rate limiting

// ... (rest of the implementation)

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // ... authentication code ...

  try {
    // Check user usage limits (from Supabase)
    const usageCheck = await canUserMakeRequest(userId);
    if (!usageCheck.allowed) {
      const resetDate = new Date(usageCheck.resetAt).toLocaleDateString();
      return res.status(429).json({
        error: 'Usage limit exceeded',
        message: `You've reached your monthly limit of ${usageCheck.usageLimit} requests. Resets on ${resetDate}.`,
        remainingRequests: 0,
        resetAt: usageCheck.resetAt,
      });
    }

    // ... device rate limiting ...
    // ... OpenAI API call ...

    // Log to usage history
    await logUsageHistory({
      userId,
      endpoint: '/api/generate-reply',
      tokensUsed: completion.usage?.total_tokens,
      deviceId,
      ipAddress: req.headers['x-forwarded-for'] as string,
      userAgent: req.headers['user-agent'],
      success: true,
    });

    // Increment usage
    await incrementUserUsage(userId);

    // Get updated stats
    const stats = await getUserStats(userId);

    return res.status(200).json({
      reply,
      usage: {
        promptTokens: completion.usage?.prompt_tokens,
        completionTokens: completion.usage?.completion_tokens,
        totalTokens: completion.usage?.total_tokens,
      },
      userUsage: stats
        ? {
            remainingRequests: stats.remainingRequests,
            resetAt: stats.resetAt,
          }
        : undefined,
    });
  } catch (error) {
    // Log error to history
    await logUsageHistory({
      userId,
      endpoint: '/api/generate-reply',
      success: false,
      errorMessage: error instanceof Error ? error.message : 'Unknown error',
    });

    // ... error handling ...
  }
}
```

---

## Environment Variables

### Add to Vercel

```bash
vercel env add SUPABASE_URL
# Paste: https://xxxxx.supabase.co

vercel env add SUPABASE_SERVICE_ROLE_KEY
# Paste: eyJhbG... (service_role key, NOT anon key!)
```

### Update `.env.example`

```bash
# Supabase
SUPABASE_URL=https://xxxxx.supabase.co
SUPABASE_SERVICE_ROLE_KEY=eyJhbG...
```

### Update `vercel.json`

```json
{
  "env": {
    "OPENAI_API_KEY": "@openai-api-key",
    "JWT_SECRET": "@jwt-secret",
    "APPLE_CLIENT_ID": "@apple-client-id",
    "UPSTASH_REDIS_REST_URL": "@upstash-redis-rest-url",
    "UPSTASH_REDIS_REST_TOKEN": "@upstash-redis-rest-token",
    "SUPABASE_URL": "@supabase-url",
    "SUPABASE_SERVICE_ROLE_KEY": "@supabase-service-role-key"
  }
}
```

---

## Data Migration

If you have existing users in Redis/in-memory, migrate them:

Create: `backend/scripts/migrate-to-supabase.ts`

```typescript
import { supabase } from '../lib/supabase';

async function migrateUsers() {
  // Example: If you have users from Redis
  const users = [
    { id: 'user1', email: 'user1@example.com', tier: 'free' },
    { id: 'user2', email: 'user2@example.com', tier: 'premium' },
  ];

  for (const user of users) {
    const { error } = await supabase.from('users').insert({
      id: user.id,
      email: user.email,
      tier: user.tier,
      apple_user_id: user.id,
    });

    if (error) {
      console.error(`Error migrating user ${user.id}:`, error);
    } else {
      console.log(`Migrated user ${user.id}`);
    }
  }
}

migrateUsers();
```

Run:
```bash
npx ts-node backend/scripts/migrate-to-supabase.ts
```

---

## Security & RLS

Enable Row Level Security in Supabase:

```sql
-- Enable RLS on all tables
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.usage_history ENABLE ROW LEVEL SECURITY;

-- Service role can do anything (for backend)
-- No policies needed for service_role key

-- If you add client-side access later, add policies like:
CREATE POLICY "Users can view their own data"
ON public.users FOR SELECT
USING (auth.uid()::text = id);
```

---

## Testing

### Test Database Connection

```bash
# In your backend directory
npm run dev

# Make a test request
curl -X POST http://localhost:3000/api/auth \
  -H "Content-Type: application/json" \
  -d '{"identityToken":"test-token"}'
```

### Verify in Supabase

1. Go to Supabase Dashboard → Table Editor
2. Check `users` table for new entries
3. Check `usage` table after making requests
4. Check `usage_history` for detailed logs

---

## Next Steps

✅ **Database migration complete!**

Now you have:
- Persistent user storage
- Usage tracking with history
- Analytics-ready schema
- Scalable PostgreSQL database

**Continue with:**
1. [Supabase Multi-Auth Setup](./SUPABASE_AUTH_SETUP.md) - Add Google, Email auth
2. [RevenueCat Integration](./REVENUECAT_SETUP.md) - Add premium tiers
3. Analytics dashboard using `usage_history` table

---

## Resources

- [Supabase Documentation](https://supabase.com/docs)
- [Supabase JavaScript Client](https://supabase.com/docs/reference/javascript)
- [PostgreSQL Functions](https://supabase.com/docs/guides/database/functions)
