# Credit System Implementation Summary

## Overview
Successfully migrated from subscription-based model to credit-based monetization system.

### Old System ❌
- Free: 30 AI replies per month
- Premium: 1000 AI replies per month (via subscription)
- Monthly reset

### New System ✅
- Free: 10 credits per day (resets midnight UTC)
- Paid: Buy credits that never expire ($1/50 credits, $10/1000 credits)
- Credits accumulate with multiple purchases

---

## iOS Client Changes

### 1. StoreKitService.swift (`InstaReply/Shared/StoreKitService.swift`)

**Major Changes**:
- ✅ Replaced subscription tracking with `@Published var creditBalance: Int`
- ✅ Changed product IDs from `premium_monthly`/`premium_yearly` to `credits_50`/`credits_1000`
- ✅ Implemented consumable purchase handling
- ✅ Added `getCreditAmount()` method to map product IDs to credit amounts
- ✅ Updated `purchase()` to add credits to balance
- ✅ Modified `notifyBackendOfPurchase()` to call new `/api/credit-purchase` endpoint
- ✅ Replaced `refreshSubscriptionStatus()` with `processUnfinishedTransactions()`
- ✅ Added `resetCreditBalance()` method for sign-out

**Removed**:
- `isSubscribed: Bool`
- `subscriptionTier: SubscriptionTier`
- `expirationDate: Date?`
- `showManageSubscriptions()` method

**Added**:
- `creditBalance: Int`
- `isLoadingProducts: Bool`
- `productLoadError: String?`
- `CreditPack` struct
- `CreditPurchaseError` enum
- Product extension with `creditAmount`, `creditDisplayName`, `valueText`

### 2. Models.swift (`InstaReply/Shared/Models.swift`)

**UserUsageStats struct** - Completely redesigned:
```swift
// OLD
struct UserUsageStats {
    let usageCount: Int
    let usageLimit: Int
    let remainingRequests: Int
    let resetAt: Int
    let tier: String
}

// NEW
struct UserUsageStats {
    let creditBalance: Int // Purchased credits
    let dailyFreeUsed: Int // Used from today's 10 free
    let dailyFreeLimit: Int // Always 10
    let dailyResetAt: Int // Next midnight UTC
    let totalUsedToday: Int // Total used today

    var totalCreditsAvailable: Int // Computed
    var dailyFreeRemaining: Int // Computed
}
```

**ReplySettings struct** - Updated:
- Changed `getMaxLength(for tier: String)` → `getMaxLength(hasPurchasedCredits: Bool)`
- Changed `canUseCustomPrompt(for tier: String)` → `canUseCustomPrompt(hasPurchasedCredits: Bool)`

### 3. PaywallView.swift (`InstaReply/InstaReply/PaywallView.swift`)

**Complete Rewrite**:
- ✅ Changed header from "Upgrade to Premium" → "Buy Credits"
- ✅ Updated features to highlight credit benefits
- ✅ Replaced subscription product cards with `CreditPackCard`
- ✅ Changed button from "Start Premium" → "Buy Credits"
- ✅ Updated callback from `onSubscribed` → `onPurchased`
- ✅ Added "Free users get 10 credits daily" info text
- ✅ Removed subscription-specific UI elements

**New CreditPackCard Component**:
- Shows credit amount (50 or 1000)
- Displays price and cost per credit
- "BEST VALUE" badge for 1000 credit pack

### 4. ContentView.swift (`InstaReply/InstaReply/ContentView.swift`)

**StatisticsCard Updates**:
- ✅ Replaced monthly usage display with unified credit count
- ✅ Shows breakdown: "Purchased: X" and "Free Today: X/10"
- ✅ Changed "Upgrade to Premium" → "Buy Credits"
- ✅ Added "Never expires" badge for purchased credits
- ✅ Updated reset date to show daily reset time
- ✅ Changed crown icon logic: show only if `creditBalance == 0`
- ✅ Updated `onChange` handler from `isSubscribed` → `creditBalance`
- ✅ Updated PaywallView callback from `onSubscribed` → `onPurchased`

