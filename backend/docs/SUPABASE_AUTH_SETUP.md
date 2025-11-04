# Supabase Multi-Auth Integration Guide

This guide walks you through replacing custom JWT authentication with Supabase Auth, supporting Apple, Google, and Email/Password authentication.

## Why Supabase Auth?

- **Built-in providers**: Apple, Google, Email, and 15+ more
- **Managed infrastructure**: No token management needed
- **Secure by default**: Industry best practices
- **Row Level Security**: Automatic data access control
- **Session management**: Automatic token refresh
- **Email verification**: Built-in email flows

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Enable Auth Providers](#enable-auth-providers)
3. [Backend Integration](#backend-integration)
4. [iOS App Integration](#ios-app-integration)
5. [Email Templates](#email-templates)
6. [Testing](#testing)
7. [Migration from Custom Auth](#migration-from-custom-auth)

---

## Prerequisites

- Completed [Supabase Database Setup](./SUPABASE_DATABASE_SETUP.md)
- Supabase project with database configured
- Apple Developer account (for Sign in with Apple)
- Google Cloud Console project (for Google Sign-In)

---

## Enable Auth Providers

### 1. Sign in with Apple

#### Step 1: Configure Apple Developer Account

1. Go to [Apple Developer Console](https://developer.apple.com/account)
2. Navigate to "Certificates, Identifiers & Profiles"
3. Select "Identifiers" → Your App ID
4. Enable "Sign in with Apple"
5. Save changes

#### Step 2: Get Service ID

1. Create new identifier → "Services IDs"
2. **Identifier**: `com.bontecou.InstaReply.auth`
3. **Description**: "Instarep.ly Sign In"
4. Enable "Sign in with Apple"
5. Click "Configure":
   - **Primary App ID**: Select your app
   - **Domains**: `xxxxx.supabase.co` (your Supabase project URL)
   - **Return URLs**: `https://xxxxx.supabase.co/auth/v1/callback`
6. Save

#### Step 3: Get Private Key

1. Go to "Keys" → "+"
2. **Key Name**: "Supabase Sign in with Apple"
3. Enable "Sign in with Apple"
4. Click "Configure" → Select your Primary App ID
5. Download the `.p8` key file (you can only download once!)
6. Note the **Key ID**

#### Step 4: Configure in Supabase

1. Go to Supabase Dashboard → Authentication → Providers
2. Enable "Apple"
3. Fill in:
   - **Enabled**: Yes
   - **Client ID (Services ID)**: `com.bontecou.InstaReply.auth`
   - **Secret Key (Team ID)**: Find in Apple Dev → Membership
   - **Key ID**: From step 3
   - **Private Key**: Paste contents of `.p8` file
4. Save

---

### 2. Google Sign-In

#### Step 1: Create Google Cloud Project

1. Go to [Google Cloud Console](https://console.cloud.google.com)
2. Create new project → "Instarep.ly"
3. Wait for project creation

#### Step 2: Enable APIs

1. Navigate to "APIs & Services" → "Library"
2. Search "Google+ API" → Enable
3. Search "Google Identity" → Enable

#### Step 3: Create OAuth Credentials

1. Go to "APIs & Services" → "Credentials"
2. Click "Create Credentials" → "OAuth client ID"
3. Configure consent screen (if not done):
   - **User Type**: External
   - **App name**: "Instarep.ly"
   - **User support email**: Your email
   - **Developer contact**: Your email
   - Add scopes: `email`, `profile`
   - Save
4. Create OAuth client ID:
   - **Application type**: Web application
   - **Name**: "Instarep.ly Backend"
   - **Authorized redirect URIs**:
     - `https://xxxxx.supabase.co/auth/v1/callback`
   - Create

#### Step 4: Get iOS OAuth Client

1. Create another OAuth client ID:
   - **Application type**: iOS
   - **Name**: "Instarep.ly iOS"
   - **Bundle ID**: `com.bontecou.InstaReply`
   - Create
2. Note the **Client ID**

#### Step 5: Configure in Supabase

1. Go to Supabase Dashboard → Authentication → Providers
2. Enable "Google"
3. Fill in:
   - **Enabled**: Yes
   - **Client ID**: From web application (step 3)
   - **Client Secret**: From web application
   - **Authorized Client IDs**: Add iOS client ID (step 4)
4. Save

---

### 3. Email/Password

#### Step 1: Enable in Supabase

1. Go to Supabase Dashboard → Authentication → Providers
2. **Email** provider is enabled by default
3. Configure:
   - **Enable email confirmations**: Yes (recommended)
   - **Secure email change**: Yes
   - **Secure password change**: Yes
4. Save

#### Step 2: Configure Email Settings

1. Go to Authentication → Email Templates
2. Customize templates (optional):
   - Confirm signup
   - Reset password
   - Magic link
3. Go to Settings → Auth → SMTP Settings (optional for custom domain):
   - Use Supabase's built-in email (default)
   - Or configure custom SMTP (SendGrid, etc.)

---

## Backend Integration

### Update Dependencies

```bash
npm install @supabase/supabase-js @supabase/auth-helpers-shared
```

### Create Auth Helper

Create: `backend/lib/supabase-auth.ts`

```typescript
import { supabase } from './supabase';

/**
 * Verify Supabase JWT token and return user
 */
export async function verifySupabaseToken(token: string) {
  const {
    data: { user },
    error,
  } = await supabase.auth.getUser(token);

  if (error || !user) {
    throw new Error('Invalid or expired token');
  }

  return user;
}

/**
 * Sign in with Apple (server-side verification)
 */
export async function signInWithApple(idToken: string) {
  const { data, error } = await supabase.auth.signInWithIdToken({
    provider: 'apple',
    token: idToken,
  });

  if (error) throw error;
  return data;
}

/**
 * Sign in with Google
 */
export async function signInWithGoogle(idToken: string) {
  const { data, error } = await supabase.auth.signInWithIdToken({
    provider: 'google',
    token: idToken,
  });

  if (error) throw error;
  return data;
}

/**
 * Sign up with email/password
 */
export async function signUpWithEmail(email: string, password: string) {
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
  });

  if (error) throw error;
  return data;
}

/**
 * Sign in with email/password
 */
export async function signInWithEmail(email: string, password: string) {
  const { data, error } = await supabase.auth.signInWithPassword({
    email,
    password,
  });

  if (error) throw error;
  return data;
}

/**
 * Send password reset email
 */
export async function resetPassword(email: string) {
  const { data, error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: 'instarep://reset-password',
  });

  if (error) throw error;
  return data;
}

/**
 * Update password
 */
export async function updatePassword(token: string, newPassword: string) {
  const { data, error } = await supabase.auth.updateUser({
    password: newPassword,
  });

  if (error) throw error;
  return data;
}

/**
 * Sign out
 */
export async function signOut(token: string) {
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}
```

### Update Auth Endpoint

Replace: `backend/api/auth.ts`

```typescript
import { VercelRequest, VercelResponse } from '@vercel/node';
import {
  signInWithApple,
  signInWithGoogle,
  signInWithEmail,
  signUpWithEmail,
  resetPassword,
} from '../lib/supabase-auth';
import { getOrCreateUser, getUserStats } from '../lib/supabase';

interface AuthRequest {
  provider: 'apple' | 'google' | 'email';

  // For Apple and Google
  idToken?: string;

  // For Email
  email?: string;
  password?: string;
  action?: 'signup' | 'signin' | 'reset';
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const body = req.body as AuthRequest;

    let authData;
    let userId: string;
    let email: string | undefined;

    switch (body.provider) {
      case 'apple':
        if (!body.idToken) {
          return res.status(400).json({ error: 'Missing idToken for Apple sign in' });
        }
        authData = await signInWithApple(body.idToken);
        userId = authData.user.id;
        email = authData.user.email;
        break;

      case 'google':
        if (!body.idToken) {
          return res.status(400).json({ error: 'Missing idToken for Google sign in' });
        }
        authData = await signInWithGoogle(body.idToken);
        userId = authData.user.id;
        email = authData.user.email;
        break;

      case 'email':
        if (!body.email || !body.password) {
          return res.status(400).json({ error: 'Missing email or password' });
        }

        if (body.action === 'reset') {
          await resetPassword(body.email);
          return res.status(200).json({
            message: 'Password reset email sent',
          });
        }

        if (body.action === 'signup') {
          authData = await signUpWithEmail(body.email, body.password);
        } else {
          authData = await signInWithEmail(body.email, body.password);
        }

        userId = authData.user!.id;
        email = authData.user!.email;
        break;

      default:
        return res.status(400).json({ error: 'Invalid provider' });
    }

    // Get or create user in our database
    const user = await getOrCreateUser(userId, email, body.provider);

    // Get usage stats
    const stats = await getUserStats(userId);

    return res.status(200).json({
      session: authData.session,
      user: {
        id: user.id,
        email: user.email,
        tier: user.tier,
        createdAt: user.created_at,
      },
      usage: stats,
    });
  } catch (error) {
    console.error('Authentication error:', error);

    return res.status(500).json({
      error: 'Authentication failed',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
```

### Update Protected Endpoints

Update: `backend/api/generate-reply.ts`

```typescript
import { verifySupabaseToken } from '../lib/supabase-auth';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // ... method check ...

  try {
    // Verify Supabase token
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing or invalid authorization header',
      });
    }

    const token = authHeader.substring(7);
    const user = await verifySupabaseToken(token);
    const userId = user.id;

    // ... rest of the implementation ...
  } catch (error) {
    // ...
  }
}
```

---

## iOS App Integration

### Install Dependencies

Add to your Xcode project:

```swift
// Using Swift Package Manager
// Add package: https://github.com/supabase-community/supabase-swift
```

Or using CocoaPods:

```ruby
pod 'Supabase', '~> 2.0'
```

### Create Supabase Client

Create: `InstaReply/Shared/SupabaseClient.swift`

```swift
import Foundation
import Supabase

class SupabaseClient {
    static let shared = SupabaseClient()

    let client: SupabaseClient

    private init() {
        client = SupabaseClient(
            supabaseURL: URL(string: "https://xxxxx.supabase.co")!,
            supabaseKey: "your-anon-key-here"
        )
    }
}
```

### Create Auth Service

Update: `InstaReply/Shared/AuthService.swift`

```swift
import Foundation
import AuthenticationServices
import Supabase
import GoogleSignIn

class AuthService: NSObject {
    static let shared = AuthService()

    private let supabase = SupabaseClient.shared.client
    private let storage = AppGroupStorage.shared

    var isAuthenticated: Bool {
        return storage.getAuthToken() != nil
    }

    private override init() {
        super.init()
    }

    // MARK: - Sign in with Apple

    func signInWithApple(completion: @escaping (Result<Session, Error>) -> Void) {
        let provider = ASAuthorizationAppleIDProvider()
        let request = provider.createRequest()
        request.requestedScopes = [.email, .fullName]

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.performRequests()

        self.appleAuthCompletion = completion
    }

    private var appleAuthCompletion: ((Result<Session, Error>) -> Void)?

    // MARK: - Google Sign-In

    func signInWithGoogle(presentingViewController: UIViewController, completion: @escaping (Result<Session, Error>) -> Void) {
        GIDSignIn.sharedInstance.signIn(
            withPresenting: presentingViewController
        ) { [weak self] result, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let idToken = result?.user.idToken?.tokenString else {
                completion(.failure(AuthError.invalidCredential))
                return
            }

            Task {
                do {
                    let session = try await self?.authenticateWithSupabase(
                        provider: "google",
                        idToken: idToken
                    )
                    if let session = session {
                        completion(.success(session))
                    }
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }

    // MARK: - Email/Password

    func signUpWithEmail(email: String, password: String) async throws -> Session {
        let response = try await supabase.auth.signUp(
            email: email,
            password: password
        )

        guard let session = response.session else {
            throw AuthError.noSession
        }

        // Save token
        storage.saveAuthToken(session.accessToken)

        return session
    }

    func signInWithEmail(email: String, password: String) async throws -> Session {
        let session = try await supabase.auth.signIn(
            email: email,
            password: password
        )

        // Save token
        storage.saveAuthToken(session.accessToken)

        return session
    }

    func resetPassword(email: String) async throws {
        try await supabase.auth.resetPasswordForEmail(
            email,
            redirectTo: URL(string: "instarep://reset-password")
        )
    }

    // MARK: - Backend Integration

    private func authenticateWithSupabase(provider: String, idToken: String) async throws -> Session {
        // Call your backend's /api/auth endpoint
        guard let url = URL(string: "https://your-backend.vercel.app/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody: [String: Any] = [
            "provider": provider,
            "idToken": idToken
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw AuthError.authenticationFailed("Server error")
        }

        let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

        // Save token
        storage.saveAuthToken(authResponse.session.accessToken)

        return authResponse.session
    }

    // MARK: - Sign Out

    func signOut() async throws {
        try await supabase.auth.signOut()
        storage.deleteAuthToken()
    }
}

// MARK: - ASAuthorizationControllerDelegate

extension AuthService: ASAuthorizationControllerDelegate {
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let identityTokenData = appleIDCredential.identityToken,
              let identityToken = String(data: identityTokenData, encoding: .utf8) else {
            appleAuthCompletion?(.failure(AuthError.invalidCredential))
            return
        }

        Task {
            do {
                let session = try await authenticateWithSupabase(
                    provider: "apple",
                    idToken: identityToken
                )
                await MainActor.run {
                    appleAuthCompletion?(.success(session))
                }
            } catch {
                await MainActor.run {
                    appleAuthCompletion?(.failure(error))
                }
            }
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        appleAuthCompletion?(.failure(error))
    }
}

// MARK: - Models

struct AuthResponse: Codable {
    let session: Session
    let user: User
    let usage: UserUsageStats?
}

struct Session: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Int
}

enum AuthError: LocalizedError {
    case invalidURL
    case invalidCredential
    case noSession
    case authenticationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL"
        case .invalidCredential:
            return "Invalid authentication credential"
        case .noSession:
            return "No session returned"
        case .authenticationFailed(let message):
            return "Authentication failed: \(message)"
        }
    }
}
```

### Update AuthView

Update: `InstaReply/InstaReply/AuthView.swift`

```swift
import SwiftUI
import AuthenticationServices
import GoogleSignInSwift

struct AuthView: View {
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showEmailAuth = false
    @Binding var isAuthenticated: Bool

    private let authService = AuthService.shared

    var body: some View {
        VStack(spacing: 24) {
            // ... logo and header ...

            // Sign in with Apple
            SignInWithAppleButton(
                onRequest: { _ in },
                onCompletion: handleAppleSignIn
            )
            .signInWithAppleButtonStyle(.black)
            .frame(height: 50)
            .padding(.horizontal, 32)

            // Sign in with Google
            GoogleSignInButton {
                handleGoogleSignIn()
            }
            .frame(height: 50)
            .padding(.horizontal, 32)

            // Email/Password
            Button {
                showEmailAuth = true
            } label: {
                HStack {
                    Image(systemName: "envelope.fill")
                    Text("Continue with Email")
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(8)
            }
            .padding(.horizontal, 32)

            // ... error message and footer ...
        }
        .sheet(isPresented: $showEmailAuth) {
            EmailAuthView(isAuthenticated: $isAuthenticated)
        }
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        isLoading = true
        errorMessage = nil

        authService.signInWithApple { result in
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success:
                    isAuthenticated = true
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleGoogleSignIn() {
        guard let rootViewController = UIApplication.shared.windows.first?.rootViewController else {
            return
        }

        isLoading = true
        errorMessage = nil

        authService.signInWithGoogle(presentingViewController: rootViewController) { result in
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success:
                    isAuthenticated = true
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
```

### Create Email Auth View

Create: `InstaReply/InstaReply/EmailAuthView.swift`

```swift
import SwiftUI

struct EmailAuthView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var isSignUp = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @Binding var isAuthenticated: Bool

    private let authService = AuthService.shared

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("Email", text: $email)
                        .autocapitalization(.none)
                        .keyboardType(.emailAddress)

                    SecureField("Password", text: $password)
                }

                Section {
                    Button(action: handleAuth) {
                        HStack {
                            if isLoading {
                                ProgressView()
                            } else {
                                Text(isSignUp ? "Sign Up" : "Sign In")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(email.isEmpty || password.isEmpty || isLoading)

                    if let error = errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button {
                        isSignUp.toggle()
                    } label: {
                        Text(isSignUp ? "Already have an account? Sign In" : "Don't have an account? Sign Up")
                            .font(.caption)
                    }
                }
            }
            .navigationTitle(isSignUp ? "Sign Up" : "Sign In")
            .navigationBarItems(trailing: Button("Cancel") { dismiss() })
        }
    }

    private func handleAuth() {
        isLoading = true
        errorMessage = nil

        Task {
            do {
                if isSignUp {
                    _ = try await authService.signUpWithEmail(email: email, password: password)
                } else {
                    _ = try await authService.signInWithEmail(email: email, password: password)
                }

                await MainActor.run {
                    isLoading = false
                    isAuthenticated = true
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
```

---

## Email Templates

Customize email templates in Supabase Dashboard → Authentication → Email Templates:

### Confirm Signup

```html
<h2>Confirm your signup</h2>
<p>Follow this link to confirm your account:</p>
<p><a href="{{ .ConfirmationURL }}">Confirm your email</a></p>
```

### Reset Password

```html
<h2>Reset your password</h2>
<p>Follow this link to reset your password:</p>
<p><a href="{{ .ConfirmationURL }}">Reset password</a></p>
```

---

## Testing

### Test Apple Sign In

1. Run app on iOS device (Simulator doesn't support Sign in with Apple)
2. Tap "Sign in with Apple"
3. Complete authentication
4. Verify in Supabase Dashboard → Authentication → Users

### Test Google Sign-In

1. Run app on device or simulator
2. Tap "Sign in with Google"
3. Select account
4. Verify token received

### Test Email

1. Run app
2. Tap "Continue with Email"
3. Sign up with test email
4. Check email for confirmation link
5. Confirm and sign in

---

## Migration from Custom Auth

If migrating from custom JWT auth:

1. Keep old auth endpoint for backward compatibility
2. Add new `/api/auth-v2` endpoint with Supabase
3. Update iOS app to use new endpoint
4. After all users migrated, remove old endpoint

---

## Next Steps

✅ **Multi-auth integration complete!**

Now users can sign in with:
- Sign in with Apple
- Google
- Email/Password

**Continue with:**
- [RevenueCat Integration](./REVENUECAT_SETUP.md) - Add premium subscriptions

---

## Resources

- [Supabase Auth Documentation](https://supabase.com/docs/guides/auth)
- [Sign in with Apple](https://supabase.com/docs/guides/auth/social-login/auth-apple)
- [Google Sign-In](https://supabase.com/docs/guides/auth/social-login/auth-google)
- [Supabase Swift Client](https://github.com/supabase-community/supabase-swift)
