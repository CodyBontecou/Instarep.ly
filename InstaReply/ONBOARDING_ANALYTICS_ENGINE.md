# Onboarding Analytics Engine

Date: 2026-05-30

## What changed

Instarep.ly now has a Health.md-style onboarding analytics engine:

- Offline-safe Swift analytics client in `Shared/Analytics/` with a persisted queue, stable anonymous install ID, DEBUG opt-in, and Cloudflare transport.
- Privacy-safe typed event model for onboarding, keyboard setup, generation, quota, paywall, purchase, and restore funnel events.
- Instrumentation in onboarding, paywall, StoreKit purchase/restore flows, app reply generation, and keyboard reply generation.
- Cloudflare Worker + D1 ingestion endpoint under `worker/onboarding-analytics/` with schema validation and tests.

## Privacy guardrails

Allowed analytics values are coarse: app version/build, onboarding step IDs, generation surface, free-generation counts, paywall context, product ID, purchase outcome, permission status, and coarse error category.

The client and worker deliberately reject or omit user content: clipboard text, generated replies, profile names, custom prompts, language selections, URLs, paths, IPs, user agents, and device names.

## Runtime behavior

- DEBUG builds do not send analytics unless `ONBOARDING_ANALYTICS_ENABLED=1` is set.
- Release builds default to `https://instareply-onboarding-analytics.costream.workers.dev/v1/events`.
- Failed sends never block user flows; payloads remain queued and retry later.
- The app and keyboard share the analytics queue/install ID via the existing App Group defaults.

## Deployment

Deployed on 2026-05-30:

- Worker: `instareply-onboarding-analytics`
- Endpoint: `https://instareply-onboarding-analytics.costream.workers.dev`
- D1 database: `instareply-onboarding-analytics`
- D1 database ID: `d40d509a-207d-4363-a682-46602eb25040`
- Worker version ID: `82f372db-78c5-4955-b53d-4c73cd0a2e19`

Remote migration `0001_onboarding_events.sql` was applied successfully.

## Validation

Ran:

```bash
cd worker/onboarding-analytics && npm test
cd worker/onboarding-analytics && npm install && npm run typecheck
cd InstaReply && xcodebuild -project InstaReply.xcodeproj -scheme InstaReply -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
cd worker/onboarding-analytics && npx wrangler d1 migrations apply instareply-onboarding-analytics --remote
cd worker/onboarding-analytics && npx wrangler deploy
curl -sS --max-time 15 https://instareply-onboarding-analytics.costream.workers.dev/health
```

All passed.

## Rollback steps

1. Remove `InstaReply/Shared/Analytics/`.
2. Revert analytics references in:
   - `InstaReply/Shared/LLMService.swift`
   - `InstaReply/InstaReply/OnboardingView.swift`
   - `InstaReply/InstaReply/PaywallView.swift`
   - `InstaReply/InstaReply/PurchaseManager.swift`
   - `InstaReply/InstaReply/ContentView.swift`
   - `InstaReply/InstaReplyKeyboard/KeyboardView.swift`
3. Remove Analytics file references from `InstaReply/InstaReply.xcodeproj/project.pbxproj`.
4. Remove `worker/onboarding-analytics/` if the Cloudflare worker is not wanted.
