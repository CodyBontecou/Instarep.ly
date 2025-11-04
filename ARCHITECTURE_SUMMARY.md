# Instarep.ly iOS App - Architecture Summary

## Overview
Instarep.ly is an AI-powered reply keyboard extension for iOS that helps social media creators generate contextual responses to comments using ChatGPT. The app uses Apple Sign-In for authentication, integrates with OpenAI's API via a custom backend, and stores data in Supabase.

---

## Project Structure

### Directory Layout
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/
├── App/                          # Main app (Xcode workspace)
│   ├── InstaReplyApp.swift       # App entry point
│   ├── ContentView.swift          # Main UI (test generator, stats)
│   ├── SettingsView.swift         # Settings (API key, reply presets)
│   └── OnboardingView.swift       # Onboarding flow
├── Keyboard/                      # Keyboard extension module
│   ├── KeyboardView.swift         # Keyboard UI
│   └── KeyboardViewController.swift
├── InstaReply/                    # Legacy/alternate structure
│   ├── InstaReply/               # Main app code
│   ├── InstaReplyKeyboard/       # Keyboard extension
│   ├── Shared/                   # Shared models & services
│   └── InstaReply.xcodeproj      # Xcode project
├── Shared/                        # Shared code (models, services)
│   ├── Models.swift               # Data models
│   ├── OpenAIService.swift        # Reply generation service
│   └── AppGroupStorage.swift      # App Group storage
└── backend/                       # Vercel backend
    ├── api/
    │   ├── auth.ts               # Apple Sign-In verification
    │   ├── generate-reply.ts      # Reply generation endpoint
    │   ├── user-stats.ts          # Usage stats endpoint
    │   └── webhooks/revenuecat.ts # Subscription webhook
    ├── lib/
    │   ├── auth.ts               # JWT/Apple token handling
    │   ├── supabase.ts           # Database operations
    │   └── subscription-tiers.ts # Tier definitions
    └── package.json
```

---

## 1. Authentication Implementation

### Apple Sign-In Flow
- **Entry Point**: `SettingsView.swift` (in main app) / `AuthView.swift` (in InstaReply folder)
- **Service**: `AuthService.swift` (shared service)
- **Backend**: `/backend/api/auth.ts`

### Authentication Flow
```
iOS App → Apple Sign-In → Get identityToken → 
Send to Backend (/api/auth) → Verify Token → 
Create/Get User in Supabase → Generate JWT → 
Return token & user to iOS
```

### Key Components
- **AuthService.swift** (Main Service)
  - Location: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/AuthService.swift`
  - Handles authentication state management
  - Stores tokens in Keychain + AppGroup storage
  - Methods:
    - `authenticateWithBackend(identityToken:)` - Sends Apple token to backend
    - `signOut()` - Clears auth state
    - `getUserStats()` - Fetches usage stats

- **Keychain Helper** (embedded in AuthService)
  - Secure storage for auth tokens
  - Fallback to AppGroup storage for keyboard extension access

- **Backend Auth** (`/backend/api/auth.ts`)
  - Verifies Apple identity token using Apple's API
  - Creates/gets user in Supabase
  - Generates JWT for future API calls

### Current State
- **Apple Sign-In**: Implemented and functional
- **JWT Tokens**: Generated on backend, used for all API calls
- **Token Storage**: Keychain (primary) + AppGroup storage (keyboard access)
- **Token Refresh**: No refresh token mechanism currently implemented

---

## 2. Project Structure & Key Files

### Main App Entry Point
```swift
// File: /Users/codybontecou/dev/isotech/startups/Instarep.ly/App/InstaReplyApp.swift
@main
struct InstaReplyApp: App {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    
    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                ContentView()
            } else {
                OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
            }
        }
    }
}
```

### SwiftUI Views (Main App)
1. **ContentView.swift** 
   - Test reply generator interface
   - Status card (keyboard ready/setup needed)
   - Statistics display (usage count)
   - Settings button

2. **SettingsView.swift**
   - OpenAI API key input (legacy, currently not used)
   - Reply preset selection (unified system)
   - Custom prompt input
   - Settings persistence

3. **OnboardingView.swift**
   - 4-page onboarding flow
   - Setup instructions
   - "Get Started" final page

