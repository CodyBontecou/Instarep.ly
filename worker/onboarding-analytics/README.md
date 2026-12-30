# Instarep.ly Onboarding Analytics Worker

Cloudflare Worker + D1 ingestion endpoint for Instarep.ly's privacy-safe onboarding, freemium, generation, and purchase funnel analytics.

## Privacy contract

The worker and Swift client only accept coarse, allowlisted fields:

- experiment/variant IDs
- app version/build and platform
- onboarding step IDs (`welcome`, `keyboard_setup`, `full_access`, `ready`)
- generation surface (`main_app`, `keyboard_extension`)
- free-generation counts and limit
- paywall context, StoreKit product ID, purchase outcome
- keyboard permission status and coarse error category

Do **not** store clipboard text, generated replies, profile names, custom prompts, language selections, URLs, paths, raw request IPs, user agents, or device names. The client IP is used only as a transient rate-limit key (Workers Rate Limiting binding) and is never stored or logged.

Abuse limits: per-IP and per-install rate limits (429), batches limited to 10 events from a single install ID, a daily row cap (`MAX_DAILY_ROWS`), and a daily cron that deletes rows older than `RETENTION_DAYS`.

## Local development

```bash
cd worker/onboarding-analytics
npm install
npm test
npm run typecheck
npm run db:migrate:local
npm run dev
```

The mobile client accepts a local endpoint in DEBUG:

```bash
ONBOARDING_ANALYTICS_ENABLED=1 \
ONBOARDING_ANALYTICS_ENDPOINT_URL=http://localhost:8787 \
# launch from Xcode with these environment variables
```

## Deployment

```bash
cd worker/onboarding-analytics
npm run db:create
# Paste returned database_id into wrangler.toml
npm run db:migrate:remote
npm run deploy
```

Production deployment:

```text
Worker: instareply-onboarding-analytics
Endpoint: https://instareply-onboarding-analytics.costream.workers.dev
D1 database: instareply-onboarding-analytics
D1 database ID: d40d509a-207d-4363-a682-46602eb25040
```

The Swift transport defaults to that endpoint in Release builds. Override with `ONBOARDING_ANALYTICS_ENDPOINT_URL` in the app Info.plist/build settings if a custom domain is used.

## Queries

```bash
npm run query:recent
npm run query:funnel
```

Activation funnel query summarizes:

- onboarded users (`instareply_onboarding_completed`)
- activated users (`instareply_generation_succeeded`)
- paywall views (`instareply_paywall_shown`)
- successful purchases (`instareply_purchase_finished` with `purchaseOutcome=succeeded`)

## After merge (owner)

Rollout steps; they do not block the merge. **The abuse protection is not live until the worker is deployed**: merging does not deploy it (CI only runs checks and `wrangler deploy --dry-run`).

1. Deploy: `npm run deploy` in `worker/onboarding-analytics`.
2. In the Cloudflare dashboard confirm the `IP_RATE_LIMITER` and `INSTALL_RATE_LIMITER` bindings and the daily cron trigger appear on the worker, and that namespace IDs 3701/3702 are unused elsewhere in the account.
3. Send a burst of requests to `/v1/events` to confirm a 429; confirm worker logs show no `rate_limiter_binding_missing` lines.
4. Set Cloudflare billing/usage notifications for D1 and Workers, and check whether `INGEST_TOKEN` or a dashboard rate-limiting rule already exists.