### 5. AuthService.swift (`InstaReply/Shared/AuthService.swift`)

**Sign Out Method**:
- ✅ Changed `StoreKitService.shared.resetSubscriptionStatus()` → `resetCreditBalance()`
- ✅ Updated comment to reference credits instead of subscription

---

## Backend Changes Required

### New Endpoints

#### 1. `POST /api/credit-purchase`
Replace the old `/api/apple-receipt` endpoint.

**Purpose**: Process credit purchases from Apple

**Request**:
```json
{
  "userId": "string",
  "receipt": "base64-string",
  "transactionId": "string",
  "productId": "credits_50" | "credits_1000",
  "creditAmount": 50 | 1000
}
```

**Response**:
```json
{
  "success": true,
  "creditBalance": 1050,
  "transactionId": "string"
}
```

**Implementation Notes**:
- Verify Apple receipt server-side
- Check for duplicate `transactionId` (idempotency)
- Add credits to user's `credit_balance`
- Log transaction in `credit_transactions` table

#### 2. `GET /api/user-stats` (MODIFIED)
**New Response Format**:
```json
{
  "creditBalance": 1000,
  "dailyFreeUsed": 5,
  "dailyFreeLimit": 10,
  "dailyResetAt": 1704153600000,
  "totalUsedToday": 8
}
```

#### 3. `POST /api/generate-reply` (MODIFIED)
**Credit Deduction Logic**:
1. Check if daily reset needed (if `now >= dailyResetAt`)
2. Reset `dailyFreeUsed = 0` if needed
3. Calculate available: `(dailyFreeLimit - dailyFreeUsed) + creditBalance`
4. If insufficient: return 429 with error details
5. Deduct from free first, then purchased
6. Update `dailyFreeUsed` or `creditBalance`

**New 429 Response**:
```json
{
  "error": "insufficient_credits",
  "message": "You have 0 credits remaining...",
  "creditBalance": 0,
  "dailyFreeRemaining": 0,
  "dailyResetAt": 1704153600000
}
```

### Database Changes

**User Table**:
```sql
-- REMOVE
subscription_tier VARCHAR
subscription_expires_at TIMESTAMP
usage_count INT
usage_limit INT
reset_at TIMESTAMP

-- ADD
credit_balance INT DEFAULT 0
daily_free_used INT DEFAULT 0
daily_reset_at TIMESTAMP DEFAULT (next midnight UTC)
total_used_today INT DEFAULT 0
```

**New Table**:
```sql
CREATE TABLE credit_transactions (
  id UUID PRIMARY KEY,
  user_id UUID REFERENCES users(id),
  transaction_id VARCHAR UNIQUE,
  product_id VARCHAR,
  credit_amount INT,
  receipt_data TEXT,
  created_at TIMESTAMP DEFAULT NOW(),
  processed BOOLEAN DEFAULT TRUE
);
```

### Daily Reset Cron Job
```javascript
// Run at 00:00 UTC daily
cron.schedule('0 0 * * *', async () => {
  await db.query(`
    UPDATE users
    SET daily_free_used = 0,
        daily_reset_at = (CURRENT_DATE + INTERVAL '1 day')::timestamp
    WHERE daily_reset_at <= NOW()
  `);
});
```

---

## App Store Connect Configuration

### Product Setup
Create these as **Consumable** (not subscription) products:

| Product ID | Type | Price | Credits |
|---|---|---|---|
| `credits_50` | Consumable | $0.99 | 50 |
| `credits_1000` | Consumable | $9.99 | 1000 |

### Steps:
1. Go to App Store Connect → Your App → In-App Purchases
2. Click "+" to create new product
3. Select "Consumable"
4. Set Product ID (must match exactly: `credits_50` or `credits_1000`)
5. Set pricing tier
6. Add localization (name, description)
7. Upload screenshot (required for review)
8. Submit for review

---

## Testing Checklist

