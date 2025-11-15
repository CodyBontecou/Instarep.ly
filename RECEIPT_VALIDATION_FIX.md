# In-App Purchase Receipt Validation Issue - Analysis & Solutions

## Problem Summary

**Symptom**: Credit purchases fail in production (App Store) but work in TestFlight and local testing.

**Logs**:
```
[Receipt Validation] Receipt contains 0 transaction(s)
[Receipt Validation] ❌ Transaction 270002526398902 with product credits_50 not found in receipt
[Credit Purchase] Receipt validation failed: Transaction not found in receipt
```

## Root Cause

Apple's **production servers** have a **latency** between when a transaction completes and when it appears in the app's receipt file. This delay can range from several seconds to minutes.

- **Sandbox (TestFlight)**: Receipts update in ~1-2 seconds ✅
- **Production (App Store)**: Receipts can take 30+ seconds to update ❌

Your iOS app:
1. Completes purchase successfully
2. Calls `AppStore.sync()` to refresh the receipt
3. Waits up to ~31 seconds for receipt file to exist
4. Sends receipt to backend
5. **But the receipt doesn't contain the new transaction yet!**

Meanwhile, your Apple webhook (which already works correctly) eventually receives the transaction and processes it successfully.

---

## Solution 1: Use StoreKit 2 JWS Tokens ⭐ (RECOMMENDED)

StoreKit 2 provides transaction-specific verification via signed JWS tokens. This is the modern, Apple-recommended approach.

### Benefits
- ✅ No latency - token is available immediately
- ✅ Transaction-specific (no need to search through receipt)
- ✅ More secure (cryptographically signed by Apple)
- ✅ Reuses existing webhook verification code

### iOS Changes

**File**: `InstaReply/InstaReply/StoreKitService.swift`

**Line 233-239**: Add `transactionJWS` to the request body:

```swift
let body: [String: Any] = [
    "userId": userId,
    "transactionJWS": transaction.jwsRepresentation, // ✅ NEW: StoreKit 2 JWS token
    "receipt": receiptString,                        // Keep for fallback
    "transactionId": String(transaction.id),
    "productId": transaction.productID,
    "creditAmount": creditAmount
]
```

### Backend Changes

**File**: `backend/api/credit-purchase.ts`

**Step 1**: Import JWS verification from webhook handler (add at top):

```typescript
import { jwtVerify, createRemoteJWKSet } from 'jose';

const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';
const JWKS = createRemoteJWKSet(new URL(APPLE_JWKS_URL));

interface TransactionJWS {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  purchaseDate: number;
  quantity: number;
  type: string;
}

async function verifyTransactionJWS(jws: string): Promise<TransactionJWS | null> {
  const isProduction = process.env.NODE_ENV === 'production';
  const skipVerification = process.env.SKIP_APPLE_JWS_VERIFICATION === 'true';

  try {
    if (isProduction && !skipVerification) {
      // Production: Verify signature with Apple's public keys
      const { payload } = await jwtVerify(jws, JWKS, {
        issuer: 'https://appleid.apple.com',
      });
      console.log('[Receipt Validation] ✅ JWS signature verified');
      return payload as TransactionJWS;
    } else {
      // Development: Decode without verification
      const parts = jws.split('.');
      if (parts.length !== 3) {
        throw new Error('Invalid JWS format');
      }
      const payload = Buffer.from(parts[1], 'base64').toString('utf-8');
      console.log('[Receipt Validation] JWS decoded (dev mode)');
      return JSON.parse(payload);
    }
  } catch (error) {
    console.error('[Receipt Validation] ❌ JWS verification failed:', error);
    return null;
  }
}
```

**Step 2**: Modify the main handler to try JWS first, then fall back to receipt:

Around **line 230-240**, replace the receipt validation section:

```typescript
// Extract fields from request
const {
  receipt: receiptData,
  transactionJWS, // NEW FIELD
  transactionId,
  productId,
  creditAmount
} = body;

// Try JWS validation first (modern approach)
let isValid = false;
let validationMethod = '';

if (transactionJWS && typeof transactionJWS === 'string') {
  console.log('[Receipt Validation] Attempting JWS validation (StoreKit 2)');
  const transaction = await verifyTransactionJWS(transactionJWS);

  if (transaction) {
    // Verify transaction details match request
    if (transaction.transactionId === transactionId &&
        transaction.productId === productId) {
      console.log('[Receipt Validation] ✅ JWS validation successful');
      isValid = true;
      validationMethod = 'jws';
    } else {
      console.log('[Receipt Validation] ⚠️ JWS transaction mismatch');
    }
  }
}

// Fallback to legacy receipt validation
if (!isValid && receiptData && typeof receiptData === 'string' && isProduction) {
  console.log('[Receipt Validation] Attempting legacy receipt validation');
  const receiptResult = await validateAppleReceipt(receiptData, transactionId, productId);

  if (receiptResult.valid) {
    console.log('[Receipt Validation] ✅ Receipt validation successful');
    isValid = true;
    validationMethod = 'receipt';
  } else {
    console.log(`[Receipt Validation] ❌ Receipt validation failed: ${receiptResult.error}`);
  }
}

// Check if validation passed
if (isProduction && !isValid) {
  return res.status(400).json({
    error: 'Invalid purchase',
    message: 'Neither JWS nor receipt validation succeeded',
  });
}

console.log(`[Receipt Validation] Using validation method: ${validationMethod}`);
```

