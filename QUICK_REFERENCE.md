# Instarep.ly - Quick Reference Guide

## File Locations (Copy-Paste Ready)

### iOS App Core Files
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/App/InstaReplyApp.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/App/ContentView.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/App/SettingsView.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/App/OnboardingView.swift
```

### Shared Services (Used by both App and Keyboard)
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/Shared/Models.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/Shared/OpenAIService.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/Shared/AppGroupStorage.swift
```

### Keyboard Extension
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/Keyboard/KeyboardView.swift
/Users/codybontecou/dev/isotech/startups/Instarep.ly/Keyboard/KeyboardViewController.swift
```

### Backend API Endpoints
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/api/auth.ts
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/api/generate-reply.ts
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/api/user-stats.ts
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/api/webhooks/revenuecat.ts
```

### Backend Libraries
```
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/lib/auth.ts
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/lib/supabase.ts
/Users/codybontecou/dev/isotech/startups/Instarep.ly/backend/lib/subscription-tiers.ts
```

---

## API Endpoints Summary

### Authentication
```
POST /api/auth
Request: { identityToken: string }
Response: { token: string, user: { id, email, name } }
Error: 401, 500
```

### Generate Reply
```
POST /api/generate-reply
Headers: Authorization: Bearer {jwt_token}
Request: {
  comment: string,
  deviceId: string,
  settings: {
    preset?: string,
    maxLength?: number,
    includeEmojis?: boolean,
    customPrompt?: string
  }
}
Response: {
  reply: string,
  usage: { promptTokens, completionTokens, totalTokens },
  userUsage: { remainingRequests, resetAt }
}
Error: 401 (auth), 429 (rate limit), 500
```

### User Stats
```
GET /api/user-stats
Headers: Authorization: Bearer {jwt_token}
Response: {
  usage: {
    usageCount: number,
    usageLimit: number,
    remainingRequests: number,
    resetAt: number (unix timestamp),
    tier: string ("free" | "pro" | "enterprise")
  }
}
Error: 401, 404, 500
```

---

## Data Models at a Glance

### ReplyPreset Enum (8 options)
1. professionalBrief
2. professionalDetailed
3. friendlyConversational
4. friendlyBrief
5. enthusiasticEngaging
6. casualWitty
7. casualBrief
8. warmSupportive

### ReplySettings
- `preset: ReplyPreset` - Which style to use
- `maxLength: Int` - Character limit (50-280)
- `includeEmojis: Bool` - Whether to use emojis
- `customPrompt: String?` - Custom brand voice
- `autoGenerateOnPaste: Bool` - Auto-generate on clipboard

### UserUsageStats
- `usageCount: Int` - Requests used this month
- `usageLimit: Int` - Tier limit
- `remainingRequests: Int` - Limit - count
- `resetAt: Int` - Unix timestamp of monthly reset
- `tier: String` - "free", "pro", "enterprise"

---

## Key Functions/Methods

### AuthService (Shared)
```swift
func authenticateWithBackend(identityToken: String) async throws -> AuthResponse
func signOut()
func getUserStats() async throws -> UserUsageStats
func refreshAuthenticationStatus()
```

### OpenAIService (Shared)
```swift
func generateReply(for comment: String, settings: ReplySettings? = nil) async throws -> String
func validateAPIKey(_ apiKey: String) async throws -> Bool
```

### AppGroupStorage (Shared)
```swift
func saveSettings(_ settings: ReplySettings)
func getSettings() -> ReplySettings
func saveAuthToken(_ token: String)
func getAuthToken() -> String?
func incrementUsageCount()
func getUsageCount() -> Int
func getDeviceID() -> String
```

### Backend Functions

#### auth.ts (verifyAppleToken, generateJWT, getOrCreateUser)
```ts
verifyAppleToken(identityToken: string): Promise<{ userId, email }>
generateJWT(userId: string): string
getOrCreateUser(userId: string, email?: string): Promise<User>
getUserStats(userId: string): Promise<UserUsageStats>
```

#### supabase.ts
```ts
canUserMakeRequest(userId: string): Promise<{ allowed, usageLimit, resetAt }>
incrementUserUsage(userId: string): Promise<void>
getUserStats(userId: string): Promise<UserUsageStats>
logUsageHistory(record: UsageLog): Promise<void>
```

---

## Common Tasks

### To Modify Reply Generation
1. Edit system prompts: `Models.swift` (ReplyPreset enum)
2. Change model: `OpenAIService.swift` (line 143)
3. Adjust constraints: `Models.swift` (ReplySettings)
4. Update backend: `backend/api/generate-reply.ts` (PRESET_PROMPTS, system prompt building)

### To Add a New Preset
1. Add to `ReplyPreset` enum in `Models.swift`
2. Add description, icon, systemPrompt
3. Add to `PRESET_PROMPTS` in `backend/api/generate-reply.ts`
4. No other changes needed (it uses Codable)

