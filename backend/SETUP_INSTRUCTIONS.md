# Supabase Database Setup - Complete ✅

## What's Been Implemented

### Phase 2: Database Migration (COMPLETED)

✅ **Code Changes:**
- Created `backend/lib/supabase.ts` - Supabase client and database functions
- Updated `backend/lib/auth.ts` - Now uses Supabase instead of in-memory storage
- Updated `backend/api/auth.ts` - Made async with Supabase integration
- Updated `backend/api/generate-reply.ts` - Added usage logging and async operations
- Updated `backend/api/user-stats.ts` - Made async with Supabase
- Updated `backend/vercel.json` - Added Supabase environment variables
- Updated `backend/.env.example` - Added Supabase configuration
- Installed `@supabase/supabase-js` package

✅ **TypeScript Compilation:** All files compile successfully with no errors

## Required Steps to Complete Setup

### 1. Create Supabase Database Tables

You need to manually run these SQL scripts in your Supabase SQL Editor at:
https://supabase.com/dashboard/project/kbnlpvatdjysxtjvxdft/sql/new

**Run these 5 scripts in order:**

**Script 1 - Create Users Table:**
```sql
CREATE TABLE IF NOT EXISTS public.users (
  id TEXT PRIMARY KEY,
  email TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_login_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  tier TEXT NOT NULL DEFAULT 'free' CHECK (tier IN ('free', 'premium')),
  apple_user_id TEXT,
  google_user_id TEXT,
  revenuecat_customer_id TEXT,
  subscription_status TEXT,
  subscription_expires_at TIMESTAMPTZ,
  UNIQUE(email),
  UNIQUE(apple_user_id),
  UNIQUE(google_user_id)
);
CREATE INDEX IF NOT EXISTS idx_users_email ON public.users(email);
CREATE INDEX IF NOT EXISTS idx_users_apple_id ON public.users(apple_user_id);
CREATE INDEX IF NOT EXISTS idx_users_tier ON public.users(tier);
```

**Script 2 - Create Usage Table:**
```sql
CREATE TABLE IF NOT EXISTS public.usage (
  id BIGSERIAL PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  request_count INTEGER NOT NULL DEFAULT 1,
  year_month TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(user_id, year_month)
);
CREATE INDEX IF NOT EXISTS idx_usage_user_id ON public.usage(user_id);
CREATE INDEX IF NOT EXISTS idx_usage_year_month ON public.usage(year_month);
```

**Script 3 - Create Usage History Table:**
```sql
CREATE TABLE IF NOT EXISTS public.usage_history (
  id BIGSERIAL PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  endpoint TEXT NOT NULL,
  tokens_used INTEGER,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  device_id TEXT,
  ip_address INET,
  user_agent TEXT,
  success BOOLEAN NOT NULL DEFAULT TRUE,
  error_message TEXT
);
CREATE INDEX IF NOT EXISTS idx_usage_history_user_id ON public.usage_history(user_id);
CREATE INDEX IF NOT EXISTS idx_usage_history_created_at ON public.usage_history(created_at);
```

**Script 4 - Create Database Functions:**
```sql
CREATE OR REPLACE FUNCTION increment_usage(p_user_id TEXT, p_year_month TEXT) RETURNS INTEGER AS $$
DECLARE v_count INTEGER;
BEGIN
  INSERT INTO public.usage (user_id, year_month, request_count) VALUES (p_user_id, p_year_month, 1)
  ON CONFLICT (user_id, year_month) DO UPDATE SET request_count = public.usage.request_count + 1, updated_at = NOW()
  RETURNING request_count INTO v_count;
  RETURN v_count;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION get_current_usage(p_user_id TEXT) RETURNS INTEGER AS $$
DECLARE v_count INTEGER; v_year_month TEXT;
BEGIN
  v_year_month := TO_CHAR(NOW(), 'YYYY-MM');
  SELECT request_count INTO v_count FROM public.usage WHERE user_id = p_user_id AND year_month = v_year_month;
  RETURN COALESCE(v_count, 0);
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION can_user_make_request(p_user_id TEXT)
RETURNS TABLE(allowed BOOLEAN, usage_count INTEGER, usage_limit INTEGER, remaining_requests INTEGER, reset_at TIMESTAMPTZ) AS $$
DECLARE v_tier TEXT; v_limit INTEGER; v_count INTEGER; v_reset TIMESTAMPTZ;
BEGIN
  SELECT tier INTO v_tier FROM public.users WHERE id = p_user_id;
  v_limit := CASE WHEN v_tier = 'premium' THEN 1000 ELSE 50 END;
  v_count := get_current_usage(p_user_id);
  v_reset := DATE_TRUNC('month', NOW() + INTERVAL '1 month');
  RETURN QUERY SELECT v_count < v_limit, v_count, v_limit, GREATEST(0, v_limit - v_count), v_reset;
END;
$$ LANGUAGE plpgsql;
```