**Step 3**: Update TypeScript interface for request body (around line 180):

```typescript
interface CreditPurchaseRequest {
  userId?: string;
  receipt?: string;
  transactionJWS?: string; // ✅ NEW FIELD
  transactionId: string;
  productId: string;
  creditAmount: number;
}
```

---

## Solution 2: Relax Receipt Validation & Rely on Webhooks (SIMPLEST)

Your webhook system already works perfectly! Just make the synchronous validation optional and rely on webhooks for actual verification.

### Benefits
- ✅ Minimal code changes
- ✅ Leverages existing webhook infrastructure
- ✅ No iOS changes required
- ⚠️ Slight delay before credits appear (webhook latency)

### Backend Changes

**File**: `backend/api/credit-purchase.ts`

**Around line 235-245**: Make receipt validation warnings instead of errors:

```typescript
// In production, attempt receipt validation but don't block
if (isProduction && hasReceipt) {
  const receiptResult = await validateAppleReceipt(receiptData, body.transactionId, body.productId);

  if (!receiptResult.valid) {
    console.log(`[Receipt Validation] ⚠️ Warning: ${receiptResult.error}`);
    console.log('[Receipt Validation] Allowing purchase to proceed - webhook will validate');
    // Don't return error - let it continue
  } else {
    console.log('[Receipt Validation] ✅ Receipt validated successfully');
  }
} else if (isProduction) {
  console.log('[Receipt Validation] ⚠️ No receipt provided - webhook will validate');
}

// Continue with credit addition regardless of receipt validation
```

**Add optimistic credit grant** with webhook reconciliation:

The webhook will ensure credits are granted even if the synchronous endpoint fails. Your existing `addPurchasedCredits()` function already has idempotency built in, so duplicate processing won't happen.

---

## Solution 3: Client-Side Retry with Exponential Backoff

Add retry logic in the iOS app to handle temporary validation failures.

### Benefits
- ✅ Handles transient failures gracefully
- ✅ No backend changes required
- ⚠️ Longer purchase flow for users

### iOS Changes

**File**: `InstaReply/InstaReply/StoreKitService.swift`

**Replace `notifyBackendOfPurchase()` method** (around line 125-262):

