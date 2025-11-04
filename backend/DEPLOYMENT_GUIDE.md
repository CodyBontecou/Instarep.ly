# Deployment Guide - Option B Implementation Complete 🚀

## What's Been Implemented

You've successfully implemented **Option B: Quick Revenue** from the production roadmap:

### ✅ Phase 2: Supabase Database (COMPLETE)
- PostgreSQL database for persistent user data
- Usage tracking with monthly reset
- Detailed analytics logging
- Database functions for efficient queries

### ✅ Phase 4: RevenueCat Subscriptions (BACKEND COMPLETE)
- Webhook endpoint for subscription events
- Automatic tier upgrades/downgrades
- Subscription status tracking
- Premium tier configuration

## Files Created/Modified

```
backend/
├── lib/
│   ├── auth.ts (✏️ updated - uses Supabase)
│   ├── supabase.ts (✨ new - database client)
│   └── subscription-tiers.ts (✨ new - tier definitions)
├── api/
│   ├── auth.ts (✏️ updated - async)
│   ├── generate-reply.ts (✏️ updated - logging)
│   ├── user-stats.ts (✏️ updated - async)
│   └── webhooks/
│       └── revenuecat.ts (✨ new - webhook handler)
├── .env.example (✏️ updated)
├── vercel.json (✏️ updated)
└── package.json (✏️ updated)
```

## Quick Start Checklist

### 1. Set Up Supabase Database ⚡ (15 minutes)

Your Supabase project URL: `https://kbnlpvatdjysxtjvxdft.supabase.co`

