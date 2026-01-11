# Subscription Migration Plan

## Launch Prompt

Copy and paste this to start the autonomous migration:

```
Execute the subscription migration plan autonomously.

1. Read SUBSCRIPTION_MIGRATION_PLAN.md and subscription-migration-progress.json
2. Execute ALL pending features sequentially without stopping
3. For each feature: implement → verify build → update progress JSON → commit → continue
4. Self-heal any errors (build failures, missing files, import errors)
5. Stop only when all features are completed or an unresolvable external blocker is hit

Begin now.
```

---

## Overview

This plan migrates InstaRep.ly from a token/credit-based payment system to a monthly subscription model with a free trial. It follows the [Anthropic long-running agent framework](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents) for reliable multi-session implementation.

**Key Changes:**
- Remove all credit/token tracking
- Remove user accounts (use anonymous device IDs)
- Implement StoreKit 2 subscriptions with free trial
- Simplify backend to single subscription check

---

## Agent Instructions

### Execution Mode: Fully Autonomous

This migration runs **without human intervention**. Execute all features sequentially until every feature has `"status": "completed"`.

### Startup Routine (Once at Beginning)

1. **Read this plan file** to understand the full scope
2. **Read `subscription-migration-progress.json`** to see current state
3. **Run `git log --oneline -10`** to see recent commits
4. **Run the build** to verify the app compiles: use `mcp__XcodeBuildMCP__build_sim`
5. **Begin with the first `"status": "pending"` feature**

### Per-Feature Routine

For EACH feature, follow this loop:

1. **Mark feature as `"in_progress"`** in progress JSON
2. **Implement the feature** as described
3. **Verify the build passes** - if it fails, fix before continuing
4. **Mark feature as `"completed"`** in progress JSON
5. **Commit changes** with message: `feat(subscription): [FEATURE-ID] - [feature name]`
6. **Immediately proceed to next pending feature**

### Completion Condition

Stop ONLY when:
- All features have `"status": "completed"`, OR
- A blocker cannot be resolved autonomously (document in session_notes and mark as "blocked")

### Critical Rules

- **NEVER modify .pbxproj files** - Create Swift files, add to Xcode manually
- **ALWAYS verify builds pass** before marking complete
- **NEVER delete the progress JSON file**
- **NEVER remove or skip features** - all must be completed
- **Self-heal on errors** - If build fails, diagnose and fix before continuing
- **Batch commits by feature** - One commit per completed feature

---

## Progress Tracking File

Create this file at project root: `subscription-migration-progress.json`