4. **KeyboardView.swift** (Keyboard Extension)
   - Comment input field
   - Reply generation button
   - Error handling
   - Success feedback

### Shared Code
**Location**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/Shared/`

Key files:
- **Models.swift**: All data models
- **OpenAIService.swift**: Reply generation logic
- **AppGroupStorage.swift**: Cross-app data sharing

---

## 3. API Service Layer & Networking

### OpenAI Service
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/InstaReply/Shared/OpenAIService.swift`

Current Configuration:
```swift
private let useDirectOpenAI = false  // Use backend API (recommended)
private let backendURL = "https://instareply-backend.vercel.app/api/generate-reply"
```

### Reply Generation Flow
1. User inputs comment in keyboard
2. `OpenAIService.generateReply(for:)` called
3. Since `useDirectOpenAI = false`, calls backend
4. Backend (`/api/generate-reply`) generates reply using OpenAI
5. Response includes usage stats, remaining requests

### Backend API Endpoints

#### 1. POST /api/auth
- Verifies Apple Sign-In token
- Creates/gets user in Supabase
- Returns JWT token + user info
- No authentication required (new user)

#### 2. POST /api/generate-reply
- **Authentication**: Bearer token (JWT)
- **Rate Limiting**: 
  - User-based: Monthly limit (set by subscription tier)
  - Device-based: 10 requests per minute per device
- **Response**: Generated reply + usage stats

#### 3. GET /api/user-stats
- **Authentication**: Bearer token
- Returns current usage, limit, reset date, tier

#### 4. POST /api/webhooks/revenuecat
- Handles subscription events (future use)

---

## 4. Settings/Configuration Screens

### Main Settings (SettingsView.swift)
Currently configured in the app but uses backend for reply generation.

**Sections**:
1. **OpenAI API Key** (legacy - can be removed)
   - Validate & Save button
   - Link to OpenAI platform

2. **Reply Settings**
   - Preset selection (unified system replacing old tone/style)
   - Include emojis toggle
   - Max length stepper (50-280 characters)
   - Custom prompt text editor

3. **About**
   - Version info
   - Total replies generated
   - Reset settings button

### ReplySettings Model
```swift
struct ReplySettings: Codable {
    var preset: ReplyPreset              // 8 presets available
    var maxLength: Int                   // 50-280 chars
    var includeEmojis: Bool              // Include emoji guidance
    var customPrompt: String?            // Custom brand voice
    var autoGenerateOnPaste: Bool        // Auto-generate on clipboard paste
}
```

### ReplyPreset Enum (8 options)
- Professional & Brief
- Professional & Detailed
- Friendly & Conversational
- Friendly & Quick
- Enthusiastic & Engaging
- Casual & Witty
- Casual & Quick
- Warm & Supportive

Each has:
- Icon (SF Symbol)
- Description
- System prompt for GPT

---

## 5. Reply Generation Flow

### Complete Flow (Step by Step)

**In Keyboard**:
1. User enters comment to reply to
2. Taps "Generate Reply" button
3. `KeyboardView` calls `OpenAIService.generateReply(for:)`

**In OpenAIService**:
1. Gets settings from `AppGroupStorage` (reply preset, max length, emojis, custom prompt)
2. Gets auth token from storage
3. Gets device ID (UUID for rate limiting)
4. Creates `BackendReplyRequest` with:
   - Comment text
   - Device ID
   - Settings (preset, max length, emojis, custom prompt)
5. Makes POST to backend with Bearer token

**In Backend** (`/api/generate-reply`):
1. Verifies JWT token
2. Checks user subscription tier usage limits
3. Checks device rate limit (10 req/min)
4. Builds OpenAI system prompt from preset
5. Calls OpenAI API with gpt-4o-mini model
6. Increments user usage count in Supabase
7. Returns reply + remaining requests

**Back in App**:
1. Receives reply + remaining requests
2. Displays in keyboard input area
3. Can copy to clipboard
4. Usage count updates

### Reply Customization Options
- **Tone** (via preset system prompt)
- **Style** (brief, conversational, detailed, etc.)
- **Emoji usage** (on/off)
- **Max length** (50-280 characters)
- **Custom instructions** (brand voice, topics to avoid, etc.)

---

## 6. Existing Subscription/Premium Code

