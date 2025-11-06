# Credit System Deployment Guide

This guide outlines the steps to deploy the credit-based system to production.

## Overview

The backend has been updated to support a credit-based system:
- **Free users**: 10 credits per day (resets at midnight UTC)
- **Paid credits**: Purchase credits that never expire (50 or 1000 credits)

## Files Changed

### New Files
- `migrations/credit_system.sql` - Database migration script
- `lib/credit-system.ts` - Credit management logic
- `api/credit-purchase.ts` - New endpoint for processing credit purchases
- `CREDIT_SYSTEM_DEPLOYMENT.md` - This deployment guide

### Modified Files
- `api/user-stats.ts` - Now returns credit-based statistics
- `api/generate-reply.ts` - Uses credit deduction instead of subscription checks
- `lib/supabase.ts` - Added credit fields to User interface
- `lib/subscription-tiers.ts` - Marked as deprecated, kept for backward compatibility

### Removed Files
- `api/apple-receipt.ts` - Replaced by `api/credit-purchase.ts`
- `api/sync-subscription.ts` - No longer needed

## Deployment Steps

### 1. Database Migration

Run the SQL migration to create the credit system tables and functions:

```bash
# Connect to your Supabase database
psql -h <your-supabase-host> -U postgres -d postgres

# Run the migration
\i backend/migrations/credit_system.sql
```

Or use Supabase CLI:

```bash
supabase db push
```

### 2. Verify Database Schema

After running the migration, verify the changes:

```sql
-- Check new columns in users table
SELECT column_name, data_type, column_default
FROM information_schema.columns
WHERE table_name = 'users'
  AND column_name IN ('credit_balance', 'daily_free_used', 'daily_reset_at', 'total_used_today');

-- Check credit_transactions table exists
SELECT * FROM credit_transactions LIMIT 1;

-- Test the new functions
SELECT * FROM check_user_credits('<test-user-id>');
```

### 3. Environment Variables

Ensure these environment variables are set in your Vercel project:

```bash
# Existing variables
SUPABASE_URL=<your-supabase-url>
SUPABASE_SERVICE_ROLE_KEY=<your-service-role-key>
OPENAI_API_KEY=<your-openai-key>

# Required for credit purchases
APPLE_SHARED_SECRET=<your-apple-shared-secret>
APPLE_BUNDLE_ID=ly.instarep.InstaReply
```

