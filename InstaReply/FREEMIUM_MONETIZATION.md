# Freemium Monetization

## What changed

Instarep.ly now uses a freemium model:

- 20 successful reply generations are free.
- After the free limit, generation is blocked until the user buys the one-time unlimited unlock.
- StoreKit product ID: `com.bontecou.InstaReply.unlimited`
- Intended App Store price: `$9.99`
- Product type: non-consumable in-app purchase.

## Anti-reinstall bypass

The free-generation counter and unlimited entitlement are stored in the iOS Keychain using the shared access group:

```text
$(DEVELOPMENT_TEAM).com.bontecou.InstaReply
```

Both the app and keyboard extension include this Keychain Sharing entitlement. Keychain data normally survives deleting and reinstalling the app, so reinstalling does not reset the 20 free generations. The App Group still mirrors state for UI/debugging, but Keychain is the source of truth.

## Files involved

- `Shared/FreemiumAccessManager.swift` gates generation and stores state in Keychain.
- `Shared/LLMService.swift` validates access before generation and increments the counter only after a successful reply.
- `InstaReply/PurchaseManager.swift` handles StoreKit 2 purchase, restore, and transaction updates.
- `InstaReply/PaywallView.swift` presents the one-time unlock UI.
- `InstaReplyKeyboard/KeyboardView.swift` opens `instarep://unlock` when the limit is reached from the keyboard.

## App Store Connect setup

Create a non-consumable in-app purchase:

```text
Product ID: com.bontecou.InstaReply.unlimited
Price: $9.99
Display name: Unlimited Replies
```

Submit the IAP with the app version that includes this code.

## Rollback

To disable monetization quickly:

1. Remove the `FreemiumAccessManager.shared.validateCanGenerate()` and `recordSuccessfulGeneration()` calls from `Shared/LLMService.swift`.
2. Remove the paywall surfaces from `ContentView.swift`, `SettingsView.swift`, and `KeyboardView.swift`.
3. Leave Keychain entitlements in place unless you are sure no future version needs to restore existing unlocks.