### Current Implementation Status
- **Authentication**: ✓ Implemented (Apple Sign-In + JWT)
- **Backend Structure**: ✓ Ready (tier-based usage limits)
- **Database**: ✓ Supabase set up
- **Subscription Tiers**: ✓ Defined but not fully integrated

### Existing Tier System
**File**: `/backend/lib/subscription-tiers.ts`

Defines tiers:
- **free**: Limited requests/month
- **pro**: Higher limit
- **enterprise**: Unlimited or very high limit

### Database Integration
**File**: `/backend/lib/supabase.ts`

Key functions:
- `canUserMakeRequest(userId)` - Checks usage against tier limit
- `incrementUserUsage(userId)` - Increments monthly counter
- `getUserStats(userId)` - Gets usage info
- `logUsageHistory()` - Logs each request

### Revenue Cat Integration
**File**: `/backend/api/webhooks/revenuecat.ts`

- Webhook endpoint ready for subscription events
- Can update user tier when subscription changes
- Not currently integrated on iOS side

### What's Missing for Full Premium Implementation

1. **iOS StoreKit 2 Integration**
   - No in-app purchase handling yet
   - No paywall UI
   - No subscription management

2. **Premium Paywall**
   - No paywall view
   - No pricing display
   - No purchase flow

3. **Premium Features**
   - All features currently work equally
   - No feature gating based on tier
   - No trial period logic

4. **Receipt Validation**
   - No StoreKit 2 receipt validation
   - No direct App Store receipt handling

---

## 7. Data Models

### Key Models

#### ReplySettings
```swift
struct ReplySettings: Codable {
    var preset: ReplyPreset           // Unified preset system
    var maxLength: Int = 100          // Character limit
    var includeEmojis: Bool = true    // Emoji guidance
    var customPrompt: String?         // Brand voice instructions
    var autoGenerateOnPaste: Bool     // Auto-generate on paste
    
    // Legacy fields (for migration)
    var tone: ReplyTone?
    var style: ReplyStyle?
}
```

#### UserUsageStats
```swift
struct UserUsageStats: Codable {
    let usageCount: Int              // Requests used this month
    let usageLimit: Int              // Limit for tier
    let remainingRequests: Int       // Limit - count
    let resetAt: Int                 // Unix timestamp of reset
    let tier: String                 // "free", "pro", etc.
}
```

#### AuthResponse
```swift
struct AuthResponse: Codable {
    let token: String                // JWT token
    let user: AuthUser
}

struct AuthUser: Codable {
    let id: String                   // User ID from Supabase
    let email: String?
    let name: String?
}
```

#### BackendReplyRequest
```swift
struct BackendReplyRequest: Codable {
    let comment: String
    let deviceId: String             // For rate limiting
    let settings: BackendSettings?
    
    struct BackendSettings: Codable {
        let preset: String?
        let maxLength: Int?
        let includeEmojis: Bool?
        let customPrompt: String?
    }
}
```

---

## 8. Storage & Persistence

### AppGroupStorage
**File**: `/Users/codybontecou/dev/isotech/startups/Instarep.ly/Shared/AppGroupStorage.swift`

**Purpose**: Shared storage between main app and keyboard extension

**Key Methods**:
- `saveAPIKey()`/`getAPIKey()` - Legacy API key storage (deprecate?)
- `saveSettings()`/`getSettings()` - Reply settings
- `saveAuthToken()`/`getAuthToken()` - JWT token
- `getDeviceID()` - Generates/retrieves UUID
- `incrementUsageCount()`/`getUsageCount()` - Local usage counter
- `saveLastReply()` - Recent reply history

**Important**: Uses `group.com.bontecou.InstaReply` App Group ID

### Keychain Storage
Embedded in `AuthService.swift`

**Stores**:
- Auth token (primary secure storage)
- Fallback to AppGroup storage if needed

---

## 9. Key Files Reference

### iOS App Files
| File | Location | Purpose |
|------|----------|---------|
| InstaReplyApp.swift | /App/ | App entry point |
| ContentView.swift | /App/ | Main test UI |
| SettingsView.swift | /App/ | Settings & presets |
| OnboardingView.swift | /App/ | First-time setup |
| KeyboardView.swift | /Keyboard/ | Keyboard extension UI |
| AuthService.swift | /Shared/ | Auth state management |
| OpenAIService.swift | /Shared/ | Reply generation |
| AppGroupStorage.swift | /Shared/ | Cross-app storage |
| Models.swift | /Shared/ | All data models |