Get your Apple Shared Secret from:
1. Go to [App Store Connect](https://appstoreconnect.apple.com)
2. My Apps → Your App → App Information
3. App-Specific Shared Secret → Generate/View

### 4. Deploy Backend to Vercel

```bash
cd backend
vercel --prod
```

### 5. Configure App Store Connect

Create the consumable products in App Store Connect:

1. Go to [App Store Connect](https://appstoreconnect.apple.com)
2. My Apps → Your App → In-App Purchases
3. Create **Consumable** products:
   - **Product ID**: `credits_50`
     - **Price**: $0.99 USD
     - **Display Name**: 50 Credits
   - **Product ID**: `credits_1000`
     - **Price**: $9.99 USD
     - **Display Name**: 1000 Credits

### 6. Set Up Daily Reset Cron Job

The daily free credits reset at midnight UTC. You have two options:

#### Option A: Vercel Cron (Recommended)

Create `api/cron/reset-daily-credits.ts`:

```typescript
import { VercelRequest, VercelResponse } from '@vercel/node';
import { resetDailyCredits } from '../../lib/credit-system';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Verify the request is from Vercel Cron
  const authHeader = req.headers.authorization;
  if (authHeader !== `Bearer ${process.env.CRON_SECRET}`) {
    return res.status(401).json({ error: 'Unauthorized' });
  }

  try {
    await resetDailyCredits();
    return res.status(200).json({ success: true });
  } catch (error) {
    console.error('Daily reset error:', error);
    return res.status(500).json({ error: 'Reset failed' });
  }
}
```

Add to `vercel.json`:

```json
{
  "crons": [
    {
      "path": "/api/cron/reset-daily-credits",
      "schedule": "0 0 * * *"
    }
  ]
}
```

#### Option B: External Cron Service

Use a service like [cron-job.org](https://cron-job.org) to call:

```
POST https://your-api.vercel.app/api/cron/reset-daily-credits
Authorization: Bearer <CRON_SECRET>
```

Schedule: Daily at 00:00 UTC

### 7. Testing

#### Test Credit Purchase (Sandbox)

```bash
curl -X POST https://your-api.vercel.app/api/credit-purchase \
  -H "Authorization: Bearer <user-jwt-token>" \
  -H "Content-Type: application/json" \
  -d '{
    "userId": "<user-id>",
    "receipt": "<base64-receipt-data>",
    "transactionId": "<apple-transaction-id>",
    "productId": "credits_50",
    "creditAmount": 50
  }'
```

Expected response:
```json
{
  "success": true,
  "creditBalance": 50,
  "transactionId": "<transaction-id>",
  "alreadyProcessed": false
}
```

#### Test User Stats

```bash
curl https://your-api.vercel.app/api/user-stats \
  -H "Authorization: Bearer <user-jwt-token>"
```

Expected response:
```json
{
  "creditBalance": 50,
  "dailyFreeUsed": 0,
  "dailyFreeLimit": 10,
  "dailyResetAt": 1704153600000,
  "totalUsedToday": 0
}
```

#### Test Generate Reply with Credits

```bash
curl -X POST https://your-api.vercel.app/api/generate-reply \
  -H "Authorization: Bearer <user-jwt-token>" \
  -H "Content-Type: application/json" \
  -d '{
    "comment": "Great post!",
    "deviceId": "test-device",
    "settings": {
      "preset": "Friendly & Quick",
      "includeEmojis": true,
      "maxLength": 280
    }
  }'
```

Expected response:
```json
{
  "reply": "Thanks so much! 😊",
  "usage": {
    "promptTokens": 50,
    "completionTokens": 10,
    "totalTokens": 60
  },
  "creditBalance": 49,
  "dailyFreeRemaining": 10,
  "dailyResetAt": 1704153600000
}
```

#### Test Insufficient Credits

After using all free and paid credits:

```json
{
  "error": "insufficient_credits",
  "message": "You have 0 credits remaining. Free credits reset at midnight UTC or purchase more credits.",
  "creditBalance": 0,
  "dailyFreeRemaining": 0,
  "dailyResetAt": 1704153600000
}
```

### 8. Monitoring

Monitor these aspects after deployment:

1. **Credit Transactions**: Check for duplicate transactions
   ```sql
   SELECT transaction_id, COUNT(*)
   FROM credit_transactions
   GROUP BY transaction_id
   HAVING COUNT(*) > 1;
   ```

2. **Daily Reset**: Verify daily resets are working
   ```sql
   SELECT COUNT(*)
   FROM users
   WHERE daily_reset_at <= NOW() AND daily_free_used > 0;
   ```

3. **Usage Patterns**: Monitor credit usage
   ```sql
   SELECT
     DATE(created_at) as date,
     COUNT(*) as purchases,
     SUM(credit_amount) as total_credits
   FROM credit_transactions
   GROUP BY DATE(created_at)
   ORDER BY date DESC;
   ```

## Rollback Plan

If you need to rollback:

1. **Revert API endpoints**: Deploy previous version from git
   ```bash
   git checkout <previous-commit>
   cd backend && vercel --prod
   ```

2. **Keep database changes**: The migration adds columns but doesn't remove old ones, so legacy endpoints can still function

3. **Restore deleted endpoints**:
   ```bash
   git checkout <previous-commit> -- backend/api/apple-receipt.ts
   git checkout <previous-commit> -- backend/api/sync-subscription.ts
   cd backend && vercel --prod
   ```

## Post-Deployment

1. **Update iOS app** to use the new credit system
2. **Monitor error logs** in Vercel dashboard
3. **Check Supabase logs** for database errors
4. **Test with real App Store purchases** (not just sandbox)
5. **Update user-facing documentation** about the new credit system

## Support

If you encounter issues:

1. Check Vercel function logs
2. Check Supabase database logs
3. Verify environment variables are set correctly
4. Test with sandbox receipts first
5. Check Apple transaction IDs for idempotency

## Security Notes

- ✅ Receipt validation happens server-side
- ✅ Idempotency prevents duplicate credits
- ✅ Database transactions prevent race conditions
- ✅ JWT verification on all endpoints
- ✅ Rate limiting on generate-reply endpoint
- ✅ Transaction audit trail in credit_transactions table