```json
{
  "migration_version": "1.0",
  "started_at": null,
  "completed_at": null,
  "current_phase": null,
  "session_count": 0,
  "features": [
    {
      "id": "INIT-001",
      "phase": "initialization",
      "name": "Create progress tracking file",
      "description": "Initialize the subscription-migration-progress.json file with all features listed",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "File exists and contains valid JSON"
    },
    {
      "id": "INIT-002",
      "phase": "initialization",
      "name": "Create feature branch",
      "description": "Create git branch 'feature/subscription-migration' from main",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "git branch shows feature/subscription-migration as current"
    },
    {
      "id": "DB-001",
      "phase": "database",
      "name": "Create subscriptions table",
      "description": "Create new database table 'subscriptions' with columns: id (UUID), device_id (TEXT, indexed), original_transaction_id (TEXT, unique), product_id (TEXT), expires_at (TIMESTAMPTZ), status (TEXT with CHECK constraint for 'active'|'expired'|'revoked'), created_at (TIMESTAMPTZ), updated_at (TIMESTAMPTZ). Add indexes on device_id and expires_at.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Run SQL query to verify table exists with correct schema",
      "files": ["backend/supabase/migrations/YYYYMMDD_create_subscriptions.sql"]
    },
    {
      "id": "BE-001",
      "phase": "backend",
      "name": "Create subscription-system.ts",
      "description": "Create new file backend/lib/subscription-system.ts with functions: isSubscriptionActive(deviceId) returns Promise<boolean>, upsertSubscription(deviceId, originalTransactionId, productId, expiresAt) returns Promise<void>, expireSubscription(originalTransactionId) returns Promise<void>. Use Supabase client for database queries.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "File exists, TypeScript compiles without errors",
      "files": ["backend/lib/subscription-system.ts"]
    },
    {
      "id": "BE-002",
      "phase": "backend",
      "name": "Create Apple JWS verification utility",
      "description": "Create backend/lib/apple-verification.ts with function verifyAppleJWS(jwsToken) that verifies StoreKit 2 JWS tokens using Apple's public keys from https://appleid.apple.com/auth/keys. Return decoded transaction payload on success, throw on invalid signature. Handle both production and sandbox environments.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "TypeScript compiles, function signature matches spec",
      "files": ["backend/lib/apple-verification.ts"]
    },
    {
      "id": "BE-003",
      "phase": "backend",
      "name": "Create verify-subscription endpoint",
      "description": "Create POST /api/verify-subscription endpoint in backend/api/verify-subscription.ts. Accept body: {deviceId: string, transactionJWS: string}. Verify JWS with Apple, validate bundle ID matches 'com.isotech.InstaReply', extract expiration date, call upsertSubscription(), return {success: true, expiresAt: ISO string}. Return 400 for invalid requests.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Endpoint responds to POST requests, rejects invalid JWS",
      "files": ["backend/api/verify-subscription.ts"]
    },
    {
      "id": "BE-004",
      "phase": "backend",
      "name": "Create subscription-webhook endpoint",
      "description": "Create POST /api/subscription-webhook endpoint for App Store Server Notifications V2. Handle notification types: SUBSCRIBED, DID_RENEW (call upsertSubscription), EXPIRED, DID_FAIL_TO_RENEW, REVOKE, REFUND (call expireSubscription). Verify signed payload from Apple. Return 200 on success.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Endpoint exists and handles POST requests",
      "files": ["backend/api/subscription-webhook.ts"]
    },
    {
      "id": "BE-005",
      "phase": "backend",
      "name": "Modify generate-reply.ts for subscription check",
      "description": "Modify backend/api/generate-reply.ts: Remove all credit checking logic (checkUserCredits, deductCredit calls). Add X-Device-ID header extraction. Call isSubscriptionActive(deviceId). If false, return 402 with {error: 'subscription_required', message: 'Subscribe to generate replies'}. If true, proceed with OpenAI generation without any deduction. Keep existing OpenAI integration intact.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Endpoint returns 402 for unsubscribed device, 200 for subscribed device",
      "files": ["backend/api/generate-reply.ts"]
    },
    {
      "id": "BE-006",
      "phase": "backend",
      "name": "Delete deprecated backend files",
      "description": "Delete the following files that are no longer needed: backend/lib/credit-system.ts, backend/api/credit-purchase.ts, backend/api/user-stats.ts, backend/api/login.ts (if exists), backend/api/register.ts (if exists), backend/api/refresh.ts (if exists). Verify no imports reference these files.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Files deleted, backend still compiles/runs",
      "files_to_delete": [
        "backend/lib/credit-system.ts",
        "backend/api/credit-purchase.ts",
        "backend/api/user-stats.ts"
      ]
    },
    {
      "id": "IOS-001",
      "phase": "ios_core",
      "name": "Create DeviceIdentity.swift",
      "description": "Create InstaReply/Shared/DeviceIdentity.swift. Implement singleton class DeviceIdentity with: static let shared, private keychainKey = 'com.instarep.deviceId', computed property deviceId: String that returns existing ID from Keychain or generates new UUID and saves it. Use Security framework for Keychain access. Ensure ID persists across app reinstalls.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "File compiles, deviceId returns consistent value across calls",
      "files": ["InstaReply/Shared/DeviceIdentity.swift"],
      "manual_step": "Add file to Xcode project in Shared group"
    },
    {
      "id": "IOS-002",
      "phase": "ios_core",
      "name": "Create APIClient.swift",
      "description": "Create InstaReply/Shared/APIClient.swift. Implement singleton APIClient with: baseURL property, generic post<T: Decodable>(path, body) async throws -> T method. Add X-Device-ID header from DeviceIdentity.shared.deviceId to all requests. Handle response codes: 200-299 success, 402 throws APIError.notSubscribed, others throw APIError.serverError(code). Define APIError enum with cases: invalidResponse, notSubscribed, serverError(Int).",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "File compiles without errors",
      "files": ["InstaReply/Shared/APIClient.swift"],
      "manual_step": "Add file to Xcode project in Shared group"
    },
    {
      "id": "IOS-003",
      "phase": "ios_core",
      "name": "Create SubscriptionService.swift",
      "description": "Create InstaReply/InstaReply/SubscriptionService.swift. Implement @MainActor ObservableObject singleton with: @Published isSubscribed: Bool, @Published products: [Product], productIds = ['premium_monthly', 'premium_yearly']. Methods: loadProducts() async, checkEntitlements() async (iterate Transaction.currentEntitlements), purchase(Product) async throws, restore() async throws, syncWithBackend(Transaction) async (POST to /api/verify-subscription), listenForTransactions() (Task listening to Transaction.updates).",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "File compiles, imports StoreKit correctly",
      "files": ["InstaReply/InstaReply/SubscriptionService.swift"],
      "manual_step": "Add file to Xcode project"
    },
    {
      "id": "IOS-004",
      "phase": "ios_core",
      "name": "Create SubscriptionStatus model",
      "description": "Add to InstaReply/Shared/Models.swift a new struct SubscriptionStatus: Codable with properties: isActive: Bool, expiresAt: Date?, productId: String?. Remove or comment out UserUsageStats struct (keep for reference during migration but mark deprecated).",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Models.swift compiles",
      "files": ["InstaReply/Shared/Models.swift"]
    },
    {
      "id": "IOS-005",
      "phase": "ios_ui",
      "name": "Rewrite PaywallView.swift for subscriptions",
      "description": "Completely rewrite InstaReply/InstaReply/PaywallView.swift. Remove all credit pack UI. New UI: Title 'Unlimited Replies', subtitle about AI replies. ForEach over SubscriptionService.shared.products showing monthly/yearly options with Apple's localized pricing. Purchase button calls subscription.purchase(product). Restore purchases button calls subscription.restore(). Add Terms and Privacy links at bottom. Show loading state during purchase. Dismiss on successful purchase.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "View compiles and displays products (test in simulator)",
      "files": ["InstaReply/InstaReply/PaywallView.swift"]
    },
    {
      "id": "IOS-006",
      "phase": "ios_ui",
      "name": "Replace StatisticsCard in ContentView.swift",
      "description": "In InstaReply/InstaReply/ContentView.swift, replace the entire StatisticsCard view with a new SubscriptionCard view. If subscribed: show 'Premium' badge with checkmark.seal.fill icon in green, 'Manage Subscription' button linking to App Store subscriptions URL. If not subscribed: show 'Free Plan' text, 'Upgrade to Premium' button that opens PaywallView sheet. Remove all credit balance display, daily free tracking, and reset time display.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "ContentView compiles and shows correct subscription state",
      "files": ["InstaReply/InstaReply/ContentView.swift"]
    },
    {
      "id": "IOS-007",
      "phase": "ios_ui",
      "name": "Update KeyboardView.swift error handling",
      "description": "In InstaReplyKeyboard/KeyboardView.swift: Replace @State showInsufficientCreditsError with @State showSubscriptionRequired. In generateReply() function, catch APIError.notSubscribed and set showSubscriptionRequired = true. Replace the insufficient credits modal with subscription required modal: star.circle.fill icon, 'Subscribe to Continue' title, 'Get unlimited AI replies with Premium' subtitle, 'View Plans' button that opens instarep://premium URL.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "KeyboardView compiles, modal displays correctly",
      "files": ["InstaReplyKeyboard/KeyboardView.swift"]
    },
    {
      "id": "IOS-008",
      "phase": "ios_ui",
      "name": "Update InstaReplyApp.swift initialization",
      "description": "Modify InstaReply/InstaReply/InstaReplyApp.swift: In init(), call SubscriptionService.shared.listenForTransactions(). In body's WindowGroup, add .task modifier that awaits SubscriptionService.shared.loadProducts() and SubscriptionService.shared.checkEntitlements(). Remove any auth-related initialization code.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "App launches without crashes",
      "files": ["InstaReply/InstaReply/InstaReplyApp.swift"]
    },
    {
      "id": "IOS-009",
      "phase": "ios_core",
      "name": "Update OpenAIService.swift for new API client",
      "description": "Modify InstaReply/Shared/OpenAIService.swift: Replace existing HTTP request logic with calls to APIClient.shared. Update error handling to use APIError cases. Remove JWT token handling - requests now use X-Device-ID header automatically from APIClient. Keep the OpenAI response parsing logic intact.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "OpenAIService compiles and uses APIClient",
      "files": ["InstaReply/Shared/OpenAIService.swift"]
    },
    {
      "id": "IOS-010",
      "phase": "ios_cleanup",
      "name": "Delete deprecated iOS files",
      "description": "Delete the following files that are no longer needed: InstaReply/InstaReply/AuthService.swift, InstaReply/Shared/TokenManager.swift, InstaReply/InstaReply/StoreKitService.swift (replaced by SubscriptionService). Remove these files from Xcode project. Fix any resulting import errors in other files.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Project compiles after file removal",
      "files_to_delete": [
        "InstaReply/InstaReply/AuthService.swift",
        "InstaReply/Shared/TokenManager.swift",
        "InstaReply/InstaReply/StoreKitService.swift"
      ],
      "manual_step": "Remove files from Xcode project navigator"
    },
    {
      "id": "IOS-011",
      "phase": "ios_cleanup",
      "name": "Clean up AppGroupStorage.swift",
      "description": "Modify InstaReply/Shared/AppGroupStorage.swift: Remove all auth token methods (saveAuthToken, getAuthToken, hasAuthToken, saveRefreshToken, getRefreshToken, saveTokenExpiration). Keep only device-related storage if any. Remove token cache properties and locks. File should be significantly smaller.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "AppGroupStorage compiles, no unused token methods",
      "files": ["InstaReply/Shared/AppGroupStorage.swift"]
    },
    {
      "id": "IOS-012",
      "phase": "ios_cleanup",
      "name": "Remove UserUsageStats references",
      "description": "Search entire iOS codebase for references to UserUsageStats, creditBalance, dailyFreeUsed, dailyFreeLimit, dailyFreeRemaining, totalCreditsAvailable. Remove or replace all occurrences. This includes ContentView stats fetching, any caching logic, and notification observers for credit updates.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "No references to old credit system remain, project compiles",
      "files": ["multiple"]
    },
    {
      "id": "TEST-001",
      "phase": "testing",
      "name": "Test subscription purchase flow in sandbox",
      "description": "Configure App Store Connect sandbox tester account. Test complete flow: 1) Fresh app install, 2) Device ID generated, 3) Paywall displays products, 4) Purchase subscription (sandbox), 5) Backend receives and validates receipt, 6) App shows subscribed state, 7) Generate reply succeeds. Document any issues found.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Full purchase flow works end-to-end in sandbox"
    },
    {
      "id": "TEST-002",
      "phase": "testing",
      "name": "Test subscription restore flow",
      "description": "Test restore purchases: 1) Uninstall app, 2) Reinstall app, 3) New device ID generated, 4) Tap 'Restore Purchases', 5) Previous subscription restored, 6) Backend updates subscription with new device ID, 7) App shows subscribed state.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Restore flow works, subscription transfers to new device ID"
    },
    {
      "id": "TEST-003",
      "phase": "testing",
      "name": "Test unsubscribed user flow",
      "description": "Test flow for users without subscription: 1) Fresh install without purchasing, 2) Attempt to generate reply, 3) Backend returns 402, 4) App shows 'Subscribe to Continue' modal, 5) Tapping 'View Plans' opens paywall.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Unsubscribed users see appropriate paywall, cannot generate replies"
    },
    {
      "id": "FINAL-001",
      "phase": "finalization",
      "name": "Update CLAUDE.md with new architecture",
      "description": "Update project CLAUDE.md to document new subscription-based architecture. Remove references to credits/tokens. Document: DeviceIdentity for anonymous auth, SubscriptionService for StoreKit, X-Device-ID header for API requests, subscription check in generate-reply endpoint.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "CLAUDE.md accurately reflects new architecture",
      "files": ["CLAUDE.md"]
    },
    {
      "id": "FINAL-002",
      "phase": "finalization",
      "name": "Create PR for subscription migration",
      "description": "Create pull request from feature/subscription-migration to main. PR description should include: Summary of changes, list of deleted files, list of new files, testing notes, App Store Connect setup requirements (subscription products, server notifications URL).",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "PR created with comprehensive description"
    },
    {
      "id": "FINAL-003",
      "phase": "finalization",
      "name": "Document App Store Connect setup",
      "description": "Create APPSTORE_SETUP.md with instructions for: 1) Creating subscription group 'Premium Access', 2) Creating products premium_monthly and premium_yearly, 3) Configuring 7-day free trial on both, 4) Setting App Store Server Notifications V2 URL to /api/subscription-webhook, 5) Creating sandbox tester accounts.",
      "status": "pending",
      "completed_at": null,
      "session_notes": null,
      "verification": "Setup document is complete and accurate",
      "files": ["APPSTORE_SETUP.md"]
    }
  ],
  "session_log": []
}
```

