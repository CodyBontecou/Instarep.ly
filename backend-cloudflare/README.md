# Instarep.ly Backend - Cloudflare Workers + D1

A serverless backend for Instarep.ly built on Cloudflare Workers with D1 (SQLite) database.

## Architecture

- **Cloudflare Workers** - Serverless compute
- **Cloudflare D1** - SQLite database (replaces Supabase)
- **Cloudflare KV** - Rate limiting storage
- **Hono** - Lightweight web framework
- **Jose** - JWT handling

## Prerequisites

- Node.js 18+
- Wrangler CLI (`npm install -g wrangler`)
- Cloudflare account

## Setup

### 1. Login to Cloudflare

```bash
wrangler login
```

### 2. Create the D1 Database

```bash
# Create production database
npm run db:create

# Create staging database (optional)
npm run db:create:staging
```

After running these commands, you'll get database IDs. Update `wrangler.toml`:

```toml
[[d1_databases]]
binding = "DB"
database_name = "instarep-ly-db"
database_id = "YOUR_DATABASE_ID_HERE"
```

### 3. Run Database Migrations

```bash
# Apply migrations locally (for dev)
npm run db:migrate

# Apply migrations to production
npm run db:migrate:remote

# Apply migrations to staging
npm run db:migrate:staging
```

### 4. Set Secrets

```bash
# JWT secret for auth tokens
wrangler secret put JWT_SECRET

# Google AI API key (for Gemini)
wrangler secret put GOOGLE_AI_API_KEY

# Apple Sign In
wrangler secret put APPLE_CLIENT_ID
wrangler secret put APPLE_SHARED_SECRET

# Cron secret
wrangler secret put CRON_SECRET

# Optional: OpenAI and Anthropic
wrangler secret put OPENAI_API_KEY
wrangler secret put ANTHROPIC_API_KEY
```

### 5. Create KV Namespace (if not exists)

```bash
wrangler kv namespace create RATE_LIMIT_KV
```

Update the ID in `wrangler.toml`.

## Development

```bash
# Install dependencies
npm install

# Start local dev server
npm run dev
```

The server runs at `http://localhost:3001`

## Deployment

```bash
# Deploy to production
npm run deploy

# Deploy to staging
npm run deploy:staging
```

## API Endpoints

### Authentication
- `POST /api/auth` - Sign in with Apple/Google

### Profiles
- `GET /api/profiles` - List profiles
- `GET /api/profiles/default` - Get default profile
- `GET /api/profiles/:id` - Get profile
- `POST /api/profiles` - Create profile
- `PUT /api/profiles/:id` - Update profile
- `DELETE /api/profiles/:id` - Delete profile
- `POST /api/profiles/:id/default` - Set default

### Generation
- `POST /api/generate-reply` - Generate AI reply

### Credits
- `GET /api/user-stats` - Get user credits/stats
- `POST /api/credit-purchase` - Process credit purchase

### Webhooks
- `POST /api/webhooks/apple` - Apple App Store webhook

### System
- `GET /` - Health check
- `POST /api/refresh` - Refresh JWT token

## Database Commands

```bash
# Open local D1 shell
npm run db:shell "SELECT * FROM users;"

# Open remote D1 shell
npm run db:shell:remote "SELECT * FROM users;"
```

## Environment Variables

| Variable | Description |
|----------|-------------|
| `JWT_SECRET` | Secret for signing JWTs |
| `GOOGLE_AI_API_KEY` | Google AI (Gemini) API key |
| `OPENAI_API_KEY` | OpenAI API key (optional) |
| `ANTHROPIC_API_KEY` | Anthropic API key (optional) |
| `APPLE_CLIENT_ID` | Apple Sign In client ID |
| `APPLE_SHARED_SECRET` | Apple shared secret |
| `CRON_SECRET` | Secret for cron endpoint |
| `ENVIRONMENT` | `production` or `staging` |

## Credit System

- **Free Credits**: 3 per day (resets at midnight UTC)
- **Purchased Credits**: Never expire
- Cron job resets daily free credits at midnight UTC

## Monitoring

```bash
# Tail logs
npm run tail
```
