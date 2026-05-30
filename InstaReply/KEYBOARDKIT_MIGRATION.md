# KeyboardKit Migration

## What changed

The keyboard extension now uses KeyboardKit for the base keyboard layout, matching the approach used by Voxboard. Instarep.ly keeps its custom toolbar for profile switching and local Apple Intelligence reply generation.

## Why

The hand-built QWERTY/emoji keyboard was replaced because Voxboard's KeyboardKit-based keyboard handles standard typing, layouts, emoji, and system keyboard behaviors more reliably.

## Implementation notes

- `KeyboardViewController` now subclasses `KeyboardInputViewController` and installs the SwiftUI root with `setupKeyboardView`.
- `InstaReplyKeyboardView` renders the custom Instarep.ly toolbar above `KeyboardKit.KeyboardView`.
- The containing app target also links KeyboardKit so the dynamic KeyboardKit/LicenseKit frameworks are embedded for the keyboard extension at runtime.
- Profile selection still writes to `AppGroupStorage`, so `LLMService.generateReply` continues using the active profile.
- Generated replies still replace the current input text before insertion.
- KeyboardKit button styling is overridden so all keys share `keyboardLetterKey`, preserving the project rule that special keys do not use separate colors.

## Rollback

1. Remove the KeyboardKit Swift package dependency from `InstaReply.xcodeproj`.
2. Restore the previous `UIInputViewController` hosting implementation in `KeyboardViewController.swift`.
3. Restore the previous hand-built `QWERTYKeyboardView`/emoji implementation in `KeyboardView.swift`.