---

## Phase Descriptions

### Phase: Initialization
Set up tracking, create feature branch. Must complete before any code changes.

### Phase: Database
Create new subscriptions table. Backend depends on this.

### Phase: Backend
Implement subscription system, endpoints, modify generate-reply. Can proceed independently of iOS once database is ready.

### Phase: iOS Core
Create foundational Swift files (DeviceIdentity, APIClient, SubscriptionService). Required before UI changes.

### Phase: iOS UI
Update all user-facing views for subscription model.

### Phase: iOS Cleanup
Remove deprecated files and references.

### Phase: Testing
End-to-end verification of all flows.

### Phase: Finalization
Documentation and PR creation.

---

## Dependency Graph

```
INIT-001 ─┬─► INIT-002 ─► DB-001 ─┬─► BE-001 ─► BE-002 ─► BE-003 ─► BE-004
          │                       │
          │                       └─► BE-005 ─► BE-006
          │
          └─► IOS-001 ─► IOS-002 ─► IOS-003 ─► IOS-004
                                        │
                                        ▼
                    ┌───────────────────┴───────────────────┐
                    │                                       │
                    ▼                                       ▼
              IOS-005 ─► IOS-006 ─► IOS-007 ─► IOS-008    IOS-009
                                        │                   │
                                        └─────────┬─────────┘
                                                  ▼
                                            IOS-010 ─► IOS-011 ─► IOS-012
                                                  │
                                                  ▼
                                    TEST-001 ─► TEST-002 ─► TEST-003
                                                  │
                                                  ▼
                                    FINAL-001 ─► FINAL-002 ─► FINAL-003
```