### Backend Files
| File | Location | Purpose |
|------|----------|---------|
| auth.ts | /api/ | Apple Sign-In verification |
| generate-reply.ts | /api/ | Reply generation endpoint |
| user-stats.ts | /api/ | Usage stats endpoint |
| revenuecat.ts | /api/webhooks/ | Subscription webhook |
| auth.ts | /lib/ | JWT generation & verification |
| supabase.ts | /lib/ | Database operations |
| subscription-tiers.ts | /lib/ | Tier definitions |

---

## 10. Technology Stack

### iOS
- **Language**: Swift
- **UI Framework**: SwiftUI
- **Auth**: AuthenticationServices (Apple Sign-In)
- **Keyboard**: UITextInputMode + Custom SwiftUI view
- **Storage**: UserDefaults (AppGroup), Keychain
- **Networking**: URLSession

### Backend
- **Runtime**: Node.js (Vercel)
- **Language**: TypeScript
- **Framework**: Vercel Functions
- **Database**: Supabase (PostgreSQL)
- **Auth**: JWT (jose library)
- **APIs**: OpenAI SDK, Apple SignIn verification

### External Services
- **Apple Sign-In**: Authentication
- **OpenAI API**: GPT-4o-mini for reply generation
- **Supabase**: PostgreSQL database + auth
- **Vercel**: Backend hosting
- **Revenue Cat**: Subscription management (ready but not integrated)

---

## 11. Rate Limiting & Usage Limits

### Device-Based Rate Limit (Backend)
- **Limit**: 10 requests per minute
- **Key**: Device ID (UUID or IP)
- **Purpose**: Prevent spam/abuse even with valid auth

### User-Based Usage Limit (Tier-Based)
- **Free Tier**: Limited monthly quota
- **Pro Tier**: Higher monthly quota
- **Enterprise**: Unlimited or very high
- **Reset**: Monthly (configurable)
- **Checked**: Before allowing request in `canUserMakeRequest()`

### Storage
- Usage count tracked in AppGroup storage (local)
- Monthly limit enforced by backend
- Reset timestamp returned with each request

---

## 12. Current Issues & TODOs

From code comments:
1. **AuthService.swift** (line 119): 
   - TODO: Validate token with backend and load user info on app launch

2. **OpenAIService.swift**:
   - `useDirectOpenAI = false` (correct - using backend)
   - No client-side API key required anymore

3. **ReplySettings.swift**:
   - File is deprecated, models moved to Models.swift

4. **AppGroup ID**:
   - Currently: `group.com.bontecou.InstaReply`
   - Needs to match Xcode project configuration

---

## 13. Environment Variables

### Backend (.env)
```
OPENAI_API_KEY=sk-...              # OpenAI API key
SUPABASE_URL=https://...           # Supabase project URL
SUPABASE_KEY=...                   # Supabase anonymous key
APPLE_KEY_ID=...                   # Apple Sign-In verification
APPLE_TEAM_ID=...                  # Apple developer team ID
JWT_SECRET=...                     # Secret for JWT signing
REVENUECAT_API_KEY=...            # Revenue Cat webhook key
```

---

## Summary of Key Insights

1. **Architecture**: Well-structured with clear separation between iOS client and backend
2. **Authentication**: Apple Sign-In fully implemented with JWT tokens
3. **Reply Generation**: Working via backend (no client API key needed)
4. **Storage**: Uses AppGroup for cross-extension communication
5. **Subscription Ready**: Database and backend support tiers, but iOS UI not implemented
6. **Rate Limiting**: Implemented at both device and user levels
7. **Models**: Recently consolidated reply presets (8 options with system prompts)
8. **Missing**: StoreKit 2 integration, paywall UI, feature gating, receipt validation

---

## Next Steps for Premium Implementation

1. Add StoreKit 2 integration for in-app purchases
2. Create paywall UI (premium feature showcase)
3. Implement feature gating based on subscription tier
4. Add Revenue Cat SDK integration
5. Connect subscription status to feature availability
6. Add subscription management UI (manage, restore purchases)
7. Add trial logic and promotional offers
8. Implement receipt validation

