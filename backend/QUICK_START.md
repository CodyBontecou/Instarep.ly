# Credit System - Quick Start Guide

## 🚀 Quick Deploy (5 Steps)

### 1. Run Database Migration
```bash
# Option A: Using Supabase SQL Editor
# Copy the contents of migrations/credit_system.sql
# Paste into Supabase SQL Editor and run

# Option B: Using psql
psql -h <supabase-host> -U postgres -d postgres -f migrations/credit_system.sql
```

### 2. Set Environment Variables in Vercel
```bash
APPLE_SHARED_SECRET=<get-from-app-store-connect>
APPLE_BUNDLE_ID=ly.instarep.InstaReply
CRON_SECRET=<generate-random-string>
```

Get Apple Shared Secret:
- App Store Connect → My Apps → Your App → App Information → App-Specific Shared Secret

Generate CRON_SECRET:
```bash
openssl rand -base64 32
```

### 3. Deploy to Vercel
```bash
cd backend
vercel --prod
```

### 4. Configure App Store Connect Products
Create two **Consumable** products:
- `credits_50` → $0.99 USD
- `credits_1000` → $9.99 USD

### 5. Test
```bash
# Test user stats
curl https://your-api.vercel.app/api/user-stats \
  -H "Authorization: Bearer <token>"

# Expected: {"creditBalance": 0, "dailyFreeUsed": 0, "dailyFreeLimit": 10, ...}
```

## 📋 API Quick Reference

### GET /api/user-stats
```bash
curl -H "Authorization: Bearer <token>" \
  https://your-api.vercel.app/api/user-stats
```
Response:
```json
{
  "creditBalance": 1000,
  "dailyFreeUsed": 5,
  "dailyFreeLimit": 10,
  "dailyResetAt": 1704153600000,
  "totalUsedToday": 8
}
```

### POST /api/credit-purchase
```bash
curl -X POST \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{
    "userId": "<user-id>",
    "receipt": "<base64-receipt>",
    "transactionId": "<apple-transaction-id>",
    "productId": "credits_50",
    "creditAmount": 50
  }' \
  https://your-api.vercel.app/api/credit-purchase
```
Response:
```json
{
  "success": true,
  "creditBalance": 50,
  "transactionId": "<transaction-id>",
  "alreadyProcessed": false
}
```

### POST /api/generate-reply
```bash
curl -X POST \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{
    "comment": "Great post!",
    "deviceId": "test-device",
    "settings": {"preset": "Friendly & Quick", "includeEmojis": true}
  }' \
  https://your-api.vercel.app/api/generate-reply
```
Response:
```json
{
  "reply": "Thanks so much! 😊",
  "usage": {"promptTokens": 50, "completionTokens": 10, "totalTokens": 60},
  "creditBalance": 999,
  "dailyFreeRemaining": 9,
  "dailyResetAt": 1704153600000
}
```

Insufficient credits (429):
```json
{
  "error": "insufficient_credits",
  "message": "You have 0 credits remaining...",
  "creditBalance": 0,
  "dailyFreeRemaining": 0,
  "dailyResetAt": 1704153600000
}
```

## 🔍 Monitoring

### Check Credit Transactions
```sql
SELECT * FROM credit_transactions
ORDER BY created_at DESC
LIMIT 10;
```

### Check Daily Resets
```sql
SELECT id, daily_free_used, daily_reset_at
FROM users
WHERE daily_reset_at <= NOW()
  AND daily_free_used > 0;
```

### Check Duplicate Transactions
```sql
SELECT transaction_id, COUNT(*)
FROM credit_transactions
GROUP BY transaction_id
HAVING COUNT(*) > 1;
```

## 🐛 Troubleshooting

### Issue: Receipt validation fails
**Solution**: Check `APPLE_SHARED_SECRET` is set correctly

### Issue: Cron not running
**Solution**:
1. Verify `CRON_SECRET` is set in Vercel
2. Check Vercel Cron is enabled (requires Pro plan)
3. Manually trigger: `POST /api/cron/reset-daily-credits` with `Authorization: Bearer <CRON_SECRET>`

### Issue: Duplicate credit grants
**Solution**: Transaction IDs are checked for uniqueness - this should not happen. Check database logs.

### Issue: Daily credits not resetting
**Solution**:
```sql
-- Manually run reset
SELECT reset_daily_credits();

-- Check cron logs in Vercel dashboard
```

## 📚 Full Documentation

- `BACKEND_API_CHANGES.md` - Original specification
- `IMPLEMENTATION_SUMMARY.md` - Complete implementation details
- `CREDIT_SYSTEM_DEPLOYMENT.md` - Detailed deployment guide
- `migrations/credit_system.sql` - Database schema with comments

## 🔐 Security Checklist

- [x] APPLE_SHARED_SECRET set
- [x] CRON_SECRET set and strong (32+ characters)
- [x] JWT verification on all endpoints
- [x] Receipt validation server-side
- [x] Rate limiting active
- [x] Transaction idempotency implemented
- [x] Database transactions for credit deduction

## ⚙️ Credit System Rules

**Free Credits:**
- 10 credits per day
- Resets at midnight UTC
- Used first before paid credits

**Paid Credits:**
- Never expire
- Accumulate across purchases
- Used after daily free credits

**Products:**
- `credits_50`: $0.99 → 50 credits
- `credits_1000`: $9.99 → 1000 credits

**Credit Usage:**
- 1 credit = 1 AI-generated reply
- Deduction happens after successful generation
- Cannot generate if 0 total credits available