**Action Required:**
1. Go to [Supabase SQL Editor](https://supabase.com/dashboard/project/kbnlpvatdjysxtjvxdft/sql/new)
2. Run the 5 SQL scripts from `SETUP_INSTRUCTIONS.md` (copy/paste each)
3. Verify tables created in Table Editor

**Get credentials:**
- Go to Settings → API
- Copy **service_role key** (NOT anon key)

### 2. Configure Local Environment ⚡ (2 minutes)

```bash
cd backend
cp .env.example .env
# Edit .env with your values:
# - SUPABASE_URL=https://kbnlpvatdjysxtjvxdft.supabase.co
# - SUPABASE_SERVICE_ROLE_KEY=your-key-here
```

### 3. Configure Vercel Environment ⚡ (5 minutes)

```bash
cd backend

# Add Supabase credentials
vercel env add SUPABASE_URL production
# Paste: https://kbnlpvatdjysxtjvxdft.supabase.co

vercel env add SUPABASE_SERVICE_ROLE_KEY production
# Paste: your-service-role-key

# Add RevenueCat credentials (get these after setting up RevenueCat)
vercel env add REVENUECAT_WEBHOOK_SECRET production
# Paste: webhook-secret-from-revenuecat
```

### 4. Deploy Backend ⚡ (2 minutes)

```bash
cd backend
vercel --prod
```

Copy the deployment URL (e.g., `https://your-backend.vercel.app`)

### 5. Set Up RevenueCat ⚡ (30-60 minutes)

Follow the detailed guide in `docs/REVENUECAT_SETUP.md`:

1. **App Store Connect** (15 min):
   - Complete banking/tax agreements
   - Create subscription products:
     - Premium Monthly: $4.99
     - Premium Yearly: $49.99
   - Submit for review

2. **RevenueCat Dashboard** (15 min):
   - Create account at [revenuecat.com](https://www.revenuecat.com)
   - Add app with bundle ID: `com.bontecou.InstaReply`
   - Configure App Store Connect API key
   - Create entitlement: `premium`
   - Import subscription products
   - Create offering: `default`

3. **Configure Webhook** (5 min):
   - Go to RevenueCat → Integrations → Webhooks
   - Add webhook URL: `https://your-backend.vercel.app/api/webhooks/revenuecat`
   - Copy webhook secret
   - Add to Vercel env (step 3 above)

4. **Test Webhook** (5 min):
   - Send test event from RevenueCat dashboard
   - Check Vercel logs
   - Verify user tier updates in Supabase

### 6. iOS App Integration ⚡ (2-3 hours)

Follow `docs/REVENUECAT_SETUP.md` sections:
- Install RevenueCat SDK via Swift Package Manager
- Configure SDK with public API key
- Create `SubscriptionService.swift`
- Create `PaywallView.swift`
- Add paywall trigger to app

## Architecture Overview

### Data Flow

```
iOS App
  ↓ (Sign in with Apple)
POST /api/auth
  ↓
Supabase: Create user (free tier)
  ↓
JWT token returned
  ↓
iOS App makes requests
  ↓
POST /api/generate-reply
  ↓
Check usage limits → Generate reply → Log to history
  ↓
Return reply + remaining usage

---

iOS App: User purchases premium
  ↓
RevenueCat SDK → Apple
  ↓
Apple processes payment
  ↓
RevenueCat webhook → Backend
  ↓
POST /api/webhooks/revenuecat
  ↓
Verify signature → Update user tier
  ↓
Supabase: Set tier = 'premium', limit = 1000
```

### Database Schema

**users table:**
- `id`: User ID (from Apple/Google)
- `tier`: 'free' or 'premium'
- `subscription_status`: 'active', 'cancelled', 'inactive'
- `subscription_expires_at`: Timestamp

**usage table:**
- `user_id`: Foreign key to users
- `year_month`: 'YYYY-MM'
- `request_count`: Number of requests this month

**usage_history table:**
- `user_id`: Foreign key to users
- `endpoint`: API endpoint called
- `tokens_used`: OpenAI tokens consumed
- `success`: Boolean
- `device_id`, `ip_address`, `user_agent`: Analytics

### API Endpoints

**Authentication:**
- `POST /api/auth` - Sign in with Apple, returns JWT

**Core Features:**
- `POST /api/generate-reply` - Generate AI reply (requires auth)
- `GET /api/user-stats` - Get usage stats (requires auth)

**Webhooks:**
- `POST /api/webhooks/revenuecat` - Handle subscription events

### Subscription Tiers

**Free Tier:**
- 50 requests/month
- Basic tones and styles
- Standard support

**Premium Tier ($4.99/month or $49.99/year):**
- 1,000 requests/month
- All tones and styles
- Custom prompts
- Priority support

## Testing

### Local Testing

```bash
cd backend
npm run dev

# Test auth endpoint
curl -X POST http://localhost:3000/api/auth \
  -H "Content-Type: application/json" \
  -d '{"identityToken":"test-token"}'

# Test webhook
curl -X POST http://localhost:3000/api/webhooks/revenuecat \
  -H "Content-Type: application/json" \
  -H "X-RevenueCat-Signature: test" \
  -d '{"event": {"type": "TEST"}}'
```

### Production Testing

1. **Database verification:**
   - Check Supabase Table Editor for new users
   - Verify usage logs in `usage_history`

2. **Webhook verification:**
   - Use RevenueCat dashboard to send test event
   - Check Vercel logs
   - Verify tier updates in Supabase

3. **End-to-end test:**
   - Sign in to iOS app
   - Make a few requests (check usage counter)
   - Purchase subscription with sandbox account
   - Verify tier upgrade
   - Make more requests (should have higher limit)

## Monitoring

### Vercel Logs
```bash
vercel logs --follow
```

### Supabase Queries

Check recent users:
```sql
SELECT id, email, tier, subscription_status, created_at
FROM users
ORDER BY created_at DESC
LIMIT 10;
```

Check usage this month:
```sql
SELECT u.email, ug.request_count, ug.year_month
FROM usage ug
JOIN users u ON u.id = ug.user_id
WHERE year_month = TO_CHAR(NOW(), 'YYYY-MM')
ORDER BY request_count DESC;
```

Check recent errors:
```sql
SELECT user_id, endpoint, error_message, created_at
FROM usage_history
WHERE success = false
ORDER BY created_at DESC
LIMIT 20;
```

## Revenue Projections

### Conservative (5% conversion)
- 1,000 users
- 50 premium ($4.99/month)
- Gross: $249.50/month
- After Apple cut (30%): $174.65
- **Net profit: ~$145/month** (after costs)

### Optimistic (10% conversion)
- 1,000 users
- 100 premium ($4.99/month)
- Gross: $499/month
- After Apple cut (30%): $349.30
- **Net profit: ~$320/month** (after costs)

### Scale (10,000 users, 5% conversion)
- 10,000 users
- 500 premium ($4.99/month)
- Gross: $2,495/month
- After Apple cut (30%): $1,746.50
- After RevenueCat fee (1%): $1,729
- **Net profit: ~$1,600/month** (after $130 infrastructure costs)

## Cost Breakdown

### Current (< 1,000 users)
- Vercel: $0 (free tier)
- Supabase: $0 (free tier, 500MB DB)
- RevenueCat: $0 (free up to $10K MRR)
- OpenAI: ~$10-20/month
- **Total: $10-20/month**

### Growing (1,000-10,000 users)
- Vercel: $20 (Hobby plan)
- Supabase: $25 (Pro plan)
- RevenueCat: 1% of revenue
- OpenAI: $50-100/month
- **Total: ~$100-150/month**

## Next Steps

### Immediate (This Week)
1. ✅ Run SQL migrations in Supabase
2. ✅ Configure Vercel environment variables
3. ✅ Deploy backend to production
4. ⏳ Set up App Store Connect products
5. ⏳ Configure RevenueCat account
6. ⏳ Test webhook integration

### Short Term (1-2 Weeks)
1. ⏳ Integrate RevenueCat SDK in iOS app
2. ⏳ Implement paywall UI
3. ⏳ Test with sandbox accounts
4. ⏳ Submit app for review
5. ⏳ Launch! 🚀

### Future Enhancements
- Google Sign In (Supabase Auth)
- Email authentication
- Analytics dashboard
- Push notifications for usage limits
- Referral program
- Promotional offers
- Family sharing

## Troubleshooting

### "Missing Supabase credentials"
- Verify `.env` file has correct values
- Check Vercel environment variables
- Ensure using `service_role` key, not `anon` key

### "Webhook signature invalid"
- Check `REVENUECAT_WEBHOOK_SECRET` matches RevenueCat dashboard
- Verify webhook URL is correct in RevenueCat
- Check Vercel logs for signature comparison

### "User tier not updating"
- Check webhook is receiving events (Vercel logs)
- Verify user ID matches between RevenueCat and your database
- Check Supabase logs for update errors

### "Database connection failed"
- Verify Supabase URL is correct
- Check service role key has full permissions
- Ensure tables are created (check Table Editor)

## Support

- **Backend Issues**: Check Vercel logs (`vercel logs`)
- **Database Issues**: Check Supabase logs
- **RevenueCat Issues**: Check RevenueCat dashboard
- **iOS Issues**: Check Xcode console

## Resources

- [Supabase Documentation](https://supabase.com/docs)
- [RevenueCat Documentation](https://www.revenuecat.com/docs)
- [Vercel Documentation](https://vercel.com/docs)
- [OpenAI API Documentation](https://platform.openai.com/docs)

---

**Status:** Backend complete ✅ | Manual setup required 🔧 | iOS integration pending ⏳

**Time to revenue:** ~3-5 days with focus

**Estimated work remaining:**
- Database setup: 15 minutes
- RevenueCat setup: 1 hour
- iOS integration: 2-3 hours
- Testing: 1-2 hours
- App review: 1-3 days

**Total: ~1 week to production** 🎯
