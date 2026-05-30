# Reply Regeneration Replacement

## What changed

The keyboard now replaces the currently focused input field contents with each newly generated reply instead of appending the generated text.

## Why

Previously, tapping Generate multiple times appended each new reply to the existing text field. This made it hard to re-generate until the user found a reply they liked.

## Fix

`KeyboardView.generateReplyFromClipboard()` now calls `KeyboardViewController.clearText()` before inserting the generated reply. This clears any existing text in the focused input field, then inserts the latest reply.

A debug log was added before replacement: `Replacing current input text with generated reply`.

## Rollback

In `InstaReplyKeyboard/KeyboardView.swift`, remove the `controller?.clearText()` call inside `generateReplyFromClipboard()` and go back to inserting the reply directly.

## Validation

Ran:

```bash
cd InstaReply && xcodebuild -project InstaReply.xcodeproj -scheme InstaReply -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO clean build
```

Result: `BUILD SUCCEEDED`.

Also ran the iOS device build/install flow for Cody Bontecou’s iPhone:

```bash
cd InstaReply && timeout 300 bash "$HOME/.agents/skills/ios-device-build/scripts/build-and-run.sh" --project InstaReply.xcodeproj --scheme InstaReply --platform ios --bundle-id com.bontecou.InstaReply --configuration Debug --device-id 3E2256F8-2AD4-5190-81EB-A96F6648874E
```

Result: build succeeded and app installed; launch was blocked because the device was locked (`RequestDenied`, `SBMainWorkspace`, `Locked`).
