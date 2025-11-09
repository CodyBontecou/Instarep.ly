# 402 Response (Insufficient Credits) - Implementation Analysis

## Overview
The Instarep.ly application implements a 402 HTTP Payment Required response to handle cases where users have exhausted their credits. This document details where the 402 response is handled and how error messages are displayed in the keyboard extension.

---

## 1. Error Response Reception

### Backend API Response Handling
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/OpenAIService.swift`

The error is received and handled in the `generateReplyViaBackend()` function:

```swift
// Lines 169-175: 402 Status Code Handling
case 402:
    // Insufficient credits (Payment Required)
    if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
        print("[OPENAI] Insufficient credits: \(errorResponse.message ?? "")")
        throw mapBackendError(errorResponse)
    }
    throw InstaReplyError.insufficientCredits(message: nil)
```

### Error Mapping Function
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/OpenAIService.swift`

The `mapBackendError()` function (lines 31-66) converts backend error responses to user-friendly InstaReplyError cases:

```swift
private func mapBackendError(_ errorResponse: BackendErrorResponse) -> InstaReplyError {
    let errorCode = errorResponse.error.lowercased()
    
    // Log actual error for debugging
    print("[OPENAI ERROR] \(errorResponse.error): \(errorResponse.message ?? "")")
    
    switch errorCode {
    case "insufficient_credits":
        return .insufficientCredits(message: errorResponse.message)
    // ... other cases ...
    }
}
```

### Error Response Model
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/Models.swift`

```swift
struct BackendErrorResponse: Codable {
    let error: String           // e.g., "insufficient_credits"
    let message: String?        // Custom message from backend
    let retryAfter: Int?        // For rate limiting
}
```

---

## 2. Error Type Definition

**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/Models.swift`

The InstaReplyError enum (lines 434-499) defines the error case with its localized messages:

```swift
enum InstaReplyError: LocalizedError {
    case insufficientCredits(message: String?)
    // ... other cases ...
    
    var errorDescription: String? {
        switch self {
        case .insufficientCredits(let message):
            return message ?? "You have 0 credits remaining. Free credits reset at midnight UTC."
        // ... other cases ...
        }
    }
    
    var recoverySuggestion: String? {
        switch self {
        case .insufficientCredits:
            return "Open the main app to purchase credits or wait for your free credits to reset."
        // ... other cases ...
        }
    }
}
```

---

## 3. Keyboard Extension Error Display

### Where Errors Are Displayed
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/Keyboard/KeyboardView.swift`

#### Error Message State Management (lines 14-17):
```swift
@State private var commentText = ""
@State private var isGenerating = false
@State private var errorMessage: String?
@State private var showSuccess = false
```

#### Error Display UI (lines 184-199):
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

#### Error Handling in generateReply() (lines 211-242):
```swift
private func generateReply() {
    guard !commentText.isEmpty else { return }
    
    errorMessage = nil
    showSuccess = false
    isGenerating = true
    
    Task {
        do {
            let reply = try await openAI.generateReply(for: commentText)
            
            await MainActor.run {
                // Insert the reply into the text field
                controller?.insertText(reply)
                
                // Show success and reset
                showSuccess = true
                isGenerating = false
                
                // Clear comment text after short delay
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    commentText = ""
                    showSuccess = false
                }
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription  // <-- Error displayed here
                isGenerating = false
            }
        }
    }
}
```

### Error Message Flow in Keyboard:
1. User enters comment text and taps "Generate Reply" button
2. `generateReply()` function calls `openAI.generateReply()`
3. If 402 error is returned, `InstaReplyError.insufficientCredits` is thrown
4. Error is caught in the catch block
5. `error.localizedDescription` (which returns the error message) is assigned to `errorMessage` state variable
6. Red error banner appears at the bottom of the keyboard with message and warning icon

---

## 4. Main App Error Handling & Paywall Integration

### Error Handling in Main App Test Section
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/InstaReply/ContentView.swift`

Similar to the keyboard, the main app also displays errors (lines 209-228):

```swift
private func generateTestReply() {
    errorMessage = nil
    generatedReply = ""
    isGenerating = true
    
    Task {
        do {
            let reply = try await openAI.generateReply(for: testComment)
            await MainActor.run {
                generatedReply = reply
                isGenerating = false
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                isGenerating = false
            }
        }
    }
}
```

The error is displayed as a red banner (lines 135-142):
```swift
if let error = errorMessage {
    Text(error)
        .font(.caption)
        .foregroundColor(.brandError)
        .padding(8)
        .background(Color.brandError.opacity(0.1))
        .cornerRadius(8)
}
```

