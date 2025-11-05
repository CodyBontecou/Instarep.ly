# Keyboard Extension Authentication & Usage Architecture

## Summary
✅ **Yes, the keyboard extension enforces authentication and usage limits correctly!**

The keyboard doesn't directly check `getUserStats()` - instead, **all enforcement happens on the backend API**. This is the correct architecture for security and consistency.

## How It Works

### 1. Keyboard Extension (Client)
**File**: `InstaReply/InstaReplyKeyboard/KeyboardView.swift`

The keyboard is very simple:
1. Checks if user has auth token (line 48)
2. If yes, shows the UI and allows generating replies
3. When user taps "Generate Reply", calls `OpenAIService.generateReply()` (line 305)

### 2. OpenAI Service (Shared)
**File**: `InstaReply/Shared/OpenAIService.swift`

The service acts as a client:
1. Gets auth token from storage (line 70)
2. Makes POST request to backend: `https://instareply-backend.vercel.app/api/generate-reply` (line 16)
3. Sends auth token in `Authorization: Bearer <token>` header (line 92)
4. Handles 429 (rate limit exceeded) responses (lines 110-115)
5. Returns error to keyboard if limit exceeded

### 3. Backend API (Enforcement Layer)
**File**: `backend/api/generate-reply.ts`

The backend does **ALL the enforcement**:

#### A. Authentication Check (Lines 134-152)
```typescript
const authHeader = req.headers.authorization;
if (!authHeader || !authHeader.startsWith('Bearer ')) {
  return res.status(401).json({ error: 'Unauthorized' });
}

const decoded = verifyJWT(token);
userId = decoded.userId;
```

#### B. Usage Limit Check (Lines 161-171)
```typescript
const usageCheck = await canUserMakeRequest(userId);
if (!usageCheck.allowed) {
  return res.status(429).json({
    error: 'Usage limit exceeded',
    message: `You've reached your monthly limit of ${usageCheck.usageLimit} requests.`,
  });
}
```

This calls the Supabase function `can_user_make_request()` which:
- Checks user's tier (free/premium)
- Gets current usage count
- Returns:
  - Free: 50 requests/month limit
  - Premium: 1000 requests/month limit

#### C. Premium Feature Gating (Lines 173-186)
```typescript
const userTier = userStats?.tier || 'free';

// Custom prompts only for premium
if (body.settings?.customPrompt && userTier !== 'premium') {
  return res.status(403).json({
    error: 'Premium feature required',
    message: 'Custom prompt instructions are only available for Premium members.',
  });
}
```

#### D. Character Limit Enforcement (Lines 188-194)
```typescript
const maxAllowed = userTier === 'premium' ? 2000 : 280;
if (body.settings.maxLength > maxAllowed) {
  body.settings.maxLength = maxAllowed;
}
```

#### E. Increment Usage (After Successful Reply)
After generating the reply, the backend increments the usage count:
```typescript
await incrementUserUsage(userId);
```

### 4. Database Layer
**Location**: Supabase PostgreSQL

The database function `can_user_make_request()` (defined in `backend/docs/SUPABASE_DATABASE_SETUP.md:204-244`):

```sql
CREATE OR REPLACE FUNCTION can_user_make_request(p_user_id TEXT)
RETURNS TABLE(
  allowed BOOLEAN,
  usage_count INTEGER,
  usage_limit INTEGER,
  remaining_requests INTEGER,
  reset_at TIMESTAMPTZ
) AS $$
DECLARE
  v_tier TEXT;
  v_limit INTEGER;
  v_count INTEGER;
BEGIN
  -- Get user tier
  SELECT tier INTO v_tier FROM users WHERE id = p_user_id;

  -- Set limit based on tier
  v_limit := CASE
    WHEN v_tier = 'premium' THEN 1000
    ELSE 50
  END;

  -- Get current usage
  v_count := get_current_usage(p_user_id);

  -- Return allowed + stats
  RETURN QUERY SELECT
    v_count < v_limit AS allowed,
    v_count,
    v_limit,
    GREATEST(0, v_limit - v_count) AS remaining_requests,
    DATE_TRUNC('month', NOW() + INTERVAL '1 month') AS reset_at;
END;
$$ LANGUAGE plpgsql;
```

## Security Benefits

This architecture provides several security benefits:

1. **Client Can't Bypass Limits**: Even if someone modifies the iOS app, they can't bypass usage limits because the backend enforces them

2. **Consistent Enforcement**: All clients (main app, keyboard, future platforms) get the same limits

3. **Secure Token Validation**: JWT tokens are verified server-side, can't be faked

4. **Premium Feature Protection**: Free users can't access premium features even if they modify the app

5. **Rate Limiting**: Additional device-based rate limiting (10 requests/minute) prevents spam

## Flow Diagram

```
Keyboard Extension
       |
       | 1. User taps "Generate Reply"
       v
OpenAIService.generateReply()
       |
       | 2. POST /api/generate-reply
       | Authorization: Bearer <token>
       v
Backend API (generate-reply.ts)
       |
       | 3. Verify JWT token
       | 4. Check canUserMakeRequest(userId)
       |    - Query database for tier
       |    - Check usage count vs limit
       |    - Return allowed: true/false
       |
       +---> If not allowed:
       |     Return 429 "Usage limit exceeded"
       |
       +---> If allowed:
             | 5. Check premium features
             | 6. Call OpenAI API
             | 7. Increment usage count
             | 8. Return reply
             v
       OpenAIService receives reply
             |
             v
       Keyboard displays reply
```

## Error Handling

The keyboard handles backend errors gracefully:

**429 - Rate Limit Exceeded** (`OpenAIService.swift:110-115`)
```swift
case 429:
  if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
    throw InstaReplyError.networkError(errorResponse.message ?? "Rate limit exceeded")
  }
  throw InstaReplyError.rateLimitExceeded
```

**401 - Unauthorized** (backend automatically returns if token is invalid/expired)

**403 - Premium Feature Required** (if free user tries to use custom prompts)

## Testing

To verify this is working:

1. **Test Free Limit (50 requests)**:
   - Use the app/keyboard 50 times
   - 51st request should get 429 error: "You've reached your monthly limit of 50 requests"

2. **Test Premium Limit (1000 requests)**:
   - Subscribe to premium
   - Backend updates tier to 'premium'
   - Next request will have 1000 limit instead of 50

3. **Test Premium Features**:
   - As free user, try to use custom prompts (should get 403)
   - As premium user, custom prompts should work

4. **Test Token Expiration**:
   - Use expired/invalid token
   - Should get 401 Unauthorized

## Conclusion

✅ The keyboard extension **does** enforce authentication and usage limits
✅ Enforcement happens **server-side** for security
✅ The keyboard is just a UI that calls the backend API
✅ All limits are enforced consistently across all clients
✅ Premium features are properly gated

The fix we made to `getUserStats()` only affects the **display** in the main app (showing usage statistics). The actual **enforcement** was already working correctly in the backend!
