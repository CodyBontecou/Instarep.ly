# Instarep.ly

> **An on-device Apple Intelligence keyboard that helps you reply faster without sending comments to a backend.**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-iOS%2026%2B-lightgrey)](#tech-stack)
[![Swift](https://img.shields.io/badge/swift-5-orange)](#tech-stack)

Instarep.ly is a custom iOS keyboard for creators, community managers, and anyone who answers a lot of messages. Copy a comment, switch to the Instarep.ly keyboard, tap **Generate**, and get a polished reply from Apple's on-device FoundationModels / Apple Intelligence stack. No accounts. No backend. No third-party LLM calls. Your profiles, settings, copied text, and generated replies stay on device.

**[🌐 instarep.ly](https://isolated.tech/instareply)** · **[📚 Docs](#documentation)** · **[🐛 Issues](https://github.com/CodyBontecou/Instarep.ly/issues)** · **[💬 Discord](https://discord.gg/jNRWSSSz4N)** · **[⭐ Star this repo](https://github.com/CodyBontecou/Instarep.ly)**

## Screenshots

<table>
  <tr>
    <td align="center"><img src="InstaReply/fastlane/screenshots/asc-pull/APP_IPHONE_65/01_0727d366-154f-4213-9344-181fe39d6870_6_1-Frame-en-1.jpg" alt="Type faster, reply smarter" width="260"></td>
    <td align="center"><img src="InstaReply/fastlane/screenshots/asc-pull/APP_IPHONE_65/02_93e5ef46-a5be-4596-a015-d83d3dfe95e6_6_1-Frame-en-2.jpg" alt="Profiles for every reply style" width="260"></td>
    <td align="center"><img src="InstaReply/fastlane/screenshots/asc-pull/APP_IPHONE_65/04_4f4f7ecd-95d5-46b8-a920-923bf27615b8_6_1-Frame-en-4.jpg" alt="Generate replies from the keyboard" width="260"></td>
  </tr>
  <tr>
    <td align="center"><strong>Type faster</strong></td>
    <td align="center"><strong>Profiles for every context</strong></td>
    <td align="center"><strong>Generate anywhere</strong></td>
  </tr>
</table>

## Features

### Apple Intelligence Reply Generation

Instarep.ly uses Apple's `FoundationModels` framework and `SystemLanguageModel` to generate replies locally on iOS 26+. The keyboard builds a focused prompt from the copied comment, your selected profile, language, reply preset, maximum length, and emoji preference, then returns only the reply text.

### Custom Keyboard Extension

The keyboard extension provides a full QWERTY keyboard powered by KeyboardKit, plus a one-tap **Generate** control that reads the copied comment, asks the on-device model for a reply, and inserts the generated text into the active app.

### Profiles for Different Voices

Create local profiles for work, family, brand voice, multilingual replies, or any other context. Each profile can define:

- Reply preset such as Professional & Brief, Friendly & Conversational, Casual & Witty, or Warm & Supportive
- Maximum reply length
- Emoji preference
- Custom instructions
- Preferred language

### Local-Only Privacy

The current app intentionally has no backend client, login flow, remote profile sync, credits server, or third-party LLM provider. Generation happens through Apple Intelligence on the device. Profiles and settings are stored in the shared App Group container so the main app and keyboard can see the same preferences.

### Freemium Unlock

Instarep.ly includes **20 successful free generations**. Unlimited replies are unlocked with a **$9.99 one-time StoreKit 2 non-consumable purchase** (`com.bontecou.InstaReply.unlimited`). The free-generation counter and unlock state live in a shared Keychain access group so uninstalling and reinstalling the app does not reset the limit.

### Localized Interface

The app and keyboard include localized resources for English, Spanish, French, German, Italian, Portuguese, Japanese, Korean, and Russian.

## Pricing

Instarep.ly includes **20 free successful generations** so you can test the keyboard in your real social apps.

Unlimited replies are unlocked with a **one-time purchase** through StoreKit. No subscription. No recurring charge. The live price is shown by the App Store inside the app.

Only successful reply generations count against the free limit. Failed attempts caused by Apple Intelligence availability, model download, unsupported locale, or other generation errors do not consume a free reply.

## Tech Stack

- **Language:** Swift 5
- **UI:** SwiftUI host app + UIKit keyboard extension
- **Minimum iOS:** 26.0
- **AI:** Apple FoundationModels / Apple Intelligence (`SystemLanguageModel`)
- **Keyboard:** KeyboardKit
- **Purchases:** StoreKit 2 non-consumable unlock
- **Storage:** App Group `UserDefaults`, shared Keychain access group
- **Localization:** `.strings` resources in the app and keyboard targets

### Frameworks Used

| Framework / Package | Purpose |
|---------------------|---------|
| FoundationModels | On-device Apple Intelligence reply generation |
| SwiftUI | Main app, onboarding, profiles, settings, paywall |
| UIKit / Keyboard Extension APIs | Custom keyboard host and text insertion |
| KeyboardKit | QWERTY keyboard layout and keyboard interaction layer |
| StoreKit | One-time unlimited replies purchase and restore flow |
| Security | Keychain-backed free-generation counter and unlock state |
| Foundation / App Groups | Shared settings, profiles, cached reply data, and app-keyboard state |

## Project Structure

```text
InstaReply/
  InstaReply.xcodeproj/              # Xcode project with app + keyboard targets
  InstaReply/                        # Main SwiftUI app
    ContentView.swift                # Root app UI
    OnboardingView.swift             # Keyboard setup and first-run flow
    ProfilesView.swift               # Local reply profiles
    SettingsView.swift               # Permissions, language, purchases, legal links
    ModelSettingsView.swift          # Apple Intelligence status/settings copy
    PaywallView.swift                # StoreKit unlimited unlock UI
    PurchaseManager.swift            # StoreKit 2 transaction handling
    Resources/                       # Localized strings
  InstaReplyKeyboard/                # Custom keyboard extension
    KeyboardView.swift               # Keyboard UI and generate button
    KeyboardViewController.swift     # Keyboard extension lifecycle
    ReplySettings.swift              # Keyboard-side reply configuration
    Resources/                       # Keyboard localized strings
  Shared/                            # Code shared by app and keyboard
    LLMService.swift                 # FoundationModels generation service
    AppGroupStorage.swift            # App Group persistence
    FreemiumAccessManager.swift      # Keychain-backed quota/unlock enforcement
    KeyboardPermissionsChecker.swift # Full Access / keyboard setup checks
    LocalizationManager.swift        # App language selection
    Models.swift                     # Reply settings, presets, profiles
    ProfileService.swift             # Local profile CRUD
  fastlane/                          # App Store metadata and screenshots
  *.md                               # Implementation notes and platform gotchas
```

## Build Targets

| Target | Bundle ID | Platform |
|--------|-----------|----------|
| InstaReply | `com.bontecou.InstaReply` | iOS host app |
| InstaReplyKeyboard | `com.bontecou.InstaReply.InstaReplyKeyboard` | iOS keyboard extension |

## Setup

1. Install Xcode with the iOS 26 SDK.
2. Open `InstaReply/InstaReply.xcodeproj` in Xcode.
3. Select your development team for both targets.
4. Keep App Groups enabled for both targets with `group.com.bontecou.InstaReply`.
5. Keep Keychain Sharing enabled for both targets with `$(DEVELOPMENT_TEAM).com.bontecou.InstaReply`.
6. Create the StoreKit non-consumable product `com.bontecou.InstaReply.unlimited` in App Store Connect if you are testing purchases.
7. Run the host app on an Apple Intelligence-capable iPhone running iOS 26+.
8. Enable Apple Intelligence and wait for the local model to finish downloading.
9. Go to **Settings → General → Keyboard → Keyboards → Add New Keyboard**, choose **Instarep.ly**, then enable **Allow Full Access**.

### Build from CLI

```bash
# Build the host app
xcodebuild -project InstaReply/InstaReply.xcodeproj \
  -scheme InstaReply \
  -destination 'generic/platform=iOS' \
  build

# Build the keyboard extension scheme
xcodebuild -project InstaReply/InstaReply.xcodeproj \
  -scheme InstaReplyKeyboard \
  -destination 'generic/platform=iOS' \
  build
```

## Testing

There are currently no dedicated XCTest targets in this repository. Use a clean Xcode build plus a physical-device smoke test:

1. Install the host app on an iOS 26 Apple Intelligence-capable iPhone.
2. Complete onboarding and enable the keyboard with Full Access.
3. Copy a realistic comment from another app.
4. Switch to the Instarep.ly keyboard.
5. Tap **Generate** and verify the reply is inserted.
6. Test model-not-ready, unsupported-language, and free-limit/paywall states before release.

## Permissions & Entitlements

Instarep.ly relies on a small set of iOS capabilities:

- **Keyboard Full Access** — required by iOS for the keyboard extension to use shared app data and read the copied comment.
- **App Groups** — shares profiles, settings, selected language, and recent reply data between the app and keyboard.
- **Keychain Sharing** — shares the free-generation counter and unlimited unlock state between targets and across reinstall.
- **StoreKit** — loads, purchases, verifies, restores, and applies the one-time unlimited unlock.
- **Apple Intelligence / FoundationModels** — generates replies locally on supported iOS 26+ devices.

## Secrets & Local Environment

No secrets are stored in this repo, the Xcode project, or the schemes. The Xcode project has no Run Script phases or scheme environment variables that read `.env*` files, so nothing from them is embedded in build products.

- Keep any local secrets (for example a `.env.local`, `.dev.vars`, or `.envrc`) out of git. They are covered by `.gitignore`; only `.env.example` files with placeholder values may be committed. Verify with `git check-ignore -v .env.local`.
- Don't `export` secrets in `~/.zshrc`, `~/.zprofile` or similar. Xcode, and anything launched from it, can inherit them. Load them for a single command instead, e.g. `env $(cat .env.local | xargs) ./script`, or use your password manager's CLI.
- The app needs no secret to build or run. StoreKit receipts are validated on device, so no `APPLE_SHARED_SECRET` is required, and a `VERCEL_OIDC_TOKEN` is not used (there is no Vercel deployment). Delete these from `.env.local` if present.
- The analytics worker (`worker/onboarding-analytics`) takes its secrets from `wrangler secret put`, or from a git-ignored `.dev.vars` for local dev.
- CI and release workflows read credentials only from GitHub Actions secrets (`${{ secrets.* }}`) and the built-in `github.token`; the only other values in them are non-secret IDs and URLs (`vars.*`, app/channel IDs). Nothing is checked in.
- The 2026-05-09 audit could not tell whether `APPLE_SHARED_SECRET` or `VERCEL_OIDC_TOKEN` were ever shared outside the owner's machine. If they were, the owner should rotate them (App Store Connect shared secret, Vercel token). **No rotation is recorded**; none has been done as part of this change. Note any rotation in the issue or PR.

## Privacy

Instarep.ly is designed as a local-only reply assistant:

- Copied comments are sent to Apple's on-device FoundationModels session, not to an Instarep.ly server.
- Generated replies, profiles, and preferences stay in the app group container on the device.
- The free-generation counter and purchase unlock are stored in Keychain so they survive reinstall and work from the keyboard.
- The app does not include backend authentication, remote credits, remote profile sync, or third-party LLM API calls.
- Full Access is needed for keyboard functionality, but the current app does not ship a network client for reply generation.

## Documentation

- [Apple Intelligence local mode](InstaReply/APPLE_INTELLIGENCE_LOCAL_MODE.md) — local-only architecture and iOS 26 gotchas
- [Freemium monetization](InstaReply/FREEMIUM_MONETIZATION.md) — free-generation counter, StoreKit product, and rollback notes
- [Local-only backend removal](InstaReply/LOCAL_ONLY_BACKEND_REMOVAL.md) — what was removed from the old backend architecture
- [KeyboardKit migration](InstaReply/KEYBOARDKIT_MIGRATION.md) — keyboard implementation notes
- [Reply regeneration replacement](InstaReply/REPLY_REGENERATION_REPLACEMENT.md) — history of the reply-generation flow

## Contributing

Bug reports, keyboard edge cases, localization fixes, and pull requests are welcome. Please include the iOS version, device model, Apple Intelligence availability state, and whether Keyboard Full Access is enabled when reporting generation or keyboard issues.

## License

Instarep.ly is licensed under the [MIT License](LICENSE).