---

## File Reference

### Files to Create
| File | Phase | Description |
|------|-------|-------------|
| `subscription-migration-progress.json` | INIT | Progress tracking |
| `backend/supabase/migrations/*_create_subscriptions.sql` | DB | Database schema |
| `backend/lib/subscription-system.ts` | BE | Subscription logic |
| `backend/lib/apple-verification.ts` | BE | JWS verification |
| `backend/api/verify-subscription.ts` | BE | Receipt validation endpoint |
| `backend/api/subscription-webhook.ts` | BE | App Store notifications |
| `InstaReply/Shared/DeviceIdentity.swift` | IOS | Anonymous device ID |
| `InstaReply/Shared/APIClient.swift` | IOS | HTTP client |
| `InstaReply/InstaReply/SubscriptionService.swift` | IOS | StoreKit 2 manager |
| `APPSTORE_SETUP.md` | FINAL | Setup instructions |

### Files to Modify
| File | Phase | Changes |
|------|-------|---------|
| `backend/api/generate-reply.ts` | BE | Replace credit check with subscription check |
| `InstaReply/Shared/Models.swift` | IOS | Add SubscriptionStatus, deprecate UserUsageStats |
| `InstaReply/InstaReply/PaywallView.swift` | IOS | Complete rewrite for subscriptions |
| `InstaReply/InstaReply/ContentView.swift` | IOS | Replace StatisticsCard |
| `InstaReplyKeyboard/KeyboardView.swift` | IOS | Update error handling |
| `InstaReply/InstaReply/InstaReplyApp.swift` | IOS | Initialize SubscriptionService |
| `InstaReply/Shared/OpenAIService.swift` | IOS | Use APIClient |
| `InstaReply/Shared/AppGroupStorage.swift` | IOS | Remove token methods |
| `CLAUDE.md` | FINAL | Document new architecture |