### To Change Rate Limits
1. Device limit: `backend/api/generate-reply.ts` (MAX_REQUESTS_PER_WINDOW)
2. User tier limit: `backend/lib/subscription-tiers.ts`
3. Reset period: `backend/lib/supabase.ts`

### To Implement StoreKit 2 (for premium)
1. Create `SubscriptionService.swift` in Shared
2. Use StoreKit 2 to fetch products and handle purchases
3. Send receipt to backend for validation
4. Update user tier in Supabase via new endpoint
5. Gate features based on `UserUsageStats.tier`

---

## Important Configuration

### App Group ID
Current: `group.com.bontecou.InstaReply`
Location: `AppGroupStorage.swift` (line 14)
Must match: Xcode project signing capabilities

### Backend URL
Current: `https://instareply-backend.vercel.app`
Used in: `OpenAIService.swift`, `AuthService.swift`
Frontend calls: `api/auth`, `api/generate-reply`, `api/user-stats`

### Environment Variables (Backend)
```
OPENAI_API_KEY          - OpenAI API key
SUPABASE_URL            - Supabase project URL
SUPABASE_KEY            - Supabase anonymous key
APPLE_KEY_ID            - Apple Sign-In key ID
APPLE_TEAM_ID           - Apple developer team ID
JWT_SECRET              - Secret for signing JWTs
REVENUECAT_API_KEY      - Revenue Cat webhook key
```

---

## Rate Limiting Details

### Device-Based (1 minute window)
- Limit: 10 requests per minute per device
- Key: Device UUID or IP
- Location: `backend/api/generate-reply.ts` (checkRateLimit function)
- Purpose: Prevent spam/abuse

### User-Based (Monthly)
- Checked: Before each API call
- Limited by: Subscription tier
- Reset: Monthly (date stored in Supabase)
- Enforced: Backend `canUserMakeRequest()` function
- Returned: With each response (remainingRequests)

---

## Testing the Flow

### 1. Test Reply Generation (Authenticated)
```bash
# Get a JWT token first (manual Apple Sign-In needed)
# Then call:
curl -X POST https://instareply-backend.vercel.app/api/generate-reply \
  -H "Authorization: Bearer {jwt_token}" \
  -H "Content-Type: application/json" \
  -d '{
    "comment": "This is awesome!",
    "deviceId": "test-device-123",
    "settings": {
      "preset": "Friendly & Conversational",
      "maxLength": 100,
      "includeEmojis": true
    }
  }'
```

### 2. Test User Stats
```bash
curl -X GET https://instareply-backend.vercel.app/api/user-stats \
  -H "Authorization: Bearer {jwt_token}"
```

### 3. Local Backend Testing
```bash
cd /Users/codybontecou/dev/isotech/startups/Instarep.ly/backend
npm run dev
# Runs on http://localhost:3000
```

---

## Subscription Tier Structure

### Tier Definitions (subscription-tiers.ts)
- **free**: Base tier, limited monthly quota
- **pro**: Premium tier, higher quota
- **enterprise**: Unlimited or very high quota

### Monthly Usage Tracking
- Stored in Supabase `usage_logs` table
- Reset date set in user profile
- Returned in API responses for frontend display

---

## Known Issues & TODOs

1. **Token Refresh**: No refresh token mechanism
   - Current: Tokens valid until expiration
   - Future: Add refresh endpoint to backend

2. **Direct OpenAI API**: Still in code but disabled
   - File: `OpenAIService.swift` (line 24)
   - Setting: `useDirectOpenAI = false`
   - Can be removed for cleanup

3. **Legacy Fields**: Old tone/style enums still in Models
   - Migration logic exists in `AppGroupStorage.swift`
   - Can be removed after all users migrated

4. **App Group ID**: Hardcoded
   - Consider making configurable
   - Must match Xcode project settings

---

## Debug Commands

### Check Git Status
```bash
cd /Users/codybontecou/dev/isotech/startups/Instarep.ly
git status
git log --oneline | head -10
```

### View Backend Environment
```bash
cd /Users/codybontecou/dev/isotech/startups/Instarep.ly/backend
cat .env
```

### Build & Run Backend Locally
```bash
cd /Users/codybontecou/dev/isotech/startups/Instarep.ly/backend
npm install
npm run dev
# Visit http://localhost:3000/api/auth
```

---

## Next Implementation Focus

For premium/subscription integration:
1. Create `SubscriptionService.swift` (StoreKit 2)
2. Create `PaywallView.swift` (UI)
3. Update `SettingsView.swift` to show tier & manage
4. Add tier check before showing feature limits
5. Integrate Revenue Cat webhook (already in backend)
6. Add receipt validation endpoint

