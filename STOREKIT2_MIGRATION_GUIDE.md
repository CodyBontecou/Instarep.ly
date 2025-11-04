# StoreKit2 Migration Guide

This guide walks you through completing the migration from RevenueCat to native StoreKit2.

## ✅ What's Been Implemented

The following code has been created/updated:

### iOS Changes
- ✅ **StoreKitService.swift** - New native StoreKit2 subscription service
- ✅ **PaywallView.swift** - Updated to use StoreKit2 products
- ✅ **AuthService.swift** - Removed RevenueCat calls, added StoreKit integration

### Backend Changes
- ✅ **apple-receipt-validator.ts** - Server-side receipt validation
- ✅ **apple-receipt.ts** - API endpoint for receipt validation
- ✅ **webhooks/apple-app-store.ts** - Apple Server Notifications V2 handler
- ✅ **subscription-tiers.ts** - Updated for Apple product IDs
- ✅ **.env.example** - Updated with Apple configuration

---

## ✅ Completed Configuration Steps

### 1. ✅ Product IDs Configured
Product IDs in `StoreKitService.swift` match App Store Connect:
- **Monthly:** `premium_monthly`
- **Yearly:** `premium_yearly`

### 2. ✅ App Store Connect Webhooks Configured
Server Notifications V2 URLs set:
- **Production:** `https://instareply-backend.vercel.app/api/webhooks/apple-app-store`
- **Sandbox:** `https://instareply-backend.vercel.app/api/webhooks/apple-app-store`

### 3. ✅ Vercel Environment Variables Set
`APPLE_SHARED_SECRET` configured for receipt validation

### 4. ✅ Supabase Schema Updated
Apple transaction tracking columns and `apple_notifications` table created

---

## 🚀 Remaining Steps to Complete Migration

### 5. Initialize StoreKit Service in App

Update your main App file to configure StoreKit on launch:

**File:** `InstaReply/InstaReply/InstaReplyApp.swift`

```swift
import SwiftUI

@main
struct InstaReplyApp: App {
    init() {
        // Configure StoreKit service
        Task {
            await StoreKitService.shared.configure()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

### 6. Remove RevenueCat Dependencies

#### Remove from Xcode Project
1. Open Xcode project
2. Go to: **Project Settings → Package Dependencies**
3. Remove: `https://github.com/RevenueCat/purchases-ios.git`

#### Delete RevenueCat Files
```bash
# Delete old subscription service
rm InstaReply/Shared/SubscriptionService.swift

# Delete RevenueCat documentation
rm REVENUECAT_SETUP.md
rm backend/docs/REVENUECAT_SETUP.md

# Delete RevenueCat webhook
rm backend/api/webhooks/revenuecat.ts
```

#### Update AppConfig (if applicable)
Remove any RevenueCat API key references from your app configuration.

### 7. Update All References to SubscriptionService

Search and replace throughout your codebase:

```bash
# Find all references
grep -r "SubscriptionService" InstaReply/

# Common replacements needed:
# SubscriptionService.shared → StoreKitService.shared
# .offerings → .products
# Package → Product
```

**Files that may need updates:**
- Any views showing subscription status
- Settings screens
- Debug panels
- Other views using subscription info

### 8. Test in Sandbox