### Files to Delete
| File | Phase | Reason |
|------|-------|--------|
| `backend/lib/credit-system.ts` | BE | No credits |
| `backend/api/credit-purchase.ts` | BE | No credit purchases |
| `backend/api/user-stats.ts` | BE | No usage stats |
| `InstaReply/InstaReply/AuthService.swift` | IOS | No accounts |
| `InstaReply/Shared/TokenManager.swift` | IOS | No JWT tokens |
| `InstaReply/InstaReply/StoreKitService.swift` | IOS | Replaced by SubscriptionService |

---

## Verification Commands

```bash
# Check iOS build
# Use: mcp__XcodeBuildMCP__build_sim

# Check backend (if using local dev)
cd backend && npm run build

# Verify no credit references remain in iOS
grep -r "creditBalance\|dailyFree\|UserUsageStats" InstaReply/

# Verify no auth references remain
grep -r "AuthService\|TokenManager\|refreshToken" InstaReply/

# Check git status
git status

# View progress
cat subscription-migration-progress.json | jq '.features[] | select(.status == "pending") | .id'
```

---

## Autonomous Recovery Procedures

The agent must self-heal without human intervention.

### If Build Fails
1. Read the error message carefully
2. Identify the file and line causing the issue
3. Fix the error (missing import, typo, type mismatch, etc.)
4. Re-run build
5. Repeat until build passes
6. Do NOT mark feature complete until build succeeds

