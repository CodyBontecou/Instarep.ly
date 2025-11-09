# Insufficient Credits (402 Error) - Complete Documentation Index

This directory contains comprehensive documentation about how the Instarep.ly application handles the HTTP 402 Payment Required response when users have insufficient credits.

---

## Documentation Files

### 1. **INSUFFICIENT_CREDITS_ANALYSIS.md** (12 KB)
The most comprehensive analysis document covering:
- Error response reception and handling
- Error type definition
- Keyboard extension error display
- Main app error handling & paywall integration
- Credit system and usage stats
- StoreKit purchase flow
- Current UI implementation
- Key files summary
- Current message display
- Potential improvements

**Start here** if you need a complete technical understanding of the entire system.

---

### 2. **402_ERROR_FLOW_DIAGRAM.md** (18 KB)
Visual flowcharts and diagrams including:
- Request to error display flow (ASCII diagram)
- Error type mapping process
- State management flow
- UI component hierarchy
- Data model relationships
- Error message display logic
- Complete error lifecycle timeline
- Key code locations quick reference

**Use this** if you're a visual learner or need to understand the flow quickly.

---

### 3. **402_QUICK_REFERENCE.md** (7.1 KB)
Quick lookup guide with:
- What is 402?
- Where to find everything (with file paths and line numbers)
- Error response example
- Data flow (quick version)
- Key strings
- Important notes
- Testing checklist
- Related errors table
- File tree
- Contact points for implementation
- Performance notes

**Use this** as your primary reference when working on the code. Includes exact file paths and line numbers.

---

## Quick Navigation

### Looking for...

**The keyboard error display?**
- File: `Keyboard/KeyboardView.swift`
- Lines: 184-199
- Reference docs: Section 3 in INSUFFICIENT_CREDITS_ANALYSIS.md

**The 402 response handling?**
- File: `InstaReply/Shared/OpenAIService.swift`
- Lines: 169-175
- Reference docs: Section 1 in INSUFFICIENT_CREDITS_ANALYSIS.md

**The error message definition?**
- File: `InstaReply/Shared/Models.swift`
- Lines: 464-465
- Reference docs: Section 2 in INSUFFICIENT_CREDITS_ANALYSIS.md

**The paywall/purchase flow?**
- File: `InstaReply/InstaReply/PaywallView.swift`
- Reference docs: Section 4 in INSUFFICIENT_CREDITS_ANALYSIS.md

**The credit tracking system?**
- File: `InstaReply/Shared/Models.swift`
- Lines: 270-376
- Reference docs: Section 5 in INSUFFICIENT_CREDITS_ANALYSIS.md

**The StoreKit integration?**
- File: `InstaReply/InstaReply/StoreKitService.swift`
- Lines: 21-24, 94-112
- Reference docs: Section 6 in INSUFFICIENT_CREDITS_ANALYSIS.md

---

## Key Facts At A Glance

| Aspect | Details |
|--------|---------|
| HTTP Status Code | 402 Payment Required |
| Error Code | `insufficient_credits` |
| Where Handled | `OpenAIService.generateReplyViaBackend()` |
| Where Displayed | `KeyboardView` (red banner with ⚠️ icon) |
| Default Message | "You have 0 credits remaining. Free credits reset at midnight UTC." |
| User Recovery | Open main app → Tap "Buy Credits" → Purchase credits |
| Paywall Auto-Trigger | Currently NO - must be manually triggered |
| Free Credits Per Day | 3 credits, reset at midnight UTC |
| Purchased Credits | Never expire |

---

## Implementation Overview

### Error Reception
1. User clicks "Generate Reply" in keyboard
2. `OpenAIService.generateReply()` → `generateReplyViaBackend()` makes HTTP request
3. Backend checks credit balance and returns 402 if insufficient
4. `OpenAIService` receives 402 status code (line 169)

### Error Processing
1. Response body decoded to `BackendErrorResponse`
2. Error code (`insufficient_credits`) mapped to `InstaReplyError` (line 31-66)
3. Error thrown from `generateReply()`

### Error Display
1. `KeyboardView.generateReply()` catches error
2. `errorMessage` @State variable updated with `error.localizedDescription`
3. SwiftUI re-renders red error banner (line 184-199)
4. User sees: "⚠️ You have 0 credits remaining..."

### User Recovery
1. User opens main app
2. Navigates to Statistics Card
3. Taps "Buy Credits" button
4. Selects credit pack (50 or 1000)
5. Completes StoreKit purchase
6. Credits added to account

---

## File Structure

