# Premium Stats Display Issue - Debug Guide

## Issues Reported
1. Usage limit showing 50 instead of 1000 for premium users
2. Plan showing "Free" instead of "Premium"
3. Reset date showing "Dec 31, 1969" instead of actual monthly reset date

## Root Cause Analysis

### Backend Status ✅
- **Database**: Verified premium user has `tier="premium"` correctly set
- **SQL Function**: `can_user_make_request()` returns correct values:
  - `usage_limit`: 1000 (correct)
  - `remaining_requests`: 986 (correct)
  - `reset_at`: "2025-12-01 00:00:00+00" (correct)
- **API**: `/api/user-stats` returns camelCase JSON with correct values

### iOS App Status 🔍
- **Decoder Issue**: The `UserUsageStats` decoder was too forgiving with `try?`, silently falling back to default values when decoding failed
- **All three issues point to decoder fallbacks**:
  - `usageLimit`: defaults to 50
  - `tier`: defaults to "free"
  - `resetAt`: defaults to 0 (= Dec 31, 1969)

## Changes Made

### 1. Enhanced Debug Logging in AuthService.swift
- Added JSON response logging to see exactly what the API returns
- Added detailed decoding error logging to catch type mismatches or missing keys
- Location: `InstaReply/Shared/AuthService.swift:177-207`

### 2. Improved Decoder with Logging in Models.swift
- Changed from terse `try?` ?? chains to explicit if/else with logging
- Now logs which specific fields are missing from the API response
- Location: `InstaReply/Shared/Models.swift:328-374`

### 3. Fixed iOS Deployment Target
- Changed from invalid iOS 26.0 to iOS 16.0
- Location: `InstaReply/InstaReply.xcodeproj/project.pbxproj`

### 4. Fixed onChange API Compatibility
- Updated all `.onChange(of:)` calls to use iOS 16 compatible syntax
- Changed from iOS 17+ two-parameter syntax to single-parameter syntax
- Fixed in: `ContentView.swift` (2 places) and `KeyboardView.swift` (1 place)

✅ **Build Status**: All issues resolved, project builds successfully

## Testing Instructions

### Step 1: Build and Run
```bash
cd InstaReply
xcodebuild -project InstaReply.xcodeproj -scheme InstaReply -configuration Debug \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 16' build
```

Or open in Xcode:
```bash
open InstaReply/InstaReply.xcodeproj
```

### Step 2: Monitor Console Logs
Open Console.app or view Xcode console, filter for:
- `📊 getUserStats API Response` - Shows raw JSON from backend
- `📊 Decoded stats` - Shows successfully decoded values
- `❌ Failed to decode` - Shows decoding errors
- `⚠️ UserUsageStats` - Shows which fields fell back to defaults

### Step 3: Reproduce the Issue
1. Sign in to the app
2. Go to Usage Statistics
3. If you have premium:
   - Check if it shows 1000 or 50 remaining
   - Check if Plan shows "Premium" or "Free"
   - Check reset date
4. If not premium, purchase premium:
   - Check if stats update after purchase
   - Wait 1-2 seconds and pull to refresh

### Step 4: Check Console Output

Look for these patterns:

**Good (working correctly)**:
```
📊 getUserStats API Response: {"usage":{"usageCount":14,"usageLimit":1000,"remainingRequests":986,"resetAt":1764518400000,"tier":"premium"}}
📊 Decoded stats: usageLimit=1000, tier=premium, resetAt=1764518400000
```

**Bad (decoding issue)**:
```
📊 getUserStats API Response: {"usage":{"usage_count":14,"usage_limit":1000,...}}
⚠️ UserUsageStats: usageLimit not found in response, using default
⚠️ UserUsageStats: tier not found in response, using default
```

**Bad (API error)**:
```
❌ Failed to decode user stats: keyNotFound(...)
   Missing key 'usageLimit' - ...
```

## Expected Outcomes

### If API returns correct camelCase:
- Stats should display correctly immediately
- All three issues resolved

### If API returns snake_case:
- Decoder will fall back to snake_case keys
- Should still work, but logs will show it's using fallback

### If API returns error:
- Will show "Failed to load usage stats" error
- Need to check backend logs

### If specific fields are missing:
- Logs will show exactly which fields are missing
- Can then fix backend response

## Next Steps Based on Logs

### Scenario 1: Fields are camelCase but decoding still fails
→ Check for type mismatches (string vs number, etc.)

### Scenario 2: Response is snake_case
→ Backend needs to ensure camelCase (already should be doing this)

### Scenario 3: Response is wrapped differently than expected
→ May need to update `UserStatsResponse` structure

### Scenario 4: Stats don't refresh after purchase
→ Check `StoreKitService.syncSubscriptionWithBackend()` logs
→ May need longer delay before fetching stats

## Database Verification

You can verify your subscription status directly in Supabase:

```sql
-- Check your user tier
SELECT id, email, tier, apple_product_id, subscription_status, created_at
FROM users
ORDER BY created_at DESC;

-- Check usage limits
SELECT * FROM can_user_make_request('YOUR_USER_ID_HERE');
```

## Quick Fix Suggestions

If logs show specific issues:

### Issue: API returns 401 Unauthorized
→ Auth token expired, need to re-authenticate

### Issue: API returns 404
→ Wrong backend URL or endpoint

### Issue: All fields using defaults
→ Response structure mismatch, check `UserStatsResponse` in AuthService.swift

### Issue: Stats only update after app restart
→ Add manual refresh button or increase delay after purchase

## Contact
If you find the root cause, update this document with:
1. Console log output (sanitized)
2. What fixed it
3. Any additional changes needed
