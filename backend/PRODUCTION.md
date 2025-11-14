# Production Deployment Guide

## Overview

This document outlines the production-ready features implemented for the Instarep.ly backend, including security enhancements, monitoring, and operational best practices.

## Production Features

### 1. **Environment-Based Configuration**

The backend automatically detects the environment using `NODE_ENV`:
- **Production**: Enforces strict security policies
- **Development/Sandbox**: Allows testing without strict validation

```bash
# Set in Vercel environment variables
NODE_ENV=production
```

### 2. **Apple Receipt Validation**

**Production Behavior:**
- ✅ ALWAYS validates Apple receipts
- ✅ Rejects purchases without valid receipts
- ✅ Validates against both production and sandbox Apple servers
- ✅ Verifies bundle ID matches expected value

**Development Behavior:**
- Allows empty receipts for simulator testing
- Warns when skipping validation

**Configuration:**
```bash
APPLE_SHARED_SECRET=your-app-store-shared-secret
APPLE_BUNDLE_ID=com.bontecou.InstaReply
```

### 3. **Apple Webhook JWS Signature Verification**

**Production Behavior:**
- ✅ Verifies JWS signatures using Apple's public keys
- ✅ Rejects webhooks with invalid signatures
- ✅ Protects against man-in-the-middle attacks

**Development Behavior:**
- Can skip verification for local testing
- Logs warnings when verification is skipped

**Emergency Override (USE WITH CAUTION):**
```bash
# Only use in development/testing!
SKIP_APPLE_JWS_VERIFICATION=true
```

### 4. **Race Condition Handling**

**Database Level:**
- Exception handling for concurrent transactions
- Idempotent credit additions
- Prevents double-crediting

**Webhook Level:**
- Retry logic with exponential backoff (500ms, 1s, 2s)
- Handles webhook arriving before purchase endpoint
- Duplicate notification detection

### 5. **Structured Logging**

**Production Format:**
```json
{
  "timestamp": "2025-11-14T12:00:00.000Z",
  "level": "info",
  "message": "Credit purchase",
  "context": {
    "action": "purchase",
    "userId": "user_123",
    "creditAmount": 50,
    "balance": 1245,
    "source": "api"
  },
  "environment": "production",
  "service": "credit-system"
}
```

**Log Types:**
- `info` - Normal operations
- `warn` - Warnings (skipped validation, etc.)
- `error` - Failures with stack traces
- `debug` - Detailed debugging (dev only)

**Specialized Logs:**
- `creditTransaction` - Credit purchases, deductions, refunds
- `webhook` - Webhook events and processing
- `security` - Security events, auth failures
- `performance` - Operation timing metrics

### 6. **Error Handling & Retries**

**Webhook Error Responses:**
- `503` (Service Unavailable) - Apple will retry (network errors, timeouts)
- `400` (Bad Request) - Apple won't retry (invalid data, signature failures)

**Error Classification:**
- Retryable: Network errors, database timeouts, temporary failures
- Non-retryable: Invalid signatures, malformed data, auth failures

### 7. **Monitoring & Alerting**

**Key Metrics to Monitor:**

1. **Credit Transactions:**
   - `metric: credit_transaction`
   - Fields: `action`, `userId`, `creditAmount`, `balance`, `source`

2. **Webhook Events:**
   - `metric: webhook_event`
   - Fields: `provider`, `type`, `status`, `durationMs`

3. **Performance:**
   - `metric: performance`
   - Fields: `operation`, `durationMs`

4. **Security Events:**
   - `metric: security_event`
   - Fields: `securityEvent`, `type`

**Recommended Alerts:**
```
# High error rate
error_count > 10 in 5 minutes

# Slow operations
durationMs > 5000 for credit_purchase

# Failed webhooks
webhook_event.status = "failed" count > 5 in 10 minutes

# Invalid signatures (potential attack)
securityEvent = "invalid_signature" count > 3 in 5 minutes
```

## Deployment Checklist

### Pre-Deployment

- [ ] Set `NODE_ENV=production` in Vercel
- [ ] Configure all environment variables (see `.env.example`)
- [ ] Run database migrations in production
- [ ] Test Apple receipt validation with TestFlight
- [ ] Verify webhook endpoint is accessible
- [ ] Set up log aggregation (Datadog, CloudWatch, etc.)

### Environment Variables (Required)