### If a File Cannot Be Found
1. Use Glob to search for the file with variations
2. Check if file path in feature description needs adjustment
3. If file truly doesn't exist and should, create it
4. If file was already deleted, skip the deletion step

### If an Import Fails After Deletion
1. Search codebase for remaining references to deleted file
2. Remove or replace those references
3. Re-run build

### If Backend Code Fails to Compile
1. Check for missing dependencies in package.json
2. Verify TypeScript types are correct
3. Run `npm install` if dependencies are missing

### If Feature Has External Dependency (App Store Connect)
1. Mark feature as "blocked" with reason: "Requires App Store Connect configuration"
2. Add to session_notes: specific steps needed
3. Continue to next feature that doesn't have external dependency

### If Progress JSON is Corrupted
1. Run `git log --oneline` to find last good commit
2. Restore with `git checkout <commit> -- subscription-migration-progress.json`
3. Scan completed git commits to determine true state
4. Update JSON to match actual completion state
5. Continue execution

---

## App Store Connect Setup Checklist

Required before testing (document in APPSTORE_SETUP.md):

- [ ] Create Subscription Group: "Premium Access"
- [ ] Create Product: `premium_monthly`
  - Price: $X.99/month
  - Free trial: 7 days
- [ ] Create Product: `premium_yearly`
  - Price: $XX.99/year
  - Free trial: 7 days
- [ ] Configure App Store Server Notifications V2
  - URL: https://your-api.com/api/subscription-webhook
  - Version: V2
- [ ] Create Sandbox Tester Account
- [ ] Add tester to TestFlight (optional)

---

## Success Criteria

Migration is complete when:

1. All features in progress JSON have `"status": "completed"`
2. iOS app builds without warnings related to deprecated code
3. Backend has no references to credits or tokens
4. User can: install app → subscribe → generate unlimited replies
5. User can: restore purchase on new device
6. Unsubscribed user sees paywall when attempting generation
7. PR is created and ready for review
8. App Store Connect is configured for subscription products
