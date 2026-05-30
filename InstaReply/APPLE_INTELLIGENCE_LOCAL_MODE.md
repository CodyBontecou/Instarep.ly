# Apple Intelligence Local Mode

## Current architecture

Instarep.ly is now local-only:

- Reply generation uses Apple's FoundationModels framework / Apple Intelligence on device.
- Profiles, reply settings, language selection, and usage counts are stored locally in the App Group so the main app and keyboard share them.
- The iOS client no longer has backend auth, token refresh, remote profile sync, credits, StoreKit purchases, paywalls, or third-party LLM provider selection.
- Backend source, Cloudflare/Vercel deployment configuration, Supabase/MCP setup, and Node package manifests were removed from the repository.

## Platform constraints

- FoundationModels is available only on iOS 26+, so the app and keyboard extension require iOS 26.0 as their minimum deployment target.
- Devices must support Apple Intelligence, Apple Intelligence must be enabled, and the local model must be downloaded/ready.
- The keyboard still needs Full Access for clipboard reads. It no longer needs Full Access for network requests because generation is local.

## What to test

1. Build both the app and keyboard extension on iOS 26.
2. Confirm the main app can generate a reply from the test box.
3. Confirm the keyboard can read clipboard text and insert a generated reply.
4. Confirm profile creation/edit/delete/default selection works from the main app and is visible in the keyboard.
5. Confirm settings no longer show sign-in, account deletion, paywall, credits, StoreKit, or third-party model options.

## Reintroducing a backend

A backend is no longer kept behind a feature flag. Reintroducing remote services would require adding new backend source/deployment config and new client networking/auth code from scratch or from git history.
