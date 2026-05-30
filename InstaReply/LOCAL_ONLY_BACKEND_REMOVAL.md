# Local-Only Backend Removal

## What changed

- Removed the Vercel and Cloudflare backend source trees and deployment/package files.
- Removed client-side backend integration: auth views/service, token/keychain helpers, API client/config, credit/paywall/StoreKit purchase flow, backend stats, and remote profile sync.
- Simplified the app to local Apple Intelligence reply generation using FoundationModels.
- Kept profiles local in App Group storage so the main app and keyboard continue to share profile settings.

## User-visible behavior

- No sign-in is required.
- No credits, premium paywall, or purchases are shown.
- AI model settings now show only Apple Intelligence.
- Keyboard generation works without backend network calls.

## Rollback / reintroduction

There is no remaining backend feature flag. To restore backend behavior, recover the removed backend/client files from git history and re-add auth, API config/client, token lifecycle, StoreKit/paywall code, remote profile sync, and deployment configuration intentionally.