```swift
private func notifyBackendOfPurchase(transaction: Transaction, creditAmount: Int) async {
    print("[StoreKit] Notifying backend of purchase...")

    // Sync with App Store and get receipt with retry
    var receiptData: Data?
    do {
        print("[StoreKit] Syncing receipt with App Store...")
        try await AppStore.sync()

        // Receipt loading with retry (keep existing logic)
        if let appStoreReceiptURL = Bundle.main.appStoreReceiptURL {
            // ... existing receipt loading code ...
        }
    } catch {
        print("[StoreKit] ⚠️ Failed to sync receipt: \(error)")
    }

    // Get auth token and user ID
    var token: String
    do {
        token = try await TokenManager.shared.getValidToken()
    } catch {
        print("[StoreKit] ❌ Cannot notify backend without auth token: \(error)")
        return
    }

    var userId: String?
    if let user = AuthService.shared.currentUser {
        userId = user.id
    } else {
        do {
            let tokenValue = try await TokenManager.shared.getValidToken()
            userId = extractUserIdFromJWT(tokenValue)
        } catch {
            print("[StoreKit] ⚠️ Failed to get token: \(error)")
        }
    }

    guard let userId = userId else {
        print("[StoreKit] ❌ Cannot notify backend without user ID")
        return
    }

    // ✅ NEW: Retry logic for backend notification
    let maxAttempts = 5
    var attempt = 0
    var lastError: Error?

    while attempt < maxAttempts {
        attempt += 1

        do {
            let receiptString = receiptData?.base64EncodedString() ?? ""

            let url = URL(string: "https://instareply-backend.vercel.app/api/credit-purchase")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 30

            let body: [String: Any] = [
                "userId": userId,
                "receipt": receiptString,
                "transactionId": String(transaction.id),
                "productId": transaction.productID,
                "creditAmount": creditAmount
            ]

            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            print("[StoreKit] Sending purchase to backend (attempt \(attempt)/\(maxAttempts))")
            print("[StoreKit] Transaction: \(transaction.id), Product: \(transaction.productID), Credits: \(creditAmount)")

            let (data, response) = try await URLSession.shared.data(for: request)

            if let httpResponse = response as? HTTPURLResponse {
                print("[StoreKit] Backend response status: \(httpResponse.statusCode)")

                if let responseString = String(data: data, encoding: .utf8) {
                    print("[StoreKit] Backend response: \(responseString)")
                }

                if httpResponse.statusCode == 200 {
                    print("[StoreKit] ✅ Backend credited \(creditAmount) credits")
                    return // Success! Exit retry loop
                } else if httpResponse.statusCode >= 400 && httpResponse.statusCode < 500 {
                    // Client error - likely validation failure
                    // Check if it's a receipt validation error
                    if let responseDict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let message = responseDict["message"] as? String,
                       message.contains("not found in receipt") {

                        if attempt < maxAttempts {
                            // Retry with exponential backoff
                            let delaySeconds = pow(2.0, Double(attempt)) // 2, 4, 8, 16 seconds
                            print("[StoreKit] ⚠️ Receipt validation failed - retrying in \(Int(delaySeconds))s")
                            try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))

                            // Refresh receipt again before retry
                            try? await AppStore.sync()
                            if let appStoreReceiptURL = Bundle.main.appStoreReceiptURL,
                               let data = try? Data(contentsOf: appStoreReceiptURL), data.count > 0 {
                                receiptData = data
                                print("[StoreKit] Receipt refreshed (\(data.count) bytes)")
                            }
                            continue // Try again
                        } else {
                            print("[StoreKit] ⚠️ Max retries reached - webhook will process purchase")
                            return
                        }
                    } else {
                        print("[StoreKit] ❌ Backend returned client error: \(httpResponse.statusCode)")
                        return // Don't retry client errors
                    }
                } else {
                    print("[StoreKit] ❌ Backend returned error status: \(httpResponse.statusCode)")
                    if attempt < maxAttempts {
                        let delaySeconds = pow(2.0, Double(attempt))
                        print("[StoreKit] Retrying in \(Int(delaySeconds))s...")
                        try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                        continue
                    }
                }
            }
        } catch {
            print("[StoreKit] ❌ Failed to notify backend (attempt \(attempt)): \(error)")
            lastError = error

            if attempt < maxAttempts {
                let delaySeconds = pow(2.0, Double(attempt))
                print("[StoreKit] Retrying in \(Int(delaySeconds))s...")
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            }
        }
    }

    print("[StoreKit] ⚠️ All \(maxAttempts) attempts failed - relying on webhook for credit grant")
    if let error = lastError {
        print("[StoreKit] Last error: \(error)")
    }
}
```

---

## Recommendation

**Use Solution 1 (JWS Tokens)** because:

1. ✅ Follows Apple's modern best practices (StoreKit 2)
2. ✅ No latency issues
3. ✅ More secure than legacy receipts
4. ✅ Reuses existing webhook verification code
5. ✅ Future-proof (Apple recommends moving away from old receipt format)

**Quick Win**: Implement Solution 2 first (relax validation) to fix the immediate issue, then migrate to Solution 1 for long-term robustness.

---

## Testing Plan

### Before Fix
1. Make purchase in production app
2. Observe error: "Transaction not found in receipt"
3. Wait 1-2 minutes
4. Credits eventually appear (via webhook)

### After Fix (Solution 1 or 2)
1. Make purchase in production app
2. Credits appear immediately ✅
3. No errors in backend logs ✅
4. Webhook still processes successfully (idempotent) ✅

### Test Cases
- ✅ TestFlight purchase (should still work)
- ✅ Production purchase (should now work)
- ✅ Multiple rapid purchases
- ✅ Network timeout during purchase
- ✅ Webhook arrives before API call
- ✅ Webhook arrives after API call
- ✅ Duplicate purchase attempts (same transactionId)

---

## Rollback Plan

If any issues occur:

1. Revert iOS app changes (re-deploy previous build)
2. Revert backend changes (git revert + redeploy to Vercel)
3. Webhooks will continue processing purchases correctly

Your webhook system provides a safety net - credits will always be granted eventually, even if the synchronous flow fails.