```
Instarep.ly/
├── INSUFFICIENT_CREDITS_INDEX.md (this file)
├── INSUFFICIENT_CREDITS_ANALYSIS.md (comprehensive technical docs)
├── 402_ERROR_FLOW_DIAGRAM.md (visual flowcharts)
├── 402_QUICK_REFERENCE.md (quick lookup guide)
│
├── InstaReply/
│   ├── Shared/
│   │   ├── OpenAIService.swift ← 402 HANDLED HERE (line 169-175)
│   │   └── Models.swift ← ERROR TYPES DEFINED HERE (line 441, 464-465)
│   │
│   ├── Keyboard/
│   │   └── KeyboardView.swift ← ERROR DISPLAYED HERE (line 184-199)
│   │
│   └── InstaReply/
│       ├── ContentView.swift ← MAIN APP ERROR DISPLAY (line 135-142)
│       ├── PaywallView.swift ← CREDIT PURCHASE UI
│       └── StoreKitService.swift ← IAP INTEGRATION
```

---

## Code Examples

### Example 1: Handling 402 Response
Location: `OpenAIService.swift:169-175`

```swift
case 402:
    if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
        print("[OPENAI] Insufficient credits: \(errorResponse.message ?? "")")
        throw mapBackendError(errorResponse)
    }
    throw InstaReplyError.insufficientCredits(message: nil)
```

### Example 2: Displaying Error in Keyboard
Location: `KeyboardView.swift:184-199`

```swift
if let error = errorMessage {
    HStack(alignment: .top) {
        Image(systemName: "exclamationmark.triangle.fill")
            .foregroundColor(.red)
        Text(error)
            .font(.caption)
            .foregroundColor(.red)
            .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.vertical, 8)
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity)
    .background(Color.red.opacity(0.1))
    .cornerRadius(8)
    .padding(.horizontal, 12)
}
```

### Example 3: Error Type Definition
Location: `Models.swift:464-465`

```swift
case .insufficientCredits(let message):
    return message ?? "You have 0 credits remaining. Free credits reset at midnight UTC."
```

---

## Important Implementation Details

### 1. Keyboard Extension Limitations
- Cannot directly show paywall
- Cannot make network requests without "Full Access" permission
- User must open main app to purchase credits

### 2. Credit System
- **Daily Free Credits**: 3 per day, reset at midnight UTC
- **Purchased Credits**: Never expire, purchased via StoreKit
- **Total Available**: Purchased + remaining daily free credits

### 3. Paywall Access Points
- Main app Statistics Card "Buy Credits" button
- Settings area "Upgrade" CTA
- Deep links from backend

### 4. No Auto-Paywall on 402
Currently, when a 402 error occurs, the keyboard displays an error message but does NOT automatically show the paywall. Users must:
1. Open the main app, OR
2. Receive a deep link from the backend

**Potential Improvement**: Auto-trigger paywall deep link or show native paywall on error.

---

## Testing 402 Errors

To test the insufficient credits flow:

1. Set user's credit balance to 0 via backend
2. Attempt to generate a reply in the keyboard
3. Verify:
   - 402 response is received
   - Error is decoded correctly
   - Red banner appears with warning icon
   - Message reads: "You have 0 credits remaining. Free credits reset at midnight UTC."
   - Error clears when user taps comment field
   - Same error appears in main app test section

---

## Related Features

### User Stats Fetching
- Endpoint: Backend API `/api/user-stats`
- Location: `AuthService.swift`
- Refresh: Every 30 seconds in main app
- Model: `UserUsageStats` in `Models.swift`

### Credit Purchase
- Products: 50 credits, 1000 credits
- Method: Apple StoreKit 2
- Service: `StoreKitService.swift`
- Location: `PaywallView.swift`

### Error Types
Other errors in the same enum:
- `rateLimitExceeded` (429)
- `notAuthenticated` (401/403)
- `serverError` (500+)
- `networkError`
- `consentRequired`

---

## Recent Commits Related to 402

From git log:
- `cfbd369`: fix: Use HTTP 402 for insufficient credits instead of 429
- `da25bf6`: feat: Add dedicated error type for insufficient credits
- `016c61f`: feat: Increase rate limit to 100 requests per minute

---

## Improvement Opportunities

1. **Auto-Paywall on 402**: Automatically open paywall when error occurs
2. **Deep Link Support**: Send paywall deep link in 402 response
3. **Retry Logic**: Add exponential backoff retry for transient errors
4. **Keyboard Paywall**: Create native paywall view for keyboard extension
5. **Credit Purchase from Keyboard**: If technically possible with StoreKit

---

## Questions?

Refer to:
- **Technical Details**: INSUFFICIENT_CREDITS_ANALYSIS.md
- **Visual Understanding**: 402_ERROR_FLOW_DIAGRAM.md
- **Quick Lookup**: 402_QUICK_REFERENCE.md
- **Code**: The specific files and line numbers referenced above

---

## Document Version
- Created: November 8, 2025
- Based on: Current main branch code
- Coverage: 402 Payment Required error handling