### iOS Client
- [ ] Products load correctly in PaywallView
- [ ] Can select credit pack
- [ ] Purchase flow completes successfully
- [ ] Credit balance updates after purchase
- [ ] Multiple purchases accumulate credits
- [ ] Restore purchases works
- [ ] Statistics card shows correct credit breakdown
- [ ] "Buy Credits" button opens PaywallView
- [ ] Sign out resets credit balance

### Backend API
- [ ] `/api/credit-purchase` verifies receipts
- [ ] Idempotency works (duplicate transactions rejected)
- [ ] Credits added to user's balance
- [ ] `/api/user-stats` returns new format
- [ ] Daily reset happens at midnight UTC
- [ ] Credit deduction uses free credits first
- [ ] 429 error when insufficient credits
- [ ] Transaction logging works

### Integration
- [ ] Purchase credits → Stats update
- [ ] Use free credits → Deducted correctly
- [ ] Use purchased credits → Deducted correctly
- [ ] Daily reset → Free credits restored
- [ ] Insufficient credits → Proper error message
- [ ] Multiple users → Isolated credit balances

---

## Migration Steps

### Phase 1: Backend (Deploy First)
1. Create `credit_transactions` table
2. Add new credit fields to `users` table
3. Deploy new `/api/credit-purchase` endpoint
4. Update `/api/user-stats` response format
5. Update `/api/generate-reply` credit logic
6. Set up daily reset cron job
7. Test thoroughly in staging

### Phase 2: App Store Connect
1. Create consumable products (`credits_50`, `credits_1000`)
2. Submit for review
3. Wait for approval

### Phase 3: iOS App (Deploy After Backend)
1. Build app with credit system changes
2. Test with sandbox receipts
3. Submit app update to App Store
4. Wait for approval

### Phase 4: Cleanup (After Both Live)
1. Remove old subscription product references from App Store Connect
2. Drop old database columns (after confirming no issues)
3. Delete old API endpoints

---

## Files Modified

### iOS App
1. ✅ `InstaReply/Shared/StoreKitService.swift` - Major rewrite
2. ✅ `InstaReply/Shared/Models.swift` - Updated UserUsageStats
3. ✅ `InstaReply/InstaReply/PaywallView.swift` - Complete rewrite
4. ✅ `InstaReply/InstaReply/ContentView.swift` - Updated StatisticsCard
5. ✅ `InstaReply/Shared/AuthService.swift` - Updated signOut

### Documentation Created
1. ✅ `BACKEND_API_CHANGES.md` - Backend API specs
2. ✅ `CREDIT_SYSTEM_IMPLEMENTATION.md` - This file

---

## Backward Compatibility

**Breaking Changes**:
- Old `/api/user-stats` response format incompatible
- App requires backend update to function
- Must deploy backend BEFORE deploying iOS app

**Migration Safety**:
- Since you have no users yet, no data migration needed
- Can safely drop old database columns
- No need for dual support period

---

## Support & Troubleshooting

### Common Issues

**"Products not loading"**
- Check product IDs match exactly in code and App Store Connect
- Ensure products are approved in App Store Connect
- Check Xcode capabilities: In-App Purchase enabled

**"Purchase fails"**
- Verify sandbox account in Settings → App Store
- Check receipt validation on backend
- Review transaction logs

**"Credits not added"**
- Check backend logs for `/api/credit-purchase` errors
- Verify receipt verification succeeded
- Check `credit_transactions` table for duplicate transaction_id

**"Daily credits not resetting"**
- Verify cron job is running
- Check server timezone is UTC
- Review `daily_reset_at` timestamp logic

---

## Next Steps

1. **Backend Development**: Implement API changes (see `BACKEND_API_CHANGES.md`)
2. **Testing**: Thoroughly test with sandbox environment
3. **App Store Setup**: Create consumable products
4. **Deployment**: Backend first, then iOS app
5. **Monitoring**: Watch for errors in first week after launch

---

## Contact

For questions or issues, refer to:
- Backend API docs: `BACKEND_API_CHANGES.md`
- StoreKit 2 docs: https://developer.apple.com/storekit/
- Apple receipt validation: https://developer.apple.com/documentation/appstorereceipts