```bash
# Core
NODE_ENV=production
JWT_SECRET=<secure-random-string>

# Supabase
SUPABASE_URL=<your-supabase-url>
SUPABASE_SERVICE_ROLE_KEY=<your-service-role-key>

# Apple
APPLE_SHARED_SECRET=<app-store-connect-shared-secret>
APPLE_BUNDLE_ID=com.bontecou.InstaReply

# OpenAI
OPENAI_API_KEY=<your-openai-key>

# Cron
CRON_SECRET=<secure-random-string>
```

### Post-Deployment Verification

1. **Test Credit Purchase Flow:**
   ```bash
   # Check logs for:
   ✓ [credit-system] Credit purchase
   ✓ Receipt validated successfully
   ✓ JWS signature verified
   ```

2. **Test Webhook Processing:**
   ```bash
   # Trigger webhook from Apple
   # Check logs for:
   ✓ [webhook] Webhook received: apple/ONE_TIME_CHARGE
   ✓ [webhook] JWS signature verified
   ✓ [webhook] Webhook processed: apple/ONE_TIME_CHARGE
   ```

3. **Monitor Error Rates:**
   - Check Vercel logs for errors
   - Monitor alert channels
   - Review security events

## Log Aggregation Setup

### Datadog

```bash
# In Vercel, add Datadog integration
# Logs will automatically be forwarded
# Set up monitors for key metrics
```

### CloudWatch (AWS)

```javascript
// Use CloudWatch Logs integration
// Filter pattern: { $.level = "error" }
```

### Custom Integration

```javascript
// Parse JSON logs from Vercel
// Filter by service, level, metric
// Create dashboards and alerts
```

## Security Best Practices

### 1. Secrets Management
- ✅ Use Vercel environment variables (encrypted at rest)
- ✅ Rotate secrets regularly
- ❌ NEVER commit secrets to git
- ❌ NEVER log secrets

### 2. Rate Limiting
```typescript
// TODO: Implement with Upstash Redis
// Limit: 10 purchases per user per minute
```

### 3. Receipt Validation
- ✅ Always validate in production
- ✅ Check bundle ID matches
- ✅ Verify transaction ID exists in receipt

### 4. Webhook Security
- ✅ Verify JWS signatures
- ✅ Check duplicate notifications
- ✅ Use HTTPS only
- ✅ Validate payload structure

## Troubleshooting

### Issue: "Receipt validation required in production"
**Cause:** iOS app not sending receipt or receipt < 100 characters
**Fix:** Check iOS StoreKitService receipt fetching logic

### Issue: "JWS signature verification failed"
**Cause:** Invalid Apple webhook or expired keys
**Fix:** Verify webhook is from Apple, check JWKS URL accessibility

### Issue: "User not found for transaction" (webhook)
**Cause:** Race condition - webhook arrived before purchase endpoint
**Fix:** Already implemented retry logic, should self-resolve

### Issue: "Transaction already processed"
**Cause:** Duplicate request (idempotent behavior)
**Fix:** This is expected, not an error

## Performance Optimization

### Current Performance
- Receipt validation: 500-1000ms (synchronous)
- Webhook processing: < 500ms
- Database operations: < 100ms

### Future Optimizations
1. **Async Receipt Validation:**
   - Move to background queue (Vercel Queue)
   - Return 202 Accepted immediately
   - Process in background worker

2. **Caching:**
   - Cache Apple JWKS keys (reduces verification time)
   - Cache product configurations

3. **Database:**
   - Add indexes on transaction_id lookups (already done)
   - Consider read replicas for high traffic

## Rollback Procedure

If issues occur in production:

1. **Immediate:** Revert deployment in Vercel
2. **Database:** Migrations are backward-compatible
3. **Webhooks:** Apple will retry failed webhooks
4. **Credits:** Check for double-credits, run reconciliation

## Support & Monitoring

### Health Checks
- Endpoint: `/api/health` (TODO: Implement)
- Expected response: `{ "status": "healthy" }`

### Key Dashboards
1. Credit Purchase Success Rate
2. Webhook Processing Time
3. Error Rate by Service
4. Active Users & Credit Balance

## Changelog

### v2.0.0 - Production Ready (2025-11-14)
- ✅ Environment-based configuration
- ✅ Enforced receipt validation in production
- ✅ JWS signature verification for webhooks
- ✅ Structured logging with JSON format
- ✅ Race condition handling
- ✅ Improved error handling and retries
- ✅ Performance monitoring
- ✅ Security hardening

### v1.0.0 - Initial Release
- Basic credit purchase flow
- Apple webhook integration
- Receipt validation (development mode)
