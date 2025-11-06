# Backend API Changes for Credit System

## Overview
The app is moving from a subscription model (30 free/month, 1000 premium/month) to a credit-based system with:
- **Free users**: 10 credits per day (resets at midnight UTC)
- **Paid credits**: Purchase credits that never expire and accumulate

## New API Endpoints

### 1. POST `/api/credit-purchase`
**Purpose**: Process Apple StoreKit credit purchases

**Request Headers**:
```
Authorization: Bearer {token}
Content-Type: application/json
```

**Request Body**:
```json
{
  "userId": "string",
  "receipt": "base64-encoded-receipt-data",
  "transactionId": "string",
  "productId": "credits_50" | "credits_1000",
  "creditAmount": 50 | 1000
}
```

**Response**:
```json
{
  "success": true,
  "creditBalance": 1050,
  "transactionId": "string"
}
```

**Status Codes**:
- `200`: Success
- `400`: Invalid request
- `401`: Unauthorized
- `409`: Transaction already processed (idempotency)

### 2. GET `/api/user-stats` (MODIFIED)
**Purpose**: Get user's credit statistics

**Request Headers**:
```
Authorization: Bearer {token}
```

**NEW Response Body**:
```json
{
  "creditBalance": 1000,
  "dailyFreeUsed": 5,
  "dailyFreeLimit": 10,
  "dailyResetAt": 1704153600000,
  "totalUsedToday": 8
}
```

**Field Descriptions**:
- `creditBalance`: Total purchased credits (never expires)
- `dailyFreeUsed`: Number of free credits used today (0-10)
- `dailyFreeLimit`: Always 10 for all users
- `dailyResetAt`: Unix timestamp (ms) of next midnight UTC
- `totalUsedToday`: Total credits used today (free + paid)

**Status Codes**:
- `200`: Success
- `401`: Unauthorized

### 3. POST `/api/generate-reply` (MODIFIED)
**Purpose**: Generate AI reply and deduct credits

**Request** (unchanged):
```json
{
  "comment": "string",
  "deviceId": "string",
  "settings": { ... }
}
```

**NEW Credit Deduction Logic**:
1. Check if user has available credits (free or purchased)
2. Deduct from free credits first (if available today)
3. Then deduct from purchased credits
4. Return 429 if insufficient credits

**Modified Response on Rate Limit**:
```json
{
  "error": "insufficient_credits",
  "message": "You have 0 credits remaining. Free credits reset at midnight UTC or purchase more credits.",
  "creditBalance": 0,
  "dailyFreeRemaining": 0,
  "dailyResetAt": 1704153600000
}
```

**Status Codes**:
- `200`: Success
- `401`: Unauthorized
- `429`: Insufficient credits

## Removed Endpoints

### DELETE `/api/apple-receipt`
**Reason**: No longer needed. Replaced by `/api/credit-purchase`

### DELETE `/api/sync-subscription`
**Reason**: No longer using subscriptions

## Database Schema Changes

### User Table Modifications

**REMOVE** these fields:
```sql
subscription_tier VARCHAR (was "free" or "premium")
subscription_expires_at TIMESTAMP
usage_count INT
usage_limit INT
reset_at TIMESTAMP
```

**ADD** these fields:
```sql
credit_balance INT DEFAULT 0 -- Purchased credits (never expires)
daily_free_used INT DEFAULT 0 -- Free credits used today
daily_reset_at TIMESTAMP DEFAULT (next midnight UTC)
total_used_today INT DEFAULT 0 -- Total credits used today
```

### New Transaction Table (Recommended)

```sql
CREATE TABLE credit_transactions (
  id UUID PRIMARY KEY,
  user_id UUID REFERENCES users(id),
  transaction_id VARCHAR UNIQUE, -- Apple transaction ID
  product_id VARCHAR, -- "credits_50" or "credits_1000"
  credit_amount INT,
  receipt_data TEXT,
  created_at TIMESTAMP DEFAULT NOW(),
  processed BOOLEAN DEFAULT TRUE
);

CREATE INDEX idx_credit_transactions_user ON credit_transactions(user_id);
CREATE INDEX idx_credit_transactions_transaction ON credit_transactions(transaction_id);
```

## Daily Reset Cron Job

**NEW REQUIREMENT**: Implement cron job to reset daily free credits at midnight UTC

```javascript
// Runs every day at 00:00 UTC
cron.schedule('0 0 * * *', async () => {
  await db.query(`
    UPDATE users
    SET daily_free_used = 0,
        daily_reset_at = (CURRENT_DATE + INTERVAL '1 day')::timestamp
    WHERE daily_reset_at <= NOW()
  `);
});
```

## Credit Deduction Logic

**Priority**: Free credits first, then purchased credits

```javascript
async function deductCredit(userId) {
  const user = await getUser(userId);

  // Check if daily reset needed
  if (Date.now() >= user.daily_reset_at) {
    user.daily_free_used = 0;
    user.daily_reset_at = getNextMidnightUTC();
  }

  // Calculate available credits
  const dailyFreeRemaining = user.daily_free_limit - user.daily_free_used;
  const totalAvailable = dailyFreeRemaining + user.credit_balance;

  if (totalAvailable <= 0) {
    throw new InsufficientCreditsError();
  }

  // Deduct from free first
  if (dailyFreeRemaining > 0) {
    await db.query(`
      UPDATE users
      SET daily_free_used = daily_free_used + 1,
          total_used_today = total_used_today + 1
      WHERE id = $1
    `, [userId]);
  } else {
    // Deduct from purchased credits
    await db.query(`
      UPDATE users
      SET credit_balance = credit_balance - 1,
          total_used_today = total_used_today + 1
      WHERE id = $1
    `, [userId]);
  }
}
```

## Idempotency

**CRITICAL**: Implement idempotency for `/api/credit-purchase`

```javascript
// Check if transaction already processed
const existing = await db.query(
  'SELECT * FROM credit_transactions WHERE transaction_id = $1',
  [transactionId]
);

if (existing.rows.length > 0) {
  return { success: true, message: 'Transaction already processed' };
}

// Process new transaction...
```

## Migration Steps

1. **Database Migration**:
   - Create `credit_transactions` table
   - Add new credit fields to `users` table
   - Migrate existing data (set all users to `credit_balance = 0`)
   - Remove old subscription fields

2. **Deploy Backend Changes**:
   - Implement new `/api/credit-purchase` endpoint
   - Modify `/api/user-stats` response
   - Update `/api/generate-reply` credit deduction logic
   - Set up daily reset cron job

3. **Testing**:
   - Test credit purchase flow with sandbox receipts
   - Verify daily reset logic
   - Test credit deduction priority (free → paid)
   - Test insufficient credits error handling

## Product IDs

Configure these in App Store Connect as **Consumable** products:

- `credits_50`: $0.99 USD → 50 credits
- `credits_1000`: $9.99 USD → 1000 credits

## Security Considerations

1. **Receipt Validation**: Always verify Apple receipts server-side
2. **Idempotency**: Prevent duplicate credit grants
3. **Race Conditions**: Use database transactions for credit deductions
4. **Audit Trail**: Log all credit transactions

## Testing Checklist

- [ ] Credit purchase with `credits_50` product
- [ ] Credit purchase with `credits_1000` product
- [ ] Multiple credit purchases (accumulation)
- [ ] Daily free credit usage (0-10)
- [ ] Daily free credit reset at midnight UTC
- [ ] Credit deduction priority (free first)
- [ ] Insufficient credits error (429)
- [ ] Idempotency (duplicate transaction IDs)
- [ ] Receipt validation failure handling
