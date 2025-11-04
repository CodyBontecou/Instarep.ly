# Instarep.ly - AI-Powered Reply Keyboard for iOS

An iOS Custom Keyboard that helps creators quickly generate AI-powered replies to social media comments using ChatGPT.

## Features
- Custom iOS keyboard extension
- Copy comment text and generate contextual replies
- ChatGPT integration for intelligent responses
- Customizable tone and style for creator-specific responses
- Works across TikTok, Instagram, Twitter, and other social media apps

## Setup Instructions

### 1. Create Xcode Project
1. Open Xcode
2. Create a new iOS App project
3. Product Name: `Instarep.ly`
4. Organization Identifier: `com.yourcompany` (use your own)
5. Interface: SwiftUI
6. Language: Swift
7. Save to this directory

### 2. Add Keyboard Extension
1. File → New → Target
2. Select "Custom Keyboard Extension"
3. Product Name: `InstaReplyKeyboard`
4. Ensure "Include in application" is checked
5. Click Finish

### 3. Configure App Groups
1. Select the main app target
2. Go to Signing & Capabilities
3. Click "+ Capability" → App Groups
4. Add group: `group.com.yourcompany.instaReply`
5. Repeat for the keyboard extension target

### 4. Add API Key
1. Get an OpenAI API key from https://platform.openai.com/api-keys
2. Store it in the main app's settings

### 5. Copy Source Files
Copy the Swift files from this repository into your Xcode project:
- Main app files → Main target
- Keyboard extension files → Keyboard target
- Shared files → Both targets (ensure "Target Membership" includes both)

### 6. Build and Run
1. Build the main app
2. Install on your device (simulators have limited keyboard support)
3. Go to Settings → General → Keyboard → Keyboards → Add New Keyboard
4. Select "InstaReply"
5. Enable "Allow Full Access" (required for API calls)

## Project Structure
```
InstaReply/
├── App/                          # Main app
│   ├── InstaReplyApp.swift       # App entry point
│   ├── ContentView.swift         # Main UI
│   ├── SettingsView.swift        # API key configuration
│   └── OnboardingView.swift      # Setup instructions
├── Keyboard/                     # Keyboard extension
│   ├── KeyboardViewController.swift
│   └── KeyboardView.swift        # Keyboard UI
├── Shared/                       # Shared between app and keyboard
│   ├── OpenAIService.swift       # ChatGPT API integration
│   ├── AppGroupStorage.swift     # Shared data storage
│   └── Models.swift              # Data models
└── README.md
```

## Usage
1. Open any social media app (TikTok, Instagram, etc.)
2. Tap on reply to a comment
3. Switch to the InstaReply keyboard
4. Paste the comment you're replying to
5. Tap "Generate Reply"
6. Review and send the AI-generated response

## Privacy & Security
- API key stored securely in App Group shared container
- No data is stored or logged
- All processing happens via OpenAI API
- Requires "Allow Full Access" for network requests

## Requirements
- iOS 14.0+
- Active OpenAI API key
- Physical device (recommended) for testing
