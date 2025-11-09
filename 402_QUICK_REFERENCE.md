# 402 Error - Quick Reference Guide

## What is 402?
HTTP 402 Payment Required - Indicates the user has insufficient credits to generate a reply.

---

## Where to Find Everything

### 1. Error Reception (Backend API Response)
**File**: `InstaReply/Shared/OpenAIService.swift`
- **Line 169-175**: Handles 402 status code
- **Key Function**: `generateReplyViaBackend()`

```swift
case 402:
    if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
        print("[OPENAI] Insufficient credits: \(errorResponse.message ?? "")")
        throw mapBackendError(errorResponse)
    }
    throw InstaReplyError.insufficientCredits(message: nil)
```

---

### 2. Error Mapping
**File**: `InstaReply/Shared/OpenAIService.swift`
- **Line 31-66**: Maps backend errors to user-friendly errors
- **Key Function**: `mapBackendError()`

```swift
case "insufficient_credits":
    return .insufficientCredits(message: errorResponse.message)
```

---

### 3. Error Type Definition
**File**: `InstaReply/Shared/Models.swift`
- **Line 441**: Error case definition
- **Line 464-465**: Error message
- **Line 491-492**: Recovery suggestion

```swift
case .insufficientCredits(let message):
    return message ?? "You have 0 credits remaining. Free credits reset at midnight UTC."
```

---

### 4. Keyboard Display
**File**: `Keyboard/KeyboardView.swift`
- **Line 14-17**: @State variables
- **Line 184-199**: Error display UI (RED BANNER)
- **Line 211-242**: generateReply() function with error handling

**How it appears**:
```
┌─────────────────────────────────────┐
│ ⚠️  You have 0 credits remaining.  │
│     Free credits reset at midnight  │
│     UTC.                             │
└─────────────────────────────────────┘
```

---

### 5. Main App Display
**File**: `InstaReply/InstaReply/ContentView.swift`
- **Line 135-142**: Error display in test section
- **Line 209-228**: generateTestReply() error handling

---

### 6. Paywall/Purchase Flow
**File**: `InstaReply/InstaReply/PaywallView.swift`
- Complete credit purchase UI
- Two ways to access:
  1. Statistics Card "Buy Credits" button (line 367, 446)
  2. Deep link from backend (line 191-197)

**Current Behavior**: Insufficient credits error does NOT automatically show paywall. Users must manually click "Buy Credits" or receive a deep link.

---

### 7. Credit System
**File**: `InstaReply/Shared/Models.swift`
- **Line 270-376**: UserUsageStats model
- Tracks:
  - `creditBalance`: Purchased credits (never expire)
  - `dailyFreeUsed`: Free credits used today
  - `dailyFreeLimit`: 3 free credits per day
  - `dailyResetAt`: Unix timestamp of next reset

---

### 8. StoreKit Integration
**File**: `InstaReply/InstaReply/StoreKitService.swift`
- **Line 21-24**: Available products
  - `credits_50`: 50 credits
  - `credits_1000`: 1000 credits (best value)
- **Line 94-112**: Purchase function

---

## Error Response Example

From Backend API:
```json
HTTP 402 Payment Required

{
  "error": "insufficient_credits",
  "message": "You have 0 credits remaining. Free credits reset at midnight UTC.",
  "retryAfter": null
}
```

---

## Data Flow (Quick Version)

```
User clicks "Generate"
        ↓
OpenAIService.generateReply()
        ↓
generateReplyViaBackend()
        ↓
Backend returns 402
        ↓
mapBackendError() converts to InstaReplyError
        ↓
Error thrown to KeyboardView.generateReply()
        ↓
catch block: errorMessage = error.localizedDescription
        ↓
SwiftUI renders red banner with message
        ↓
User sees: "⚠️ You have 0 credits remaining..."
```

---

## Key Strings

**Error Message** (Default):
```
"You have 0 credits remaining. Free credits reset at midnight UTC."
```

**Recovery Suggestion**:
```
"Open the main app to purchase credits or wait for your free credits to reset."
```

**Backend Error Code**:
```
"insufficient_credits"
```

---

## Important Notes

1. **Keyboard Extension Limitation**: Keyboard extensions cannot directly show the paywall. Users must open the main app.

2. **Full Access Required**: Keyboard needs "Full Access" permission to make network requests (checked in OpenAIService, line 107-111).

3. **Credit Breakdown**:
   - Free users get 3 free credits per day
   - Free credits reset at midnight UTC
   - Purchased credits never expire
   - Both types count toward total available

4. **Current Paywall Trigger**: Paywall is NOT automatically triggered by 402 error. Only accessed via:
   - Manual "Buy Credits" button in main app
   - Deep link from backend

5. **Localization**: Error messages use NSLocalizedString for multilingual support.

---

## Testing Checklist

To test 402 error handling:

- [ ] Set user's credit balance to 0
- [ ] Attempt to generate reply in keyboard
- [ ] Verify 402 response is received
- [ ] Verify error is caught and displayed
- [ ] Check red banner appears with correct message
- [ ] Verify "⚠️" warning icon is visible
- [ ] Test error clearing when user taps comment field
- [ ] Test error message text wrapping on small screens
- [ ] Verify error is also shown in main app test section
- [ ] Test recovery flow: user opens main app and purchases credits

---

## Related Errors to Know About

| Error Code | Message | Status Code |
|-----------|---------|------------|
| `insufficient_credits` | "You have 0 credits..." | 402 |
| `rate_limit_exceeded` | "Too many requests..." | 429 |
| `not_authenticated` | "Please sign in..." | 401/403 |
| `server_error` | "Service temporarily unavailable..." | 500+ |

---

## File Tree for Reference

```
InstaReply/
├── Keyboard/
│   ├── KeyboardView.swift ◄─── Error display here
│   └── KeyboardViewController.swift
│
├── Shared/
│   ├── OpenAIService.swift ◄─── Error handling here
│   └── Models.swift ◄─── Error types defined here
│
└── InstaReply/
    ├── ContentView.swift ◄─── Main app error display
    ├── PaywallView.swift ◄─── Credit purchase UI
    └── StoreKitService.swift ◄─── IAP integration
```

---

## Contact Points for Implementation

If you need to modify 402 handling:

1. **Change error message**: Edit InstaReplyError case in Models.swift:464
2. **Change how keyboard displays error**: Edit KeyboardView.swift:184-199
3. **Auto-trigger paywall on 402**: Add logic to KeyboardView.generateReply() catch block
4. **Add retry logic**: Modify OpenAIService.swift:156 APIClient.shared.dataTask call
5. **Change backend endpoint**: Modify OpenAIService.swift:114 APIConfig.endpoint()

---

## Related Commits

From git history:
- `cfbd369`: fix: Use HTTP 402 for insufficient credits instead of 429
- `da25bf6`: feat: Add dedicated error type for insufficient credits

---

## Performance Notes

- Error decoding happens synchronously in the catch block
- No loading/retry on 402 - immediate error display (user cannot continue without credits)
- Error message persists until user clears comment text (line 91 in KeyboardView)
- Statistics card refreshes credit balance every 30 seconds (ContentView line 290)

