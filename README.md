# Instarep.ly - Apple Intelligence Reply Keyboard for iOS

An iOS custom keyboard that helps creators generate quick replies to social media comments using on-device Apple Intelligence.

## Features

- Custom iOS keyboard extension
- Copy comment text and generate contextual replies
- On-device generation with Apple's FoundationModels framework
- Local profiles for different reply styles, languages, and use cases
- Shared settings between the main app and keyboard through App Groups
- 20 free successful generations, then a $9.99 one-time unlock for unlimited replies
- No backend, accounts, credits, subscriptions, or third-party LLM calls

## Requirements

- iOS 26.0+
- Apple Intelligence-capable device
- Apple Intelligence enabled with the local model downloaded/ready
- Physical device recommended for keyboard testing

## Setup

1. Open `InstaReply/InstaReply.xcodeproj` in Xcode.
2. Confirm both targets use the App Group `group.com.bontecou.InstaReply`.
3. Confirm both targets use the shared Keychain group `$(DEVELOPMENT_TEAM).com.bontecou.InstaReply`.
4. Create the non-consumable in-app purchase `com.bontecou.InstaReply.unlimited` in App Store Connect at $9.99.
5. Build and install the main app on an iOS 26 device.
6. Go to Settings → General → Keyboard → Keyboards → Add New Keyboard.
7. Select `InstaReply` and enable Allow Full Access so the keyboard can read clipboard text.

## Usage

1. Copy the comment you want to answer.
2. Switch to the InstaReply keyboard.
3. Tap Generate.
4. Review and send the inserted Apple Intelligence reply.

## Project Structure

```text
InstaReply/
├── InstaReply/                  # Main SwiftUI app
├── InstaReplyKeyboard/          # Keyboard extension
├── Shared/                      # App/keyboard shared models, storage, local AI, profiles
└── APPLE_INTELLIGENCE_LOCAL_MODE.md
```

## Privacy

Reply generation happens on device through Apple Intelligence. Profiles and settings are stored locally in the app group container. The 20-free-generation counter and unlimited unlock are stored in a shared Keychain access group so uninstall/reinstall does not reset the free limit. The app does not ship a backend client, authentication flow, credits system, subscription, or third-party LLM integration.