#### Create Sandbox Test Accounts
1. Go to [App Store Connect](https://appstoreconnect.apple.com)
2. Navigate to: **Users and Access → Sandbox Testers**
3. Create test accounts for testing

#### Test Scenarios
- [ ] Fresh install → Purchase monthly subscription
- [ ] Fresh install → Purchase yearly subscription
- [ ] Restore purchases
- [ ] Cancel subscription (verify access continues until expiration)
- [ ] Subscription renewal
- [ ] Expired subscription → Downgrade to free
- [ ] Backend webhook receives events correctly

#### Debug Checklist
- [ ] StoreKit configuration logs show success
- [ ] Products load correctly in PaywallView
- [ ] Purchase flow completes without errors
- [ ] Backend receives and validates receipts
- [ ] Supabase `users` table updates correctly
- [ ] Webhooks process events correctly

### 9. Handle Existing RevenueCat Subscribers

**CRITICAL:** Don't leave existing subscribers stranded!

#### Option A: Keep RevenueCat Webhook Active (Recommended)
Keep the RevenueCat webhook running for 30 days to handle existing subscribers:

1. Don't delete `backend/api/webhooks/revenuecat.ts`
2. Keep `REVENUECAT_WEBHOOK_SECRET` in environment variables
3. Monitor RevenueCat dashboard for active subscribers
4. After 30 days, existing subscriptions will have expired or been migrated

#### Option B: Manual Migration
Export subscriber data from RevenueCat:

```bash
# Use RevenueCat REST API to fetch active subscribers
curl -X GET "https://api.revenuecat.com/v1/subscribers" \
  -H "Authorization: Bearer <revenuecat_api_key>"
```

Update Supabase manually for each active subscriber.

### 10. Deploy to Production

#### Deployment Checklist
- [ ] All environment variables configured in Vercel
- [ ] Supabase schema updated
- [ ] App Store Connect configured (shared secret, webhook URL)
- [ ] Product IDs match between iOS and App Store Connect
- [ ] Tested thoroughly in sandbox
- [ ] Existing subscribers migrated or RevenueCat webhook still active

#### Deploy Backend
```bash
cd backend
vercel --prod
```

#### Deploy iOS App
1. Update version number in Xcode
2. Archive app: **Product → Archive**
3. Upload to App Store Connect
4. Submit for review (or TestFlight beta)

---

## 📋 Verification Steps

After deployment, verify:

1. **Test a new purchase**
   - Buy subscription in production app
   - Verify receipt sent to backend
   - Check Supabase `users` table updated
   - Verify premium features unlocked

2. **Test webhooks**
   - Check Vercel logs: `vercel logs --prod`
   - Verify Apple webhook events arrive
   - Check webhook processing completes successfully

3. **Monitor for errors**
   - Watch Vercel error logs
   - Monitor Supabase logs
   - Check App Store Connect for rejected notifications

---

## 🔧 Troubleshooting

### Products Not Loading

**Symptom:** PaywallView shows loading spinner forever

**Solutions:**
1. Verify product IDs match App Store Connect exactly
2. Check products are approved in App Store Connect
3. Verify app uses correct Bundle ID
4. Try sandbox environment first

### Receipt Validation Fails

**Symptom:** Backend returns 500 error on purchase

**Solutions:**
1. Check `APPLE_SHARED_SECRET` is set in Vercel
2. Verify receipt is base64 encoded correctly
3. Check Vercel logs for detailed error message
4. Ensure using sandbox URL for sandbox receipts

### Webhook Not Receiving Events

**Symptom:** No webhook logs in Vercel

**Solutions:**
1. Verify webhook URL is HTTPS
2. Check webhook URL in App Store Connect
3. Test webhook using Apple's test tools
4. Verify endpoint returns 200 status code

### User Not Found in Webhook

**Symptom:** Webhook logs "User not found for transaction"

**Solutions:**
1. Ensure `apple_original_transaction_id` is stored during first purchase
2. Update `StoreKitService.notifyBackendOfPurchase()` to store transaction ID
3. Check Supabase schema has the new column

---

## 💰 Cost Comparison

### Before (RevenueCat)
- Monthly fee: $0-$300/month (based on tracked revenue)
- Revenue cut: 1% for apps over $10k MRR
- Example: $1000 MRR = ~$10/month fee + $10 revenue share = $20/month

### After (Native StoreKit2)
- Monthly fee: $0
- Revenue cut: 0% (only Apple's 15-30% cut remains)
- Example: $1000 MRR = $0/month cost

**Annual Savings:** $240-$3600/year 💰

---

## 📞 Support

If you run into issues:

1. Check Vercel logs: `vercel logs --prod`
2. Check Supabase logs: Supabase Dashboard → Logs
3. Check Apple documentation: [StoreKit 2 Guide](https://developer.apple.com/documentation/storekit)
4. Review receipt validation status codes: [Apple Receipt Validation](https://developer.apple.com/documentation/appstorereceipts/verifyreceipt)

---

## ✨ You're Done!

Once all steps are complete, you'll have:
- ✅ Native StoreKit2 integration
- ✅ No RevenueCat dependencies
- ✅ Lower costs
- ✅ Full control over subscription logic
- ✅ Secure server-side receipt validation
- ✅ Real-time webhook notifications

Congratulations! 🎉