**Script 5 - Create Triggers:**
```sql
CREATE OR REPLACE FUNCTION update_last_login() RETURNS TRIGGER AS $$
BEGIN NEW.last_login_at = NOW(); RETURN NEW; END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION update_updated_at() RETURNS TRIGGER AS $$
BEGIN NEW.updated_at = NOW(); RETURN NEW; END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_update_last_login ON public.users;
CREATE TRIGGER trigger_update_last_login BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION update_last_login();

DROP TRIGGER IF EXISTS trigger_usage_updated_at ON public.usage;
CREATE TRIGGER trigger_usage_updated_at BEFORE UPDATE ON public.usage FOR EACH ROW EXECUTE FUNCTION update_updated_at();
```

### 2. Get Supabase Credentials

Go to: https://supabase.com/dashboard/project/kbnlpvatdjysxtjvxdft/settings/api

Copy:
- **Project URL** (already found: `https://kbnlpvatdjysxtjvxdft.supabase.co`)
- **service_role key** (NOT the anon key!)

### 3. Set Up Local Environment

Create `backend/.env` file:
```bash
cp backend/.env.example backend/.env
```

Then edit `backend/.env` and add your Supabase credentials:
```env
SUPABASE_URL=https://kbnlpvatdjysxtjvxdft.supabase.co
SUPABASE_SERVICE_ROLE_KEY=your-service-role-key-here
```

### 4. Configure Vercel Environment Variables

Add the Supabase environment variables to Vercel:

```bash
cd backend
vercel env add SUPABASE_URL production
# Paste: https://kbnlpvatdjysxtjvxdft.supabase.co

vercel env add SUPABASE_SERVICE_ROLE_KEY production
# Paste: your-service-role-key
```

### 5. Test Locally

```bash
cd backend
npm run dev
```

Then test the auth endpoint:
```bash
curl -X POST http://localhost:3000/api/auth \
  -H "Content-Type: application/json" \
  -d '{"identityToken":"test-token"}'
```

### 6. Deploy to Vercel

```bash
cd backend
vercel --prod
```

## What You Get

### Persistent Data Storage
- ✅ Users stored in PostgreSQL (no more data loss on restart)
- ✅ Usage tracking per month
- ✅ Detailed usage history for analytics
- ✅ Ready for multi-auth (Apple, Google, Email)

### New Database Features
- **users table**: Stores user accounts, tiers, and subscription info
- **usage table**: Monthly usage counts (auto-resets)
- **usage_history table**: Detailed logs with IP, device, tokens used
- **Database functions**: Optimized queries with PostgreSQL stored procedures
- **Triggers**: Auto-update timestamps on changes

### API Improvements
- ✅ All endpoints now async with proper error handling
- ✅ Usage logging on every API call
- ✅ Better error messages with usage limit info
- ✅ Ready for Phase 4 (RevenueCat subscriptions)

## Verify Database Setup

After running the SQL scripts, verify in Supabase Dashboard:

1. Go to **Table Editor**: Should see 3 tables (users, usage, usage_history)
2. Go to **Database** → **Functions**: Should see 3 functions
3. Test by making an API call and checking the tables populate

## Next Steps (Phase 4 - Monetization)

Once Supabase is working, we can implement:

1. **RevenueCat Integration**
   - Set up products in App Store Connect
   - Create webhook endpoint for subscription events
   - Auto-upgrade users to premium tier

2. **Additional Features**
   - Usage analytics dashboard
   - Email notifications for usage limits
   - Admin panel for user management

## Troubleshooting

**Database Connection Errors:**
- Verify `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are set correctly
- Check that you're using the **service_role** key, not anon key
- Ensure database tables are created (check Table Editor)

**Function Not Found Errors:**
- Re-run Script 4 (database functions)
- Check SQL Editor for any errors

**Permission Errors:**
- Ensure you're using the service_role key (has full access)
- Check RLS policies are not blocking server-side requests

## Files Modified

```
backend/
├── lib/
│   ├── auth.ts (updated - now uses Supabase)
│   └── supabase.ts (NEW - Supabase client & functions)
├── api/
│   ├── auth.ts (updated - async)
│   ├── generate-reply.ts (updated - usage logging)
│   └── user-stats.ts (updated - async)
├── .env.example (updated - added Supabase)
├── vercel.json (updated - added env vars)
└── package.json (updated - added @supabase/supabase-js)
```

---

**Status:** Phase 2 code complete ✅ | Database setup required 🔧 | Ready for deployment 🚀