### Paywall/Credit Purchase Flow
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/InstaReply/PaywallView.swift`

The PaywallView is accessed through two routes:
1. Deep link from app launch (ContentView.swift, line 191-197)
2. Statistics card "Buy Credits" button (ContentView.swift, line 367, 446, 475-484)

Currently, the insufficient credits error does NOT automatically trigger the paywall. The user must manually:
- Tap "Buy Credits" in the Statistics Card, OR
- Receive a deep link to the paywall from the backend

---

## 5. Credit System & Usage Stats

### User Stats Model
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/Models.swift` (lines 270-376)

```swift
struct UserUsageStats: Codable {
    let creditBalance: Int          // Total purchased credits (never expires)
    let dailyFreeUsed: Int          // Used from today's 3 free credits
    let dailyFreeLimit: Int         // Always 3 for free users
    let dailyResetAt: Int           // Unix timestamp of next midnight UTC
    let totalUsedToday: Int         // Total credits used today (free + paid)
    
    // Computed properties
    var totalCreditsAvailable: Int {
        let freeRemaining = max(0, dailyFreeLimit - dailyFreeUsed)
        return creditBalance + freeRemaining
    }
    
    var dailyFreeRemaining: Int {
        return max(0, dailyFreeLimit - dailyFreeUsed)
    }
}
```

### Statistics Card Display
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/InstaReply/ContentView.swift` (lines 275-571)

The Statistics Card shows:
- Total available credits
- Breakdown of purchased vs. daily free credits
- Reset time for daily free credits
- "Buy Credits" button (with crown icon for free users)

---

## 6. StoreKit Purchase Flow

**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/InstaReply/StoreKitService.swift`

Available products:
- `credits_50`: 50 credits
- `credits_1000`: 1000 credits (marked as "best value")

Purchase process (lines 94-112):
```swift
func purchase(product: Product) async throws -> Transaction {
    let result = try await product.purchase()
    
    switch result {
    case .success(let verification):
        let transaction = try checkVerified(verification)
        await transaction.finish()
        return transaction
    case .userCancelled:
        throw CreditPurchaseError.purchaseCancelled
    case .pending:
        throw CreditPurchaseError.purchasePending
    @unknown default:
        throw CreditPurchaseError.unknownError
    }
}
```

---

## 7. Current UI Implementation - Visual Flow

### Keyboard Extension UI:
```
┌─────────────────────────────────────┐
│     Instarep.ly    [Keyboard ↓]    │
├─────────────────────────────────────┤
│ Comment to Reply To:              [X]│
│ ┌─────────────────────────────────┐ │
│ │                                 │ │
│ └─────────────────────────────────┘ │
│ [Paste from Clipboard]              │
├─────────────────────────────────────┤
│ [Generate Reply]        [🗑 Trash]  │
├─────────────────────────────────────┤
│ ⚠️ You have 0 credits remaining.   │
│    Free credits reset at midnight UTC.│
├─────────────────────────────────────┤
│                                     │
└─────────────────────────────────────┘
```

### Main App Statistics Card:
```
┌─────────────────────────────────────┐
│ Credits Remaining          [Refresh]│
│ 3 👑         Buy Credits            │
│                                     │
│ ┌─────────────────────────────────┐ │
│ │ 💳 Purchased: 0                 │ │
│ │ 🎁 Free Today: 3/3              │ │
│ │    Resets: Tomorrow 12:00 AM    │ │
│ └─────────────────────────────────┘ │
└─────────────────────────────────────┘
```

---

## 8. Key Files Summary

| File | Purpose |
|------|---------|
| `/Shared/OpenAIService.swift` | Handles 402 response, maps errors |
| `/Shared/Models.swift` | Defines InstaReplyError enum with messages |
| `/Keyboard/KeyboardView.swift` | Displays error messages in red banner |
| `/InstaReply/ContentView.swift` | Main app error display + stats card |
| `/InstaReply/PaywallView.swift` | Credit purchase UI |
| `/InstaReply/StoreKitService.swift` | In-app purchase handling |

---

## 9. Current Message Display

### Default Message (No custom message from backend):
```
"You have 0 credits remaining. Free credits reset at midnight UTC."
```

### Custom Message (If provided by backend):
```
Uses the `message` field from BackendErrorResponse
```

### Recovery Suggestion:
```
"Open the main app to purchase credits or wait for your free credits to reset."
```

---

## 10. Potential Improvements

1. **Error-Triggered Paywall**: The insufficient credits error could automatically show the paywall instead of just displaying an error message
2. **Deep Linking**: Backend could send a paywall deep link in the insufficient credits response
3. **Keyboard Paywall**: Custom paywall view could be shown directly in the keyboard extension
4. **Retry Logic**: Auto-retry logic with exponential backoff for transient errors
5. **Credit Purchase from Keyboard**: Allow purchasing credits directly from the keyboard extension (if possible with StoreKit)

