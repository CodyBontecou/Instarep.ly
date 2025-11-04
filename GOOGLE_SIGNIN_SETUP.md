# Google Sign-In Setup Instructions (No Firebase Required!)

## 1. Add Google Sign-In SDK via Swift Package Manager

1. Open `InstaReply.xcodeproj` in Xcode
2. Go to **File → Add Package Dependencies**
3. Enter the URL: `https://github.com/google/GoogleSignIn-iOS`
4. Select version: **7.0.0** or later
5. Add to target: **InstaReply** (main app)

## 2. Create Google Cloud OAuth Client

### A. Set up Google Cloud Project

1. Go to [Google Cloud Console](https://console.cloud.google.com)
2. Create a new project or select existing project
3. Enable the **Google+ API**:
   - Go to **APIs & Services → Library**
   - Search for "Google+ API"
   - Click **Enable**

### B. Create OAuth 2.0 Client ID

1. Go to **APIs & Services → Credentials**
2. Click **Create Credentials → OAuth Client ID**
3. Configure consent screen if prompted:
   - User type: **External**
   - Add app name, user support email, and developer contact
   - Add scopes: `email`, `profile`
   - Save and continue
4. Select **iOS** as application type
5. Enter your bundle ID: `com.bontecou.InstaReply`
6. Click **Create**

### C. Copy Your Credentials

You'll receive a **Client ID** that looks like:
```
1234567890-abcdefghijklmnop.apps.googleusercontent.com
```

**Important:** Save this Client ID - you'll need it in two places:
- iOS app configuration
- Backend environment variable

## 3. Configure iOS App

### Add Google Client ID to Info.plist

Add your Google Client ID to your app's `Info.plist`:

```xml
<key>GIDClientID</key>
<string>1234567890-abcdefghijklmnop.apps.googleusercontent.com</string>

<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleTypeRole</key>
        <string>Editor</string>
        <key>CFBundleURLSchemes</key>
        <array>
            <!-- IMPORTANT: This is the REVERSED Client ID -->
            <string>com.googleusercontent.apps.1234567890-abcdefghijklmnop</string>
        </array>
    </dict>
</array>
```

**How to reverse the Client ID:**
- **Original:** `1234567890-abcdefghijklmnop.apps.googleusercontent.com`
- **Reversed:** `com.googleusercontent.apps.1234567890-abcdefghijklmnop`

Just take everything before `.apps.googleusercontent.com` and prepend `com.googleusercontent.apps.`

## 4. Update AuthService to Read from Info.plist

Update the `getGoogleClientID()` method in `InstaReply/Shared/AuthService.swift`:

```swift
private func getGoogleClientID() -> String? {
    // Read from Info.plist
    if let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String {
        return clientID
    }
    return nil
}
```

This replaces the current implementation that looks for `GoogleService-Info.plist`.

## 5. Configure Backend

Add your Google Client ID to `/backend/.env`:

```bash
GOOGLE_CLIENT_ID=1234567890-abcdefghijklmnop.apps.googleusercontent.com
```

**Important:** Use the exact same Client ID from step 2.

## 6. Why No Firebase or Supabase Auth?

You might wonder why we're not using Supabase Auth or Firebase Auth. Here's why your current architecture is better:

### Current Architecture (Custom JWT) ✅
- Full control over authentication flow
- Works seamlessly with existing backend
- No additional service dependencies
- Simpler RevenueCat integration (user IDs match)
- Support multiple auth providers easily
- Supabase stores user data (already implemented!)

### What We're Actually Using:
1. **Google Sign-In SDK** → Get Google ID token from Google
2. **Your Backend** → Verify token and issue your own JWT
3. **Supabase** → Store user data (tier, subscription, etc.)

This gives you maximum flexibility without being locked into a specific auth service.

### Could You Use Supabase Auth?

Yes, but it would require:
- Migrating existing Apple Sign-In users
- Restructuring your backend authentication
- Different RevenueCat user ID mapping
- Additional complexity

Your current system is cleaner and more maintainable!

## 7. Test the Integration

### A. Update AuthService (already done!)

The AuthService is already implemented with Google Sign-In support.

### B. Add Google Sign-In Button to UI

Add this to your auth screen (e.g., `AuthView.swift`):

```swift
import SwiftUI
import GoogleSignIn

struct AuthView: View {
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            // Existing Apple Sign-In button
            SignInWithAppleButton(.signIn) { request in
                // Handle Apple Sign-In
            }

            // NEW: Google Sign-In button
            Button(action: handleGoogleSignIn) {
                HStack {
                    Image(systemName: "g.circle.fill")
                    Text("Sign in with Google")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.white)
                .foregroundColor(.black)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )
            }
        }
        .padding()
    }

    private func handleGoogleSignIn() {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first?.rootViewController else {
            return
        }

        isLoading = true

        AuthService.shared.signInWithGoogle(presentingViewController: rootViewController) { result in
            isLoading = false

            switch result {
            case .success(let authResponse):
                print("✅ Signed in: \(authResponse.user.email ?? "No email")")
                // Navigate to main app
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}
```

### C. Test Steps

1. Build and run the app
2. Tap "Sign in with Google" button
3. Complete the Google Sign-In flow in the browser/sheet
4. App should receive the ID token and send it to backend
5. Backend verifies token and creates/updates user in Supabase
6. Backend returns JWT
7. App is authenticated!

### D. Verify Backend

Check your backend logs to see:
```
[Auth] Google token verification success
[Supabase] User created/updated with google_user_id
[Auth] JWT generated for user
```

Check Supabase `users` table:
- User should have `google_user_id` populated
- `tier` should be set to `free` or `premium`

## 8. Troubleshooting

### Error: "Missing Google config"
**Solution:** Make sure `GIDClientID` is in your `Info.plist`

### Error: "Invalid Google Sign In token" (Backend)
**Solutions:**
- Verify `GOOGLE_CLIENT_ID` matches in both iOS and backend
- Check backend logs for detailed error
- Ensure you created an iOS OAuth client (not Web or Android)

### Google Sign-In sheet doesn't appear
**Solutions:**
- Check URL scheme is correctly configured in `Info.plist`
- Verify reversed Client ID is correct
- Make sure Google+ API is enabled in Google Cloud Console

### Token verification fails
**Solutions:**
- Check system time is correct (JWT validation requires accurate time)
- Verify Client ID matches exactly (no extra spaces)
- Check that iOS bundle ID matches the one registered in Google Cloud

## 9. Security Notes

### Client ID is NOT a secret
- The Client ID can be safely stored in Info.plist
- It's similar to Apple's Bundle ID
- It identifies your app to Google

### Token Verification is Critical
- Always verify Google ID tokens on the backend
- Never trust the client to verify tokens
- Your backend uses Google's public keys (JWKS) to verify tokens

### User ID Mapping
- Google's `sub` (subject) claim is the unique user ID
- This is stored as `google_user_id` in Supabase
- Your JWT contains your own user ID, not Google's

## 10. Summary

✅ **No Firebase required** - Just Google Cloud Console
✅ **No Supabase Auth required** - Your custom JWT system works great
✅ **Simple setup** - Just 3 configuration values needed
✅ **Secure** - Backend verifies all tokens
✅ **Flexible** - Easy to add more auth providers later

**What you need:**
1. Google Client ID (from Google Cloud Console)
2. Add to iOS Info.plist
3. Add to backend `.env`
4. Test!
