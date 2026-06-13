This is an iOS keyboard application enabling users to generate reply's for the text within their clipboard.

## Target Platform
- iOS 26.0 (minimum deployment target)

## Features
- We have a profile system so that users can replicate identities for their usecase (i.e. family, work, different-languages, etc.)
- Reply generation is local-only through Apple's FoundationModels / Apple Intelligence. There is no backend, auth, credits, or third-party LLM client for generating replies.
- Monetization is freemium: 20 successful free generations, then a $9.99 one-time StoreKit 2 non-consumable unlock (`com.bontecou.InstaReply.unlimited`) for unlimited replies.
- Onboarding/freemium analytics is privacy-safe and coarse-only via `worker/onboarding-analytics`; it must never receive clipboard text, generated replies, profile names, custom prompts, language selections, URLs, paths, IPs, user agents, or device names.

## Keyboard Design Guidelines

- Do NOT use special key colors (keyboardSpecialKey) for shift, delete, 123/ABC, emoji, or return keys. All keys should use the same white color (keyboardLetterKey).

## Platform Gotchas

- Apple's FoundationModels / Apple Intelligence API is only available on iOS 26+. The app and keyboard now require iOS 26.0 so FoundationModels can be linked directly. If lowering the deployment target below iOS 26 in the future, restore `#available(iOS 26.0, *)` runtime guards and optional/weak-link `FoundationModels.framework` in both targets to avoid dyld crashes on older OS versions.
- App Store Connect upload rejects FoundationModels-linked app/extension bundles with ITMS-90683 unless each bundle Info.plist includes Apple Intelligence/Foundation Models purpose strings. Keep `NSAppleIntelligenceUsageDescription`, `NSFoundationModelsUsageDescription`, and `NSSupportsFoundationModels` in both the app and keyboard extension Info.plists while FoundationModels is linked from shared code.
- KeyboardKit links microphone/dictation-related APIs, so App Store upload also requires `NSMicrophoneUsageDescription` in the containing app bundle (and keep it in the keyboard extension too) even if microphone access is only used when a user chooses voice input.
- Backend reply-generation code was removed in favor of local-only Apple Intelligence. The only remote service currently in-tree is the onboarding/freemium analytics worker, which is transport-optional in DEBUG and must stay privacy-safe/coarse-only. Reintroducing remote LLM, auth, or credits requires new backend/deployment files and explicit client networking/auth code from scratch or git history.
- The freemium generation counter lives in a shared Keychain access group (`$(DEVELOPMENT_TEAM).com.bontecou.InstaReply`, currently `67KC823C9A.com.bontecou.InstaReply`) so uninstall/reinstall does not reset the 20 free generations. Keep Keychain Sharing enabled for both the app and keyboard targets if entitlements are regenerated.

Essential Rules for iOS work with

@claudeai

1. Document platform gotchas immediately. Hit an iOS 26 API issue? Add it to CLAUDE.md that session. "NO .background() before .glassEffect()"

2. Use feature flags for experimental code. Toggle new features on/off without rebuilding. Makes rolling back instant when something breaks at 11pm.

3. Always request debug logging. Ask Claude Code to add Logger statements for complex flows. Future you will thank past you when debugging async camera issues.

4. Test after every change!! Clean build folder (Cmd+Shift+K), run on device, verify in console. Catch issues before they compound.

5. Keep conversations focused on single components. Don't ask to "refactor the whole app" Smaller scope = better results.

6. Document what changed in session. End every major change with a markdown file explaining what broke, how it was fixed, and rollback steps.

7. Increment version before every commit. Update MARKETING_VERSION in project.pbxproj (use Edit tool with replace_all=true to update all 4 configurations). Follow semantic versioning: patch for fixes (1.0.X), minor for features (1.X.0), major for breaking changes (X.0.0).
