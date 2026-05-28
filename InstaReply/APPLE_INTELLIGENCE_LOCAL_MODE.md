# Apple Intelligence Local Mode

## What changed

- Added `FeatureFlags.useOnDeviceAppleIntelligence` in `Shared/APIConfig.swift` and defaulted it to `true`.
- `LLMService` now generates replies with Apple's FoundationModels framework when running on iOS 26+ with Apple Intelligence available.
- Backend auth, credits/stats fetches, profile sync, StoreKit startup, and paywall links are bypassed in local mode.
- Profiles are persisted locally through App Group storage, so the keyboard and main app share reply styles without the backend.
- Google Sign-In package references and bundled Google config plists were removed.

## Platform constraints

- FoundationModels is available only on iOS 26+, so the app and keyboard extension now require iOS 26.0 as their minimum deployment target.
- Devices must support Apple Intelligence, Apple Intelligence must be enabled, and the local model must be downloaded/ready.
- The keyboard still needs Full Access for clipboard reads, but not for network requests.

## Rollback

1. Set `FeatureFlags.useOnDeviceAppleIntelligence = false` in `Shared/APIConfig.swift`.
2. Re-add Google Sign-In package/config only if backend auth should again support Google login.
3. Re-enable StoreKit/paywall flow by leaving `FeatureFlags.useBackendServices` as `true`.
4. If restoring iOS 18.x support while any FoundationModels import remains, add `#available(iOS 26.0, *)` guards and make `FoundationModels.framework` optional/weak-linked again.
5. Rebuild and test both the app target and keyboard extension.
