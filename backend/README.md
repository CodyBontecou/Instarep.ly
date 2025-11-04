# Instarep.ly Backend API

This is the backend API for the Instarep.ly iOS keyboard app. It securely proxies requests to OpenAI's API, keeping your API key safe on the server.

## Features

- **Sign in with Apple authentication** - Secure, privacy-focused user authentication
- **Usage-based limits** - Free tier with 50 requests/month per user
- **JWT token authentication** - Stateless, secure API access
- **User tracking** - Monthly usage limits with automatic reset
- **Secure OpenAI API key storage** - Never exposed to clients
- **Rate limiting** - 10 requests per minute per device (prevents spam)
- **Support for custom reply settings** - Tone, style, length, emojis
- **Serverless deployment** - Easy deployment on Vercel

## Local Development

1. Install dependencies:
```bash
cd backend
npm install
```

2. Create a `.env` file:
```bash
cp .env.example .env
```

3. Add your OpenAI API key to `.env`:
```
OPENAI_API_KEY=sk-your-actual-key-here
```

4. Run locally:
```bash
npm run dev
```

The API will be available at `http://localhost:3000/api/generate-reply`

## Deployment to Vercel

### First Time Setup

1. Install Vercel CLI:
```bash
npm install -g vercel
```

2. Login to Vercel:
```bash
vercel login
```

3. Deploy:
```bash
cd backend
vercel
```

4. Add environment variables:

```bash
# OpenAI API Key
vercel env add OPENAI_API_KEY
# Paste your OpenAI API key

# JWT Secret (generate with: openssl rand -base64 32)
vercel env add JWT_SECRET
# Paste a secure random string

# Apple Client ID (your app's bundle identifier)
vercel env add APPLE_CLIENT_ID
# Enter: com.bontecou.InstaReply
```

For each variable, select "Production", "Preview", and "Development"

5. Deploy to production:
```bash
npm run deploy
```

### Subsequent Deployments

Just run:
```bash
npm run deploy
```

Your API will be live at `https://your-project.vercel.app/api/generate-reply`

## API Endpoints

### POST /api/auth

Authenticate a user with Sign in with Apple and get an access token.

**Request Body:**
```json
{
  "identityToken": "eyJh...AppleSignInToken"
}
```

**Response (Success):**
```json
{
  "accessToken": "eyJh...JWTToken",
  "user": {
    "id": "001234.abc...",
    "email": "user@example.com",
    "tier": "free",
    "createdAt": 1234567890
  },
  "usage": {
    "usageCount": 5,
    "usageLimit": 50,
    "remainingRequests": 45,
    "resetAt": 1234567890000,
    "tier": "free"
  }
}
```

### GET /api/user-stats

Get current user's usage statistics.

**Headers:**
```
Authorization: Bearer <access-token>
```

**Response (Success):**
```json
{
  "usage": {
    "usageCount": 25,
    "usageLimit": 50,
    "remainingRequests": 25,
    "resetAt": 1234567890000,
    "tier": "free"
  }
}
```

### POST /api/generate-reply

Generate an AI reply to a social media comment. **Requires authentication.**

**Headers:**
```
Authorization: Bearer <access-token>
```

**Request Body:**
```json
{
  "comment": "This is awesome!",
  "deviceId": "optional-unique-device-id",
  "settings": {
    "tone": "friendly",
    "style": "casual",
    "maxLength": 100,
    "includeEmojis": true,
    "customPrompt": "optional custom system prompt"
  }
}
```

**Response (Success):**
```json
{
  "reply": "Thank you so much! 😊",
  "usage": {
    "promptTokens": 50,
    "completionTokens": 10,
    "totalTokens": 60
  },
  "userUsage": {
    "remainingRequests": 44,
    "resetAt": 1234567890000
  }
}
```

**Response (Rate Limited):**
```json
{
  "error": "Rate limit exceeded",
  "retryAfter": 45,
  "message": "Too many requests. Please try again in 45 seconds."
}
```

**Response (Error):**
```json
{
  "error": "OpenAI API error",
  "message": "Invalid API key"
}
```

## Rate Limiting & Usage Limits

### User-based Limits
- **Free Tier**: 50 requests per month per user
- Automatically resets on the 1st of each month
- Usage tracked per authenticated user
- Returns 429 status with reset date when limit exceeded

### Device-based Rate Limiting (Anti-spam)
- 10 requests per minute per device
- Prevents API abuse even with valid authentication
- Based on `deviceId` in request body or IP address
- Returns 429 status with retry-after when exceeded

## Security Notes

- **Authentication**: Sign in with Apple provides secure, privacy-focused user authentication
- **JWT Tokens**: Stateless authentication with 30-day expiration
- **OpenAI API Key**: Stored as environment variable on Vercel, never exposed to clients
- **Apple Token Verification**: Apple Sign In tokens verified server-side using Apple's public keys
- **User Privacy**: Only email and Apple user ID collected (email is optional)
- **Rate Limiting**: Dual-layer protection (per-user monthly limits + per-device rate limits)
- **No Passwords**: No password storage or management required
- **Environment Variables**: All secrets stored in Vercel environment variables, never committed to git

### Production Recommendations

For production deployment, consider upgrading:
- **Database**: Replace in-memory user storage with PostgreSQL/MongoDB
- **Rate Limiting**: Use Redis for distributed rate limiting across serverless instances
- **Analytics**: Add usage tracking, error monitoring (Sentry, LogRocket)
- **Monitoring**: Set up alerts for unusual activity or high costs
- **Caching**: Cache Apple's public keys to reduce external API calls
- **Payment Integration**: Add Stripe/RevenueCat for premium tiers

## Cost Monitoring

Monitor your OpenAI usage at: https://platform.openai.com/usage

Consider implementing:
- Usage quotas per device/user
- Monthly spending caps
- Analytics dashboard
- Alerts for unusual activity

## iOS App Configuration

After deploying the backend, update your iOS app:

1. **Update Backend URL** in `InstaReply/Shared/OpenAIService.swift` and `InstaReply/Shared/AuthService.swift`:
   ```swift
   private let backendURL = "https://your-actual-project.vercel.app"
   ```

2. **Enable Sign in with Apple** in Xcode:
   - Open your project in Xcode
   - Select your app target
   - Go to "Signing & Capabilities"
   - Click "+ Capability"
   - Add "Sign in with Apple"

3. **Configure App Bundle ID**:
   - Ensure your `APPLE_CLIENT_ID` in Vercel matches your app's bundle identifier
   - Default: `com.bontecou.InstaReply`

4. **Build and Test**:
   - Clean build folder (Cmd+Shift+K)
   - Build and run (Cmd+R)
   - Test Sign in with Apple flow
   - Verify keyboard authentication

## Authentication Flow

1. User opens the app → sees "Sign in with Apple" screen
2. User taps "Sign in with Apple" → Apple authentication dialog appears
3. App receives identity token from Apple
4. App sends token to `/api/auth` endpoint
5. Backend verifies token with Apple's servers
6. Backend creates/updates user and returns JWT access token
7. App stores JWT token in shared App Group storage
8. Keyboard and app use JWT token to authenticate API requests
9. Backend checks usage limits before processing each request
