export interface Env {
  DB: D1Database;
  INGEST_TOKEN?: string;
  MAX_BATCH_SIZE?: string;
  MAX_DAILY_ROWS?: string;
  RETENTION_DAYS?: string;
  IP_RATE_LIMITER?: RateLimiter;
  INSTALL_RATE_LIMITER?: RateLimiter;
}

interface RateLimiter {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

type AnalyticsValue = string | number;
type AnalyticsProperties = Record<string, AnalyticsValue>;

type AnalyticsEventRow = {
  id: string;
  installId: string;
  eventName: string;
  properties: AnalyticsProperties;
};

const MAX_BODY_BYTES = 64 * 1024;
const DEFAULT_MAX_BATCH_SIZE = 10;
const DEFAULT_RETENTION_DAYS = 90;

const EVENT_NAMES = new Set([
  "instareply_onboarding_started",
  "instareply_onboarding_step_viewed",
  "instareply_onboarding_settings_opened",
  "instareply_onboarding_completed",
  "instareply_keyboard_permission_recorded",
  "instareply_generation_started",
  "instareply_generation_succeeded",
  "instareply_generation_failed",
  "instareply_generation_blocked_by_quota",
  "instareply_free_generation_used",
  "instareply_paywall_shown",
  "instareply_paywall_cta_tapped",
  "instareply_purchase_started",
  "instareply_purchase_finished",
  "instareply_restore_started",
  "instareply_restore_finished",
]);

const STRING_PROPERTY_KEYS = new Set([
  "experimentId",
  "variantId",
  "appVersion",
  "buildNumber",
  "platform",
  "onboardingStep",
  "generationSurface",
  "paywallContext",
  "productId",
  "purchaseOutcome",
  "permissionStatus",
  "errorCategory",
]);

const INTEGER_PROPERTY_KEYS = new Set([
  "onboardingStepIndex",
  "onboardingStepCount",
  "freeGenerationsUsed",
  "freeGenerationsRemaining",
  "freeGenerationLimit",
]);

const ALLOWED_PROPERTY_KEYS = new Set([
  ...STRING_PROPERTY_KEYS,
  ...INTEGER_PROPERTY_KEYS,
]);

const KNOWN_EXPERIMENT_IDS = new Set(["onboarding_freemium_activation"]);
const KNOWN_VARIANT_IDS = new Set(["baseline_20_free"]);
const PLATFORMS = new Set(["ios"]);
const ONBOARDING_STEPS = new Set(["welcome", "keyboard_setup", "full_access", "ready"]);
const GENERATION_SURFACES = new Set(["main_app", "keyboard_extension"]);
const PAYWALL_CONTEXTS = new Set([
  "onboarding",
  "generation_quota",
  "settings",
  "deep_link",
  "app_tester",
  "keyboard",
  "restore",
]);
const PRODUCT_IDS = new Set(["com.bontecou.InstaReply.unlimited"]);
const PURCHASE_OUTCOMES = new Set(["started", "succeeded", "failed", "cancelled", "pending", "not_found"]);
const PERMISSION_STATUSES = new Set([
  "keyboard_full_access_enabled",
  "keyboard_full_access_disabled",
  "unavailable",
  "unknown",
]);
const ERROR_CATEGORIES = new Set([
  "apple_intelligence_unavailable",
  "generation_failed",
  "empty_response",
  "rate_limited",
  "quota_exhausted",
  "purchase_state_unavailable",
  "persistent_store_unavailable",
  "network_unavailable",
  "store_unavailable",
  "user_cancelled",
  "pending",
  "verification_failed",
  "configuration_unavailable",
  "unknown",
]);

const IDENTIFIER_RE = /^[a-z0-9._-]{1,80}$/;
const APP_VERSION_RE = /^\d+(?:\.\d+){0,3}$/;
const BUILD_NUMBER_RE = /^\d{1,12}$/;
const INSTALL_ID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const RAW_DATE_PATTERNS = [
  /(?:^|[^0-9])(?:19|20)\d{2}[-_.](?:0[1-9]|1[0-2])[-_.](?:0[1-9]|[12]\d|3[01])(?:$|[^0-9])/,
  /(?:^|[^0-9])(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?:$|[^0-9])/,
];
const SENSITIVE_IDENTIFIER_TOKENS = [
  "clipboard",
  "comment",
  "message",
  "reply",
  "generated",
  "profile",
  "prompt",
  "username",
  "user_name",
  "email",
  "phone",
  "address",
  "password",
  "token",
  "secret",
  "url",
  "link",
  "file",
  "folder",
  "path",
  "documents",
  "desktop",
  "downloads",
  "icloud",
];

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const pathname = normalizedPathname(url.pathname);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (request.method === "GET" && pathname === "/health") {
      return json({ ok: true, service: "instareply-onboarding-analytics" });
    }

    if (request.method === "POST" && pathname === "/v1/events") {
      return ingestEvents(request, env);
    }

    return json({ ok: false, error: "not_found" }, 404);
  },

  async scheduled(_controller: ScheduledController, env: Env): Promise<void> {
    await env.DB.prepare(
      "DELETE FROM onboarding_events WHERE received_at < strftime('%Y-%m-%dT%H:%M:%fZ', 'now', ?)",
    ).bind(`-${retentionDays(env)} days`).run();
  },
};

async function ingestEvents(request: Request, env: Env): Promise<Response> {
  const authError = authorize(request, env);
  if (authError) return authError;

  // The IP is only a transient rate-limit key; it is never stored or logged.
  // Fail open (so local dev and an unconfigured deploy keep working) but make the
  // missing protection visible in the worker logs. No IP or install ID is logged.
  for (const name of ["IP_RATE_LIMITER", "INSTALL_RATE_LIMITER"] as const) {
    if (!env[name]) console.error(`rate_limiter_binding_missing: ${name} is not configured; requests are not rate limited`);
  }

  if (env.IP_RATE_LIMITER) {
    const ip = request.headers.get("cf-connecting-ip") ?? "unknown";
    const { success } = await env.IP_RATE_LIMITER.limit({ key: ip });
    if (!success) return json({ ok: false, error: "rate_limited" }, 429);
  }

  const contentLength = Number(request.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) && contentLength > MAX_BODY_BYTES) {
    return json({ ok: false, error: "body_too_large" }, 413);
  }

  const rawBody = await request.text();
  if (new TextEncoder().encode(rawBody).byteLength > MAX_BODY_BYTES) {
    return json({ ok: false, error: "body_too_large" }, 413);
  }

  let body: unknown;
  try {
    body = JSON.parse(rawBody);
  } catch {
    return json({ ok: false, error: "invalid_json" }, 400);
  }

  let rows: AnalyticsEventRow[];
  try {
    rows = normalizeIngestBody(body, maxBatchSize(env));
  } catch (error) {
    return json({ ok: false, error: error instanceof Error ? error.message : "invalid_payload" }, 400);
  }

  if (rows.length === 0) {
    return json({ ok: false, error: "empty_batch" }, 400);
  }

  if (env.INSTALL_RATE_LIMITER) {
    const { success } = await env.INSTALL_RATE_LIMITER.limit({ key: rows[0].installId });
    if (!success) return json({ ok: false, error: "rate_limited" }, 429);
  }

  const dailyCap = Number(env.MAX_DAILY_ROWS ?? "");
  if (Number.isInteger(dailyCap) && dailyCap > 0) {
    const result = await env.DB.prepare(
      "SELECT COUNT(*) AS n FROM onboarding_events WHERE received_at >= strftime('%Y-%m-%dT00:00:00Z', 'now')",
    ).first<{ n: number }>();
    if ((result?.n ?? 0) + rows.length > dailyCap) {
      return json({ ok: false, error: "daily_cap_reached" }, 429);
    }
  }

  const insert = env.DB.prepare(`
    INSERT OR IGNORE INTO onboarding_events (
      id,
      received_at,
      install_id,
      event_name,
      experiment_id,
      variant_id,
      app_version,
      build_number,
      platform,
      onboarding_step,
      onboarding_step_index,
      onboarding_step_count,
      generation_surface,
      paywall_context,
      free_generations_used,
      free_generations_remaining,
      free_generation_limit,
      product_id,
      purchase_outcome,
      permission_status,
      error_category,
      payload_json
    ) VALUES (?, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
  `);

  await env.DB.batch(rows.map((row) => insert.bind(
    row.id,
    row.installId,
    row.eventName,
    stringProperty(row.properties, "experimentId"),
    stringProperty(row.properties, "variantId"),
    stringProperty(row.properties, "appVersion"),
    stringProperty(row.properties, "buildNumber"),
    stringProperty(row.properties, "platform"),
    stringProperty(row.properties, "onboardingStep"),
    integerProperty(row.properties, "onboardingStepIndex"),
    integerProperty(row.properties, "onboardingStepCount"),
    stringProperty(row.properties, "generationSurface"),
    stringProperty(row.properties, "paywallContext"),
    integerProperty(row.properties, "freeGenerationsUsed"),
    integerProperty(row.properties, "freeGenerationsRemaining"),
    integerProperty(row.properties, "freeGenerationLimit"),
    stringProperty(row.properties, "productId"),
    stringProperty(row.properties, "purchaseOutcome"),
    stringProperty(row.properties, "permissionStatus"),
    stringProperty(row.properties, "errorCategory"),
    JSON.stringify({ eventName: row.eventName, properties: row.properties }),
  )));

  return json({ ok: true, accepted: rows.length });
}

function normalizeIngestBody(body: unknown, maxBatch: number): AnalyticsEventRow[] {
  if (!isObject(body)) throw new Error("payload_must_be_object");

  const batchInstallId = optionalString(body.installId);
  const incomingEvents = Array.isArray(body.events) ? body.events : [body];

  if (incomingEvents.length > maxBatch) throw new Error("batch_too_large");

  const rows = incomingEvents.map((event) => normalizeEvent(event, batchInstallId));
  if (new Set(rows.map((row) => row.installId)).size > 1) throw new Error("mixed_install_ids");
  return rows;
}

function normalizeEvent(event: unknown, batchInstallId: string | undefined): AnalyticsEventRow {
  if (!isObject(event)) throw new Error("event_must_be_object");

  const eventName = requiredString(event.eventName, "eventName");
  if (!EVENT_NAMES.has(eventName)) throw new Error("unknown_event_name");

  const eventId = validateEventId(optionalString(event.eventId) ?? optionalString(event.id));
  const installId = validateInstallId(optionalString(event.installId) ?? batchInstallId);
  const properties = normalizeProperties(isObject(event.properties) ? event.properties : {});

  return {
    id: eventId,
    installId,
    eventName,
    properties,
  };
}

function normalizeProperties(properties: Record<string, unknown>): AnalyticsProperties {
  const normalized: AnalyticsProperties = {};

  for (const [key, value] of Object.entries(properties)) {
    if (!ALLOWED_PROPERTY_KEYS.has(key)) throw new Error(`unknown_property:${key}`);

    if (STRING_PROPERTY_KEYS.has(key)) {
      normalized[key] = validateStringProperty(key, value);
      continue;
    }

    if (INTEGER_PROPERTY_KEYS.has(key)) {
      normalized[key] = validateIntegerProperty(key, value);
    }
  }

  return normalized;
}

function validateStringProperty(key: string, value: unknown): string {
  if (typeof value !== "string") throw new Error(`invalid_property_type:${key}`);

  switch (key) {
    case "experimentId":
      return validateKnownIdentifier(key, value, KNOWN_EXPERIMENT_IDS);
    case "variantId":
      return validateKnownIdentifier(key, value, KNOWN_VARIANT_IDS);
    case "appVersion":
      if (!APP_VERSION_RE.test(value)) throw new Error(`invalid_property:${key}`);
      return value;
    case "buildNumber":
      if (!BUILD_NUMBER_RE.test(value)) throw new Error(`invalid_property:${key}`);
      return value;
    case "platform":
      return validateSetValue(key, value, PLATFORMS);
    case "onboardingStep":
      return validateSetValue(key, value, ONBOARDING_STEPS);
    case "generationSurface":
      return validateSetValue(key, value, GENERATION_SURFACES);
    case "paywallContext":
      return validateSetValue(key, value, PAYWALL_CONTEXTS);
    case "productId":
      return validateSetValue(key, value, PRODUCT_IDS);
    case "purchaseOutcome":
      return validateSetValue(key, value, PURCHASE_OUTCOMES);
    case "permissionStatus":
      return validateSetValue(key, value, PERMISSION_STATUSES);
    case "errorCategory":
      return validateSetValue(key, value, ERROR_CATEGORIES);
    default:
      throw new Error(`unknown_property:${key}`);
  }
}

function validateIntegerProperty(key: string, value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value)) throw new Error(`invalid_property_type:${key}`);

  if (key === "freeGenerationsUsed" || key === "freeGenerationsRemaining") {
    if (value < 0 || value > 20) throw new Error(`invalid_property:${key}`);
    return value;
  }

  if (key === "freeGenerationLimit") {
    if (value < 1 || value > 100) throw new Error(`invalid_property:${key}`);
    return value;
  }

  if (key === "onboardingStepIndex") {
    if (value < 0 || value > 20) throw new Error(`invalid_property:${key}`);
    return value;
  }

  if (key === "onboardingStepCount") {
    if (value < 1 || value > 20) throw new Error(`invalid_property:${key}`);
    return value;
  }

  throw new Error(`unknown_property:${key}`);
}

function validateKnownIdentifier(key: string, value: string, knownValues: Set<string>): string {
  if (!IDENTIFIER_RE.test(value)) throw new Error(`invalid_property:${key}`);
  if (RAW_DATE_PATTERNS.some((pattern) => pattern.test(value))) throw new Error(`invalid_property:${key}`);
  if (containsSensitiveIdentifierToken(value)) throw new Error(`invalid_property:${key}`);
  if (!knownValues.has(value)) throw new Error(`unknown_property_value:${key}`);
  return value;
}

function validateSetValue(key: string, value: string, allowedValues: Set<string>): string {
  if (!allowedValues.has(value)) throw new Error(`unknown_property_value:${key}`);
  return value;
}

function validateEventId(value: string | undefined): string {
  if (!value || !INSTALL_ID_RE.test(value)) throw new Error("invalid_event_id");
  return value.toLowerCase();
}

function validateInstallId(value: string | undefined): string {
  if (!value || !INSTALL_ID_RE.test(value)) throw new Error("invalid_install_id");
  return value.toLowerCase();
}

function containsSensitiveIdentifierToken(value: string): boolean {
  const normalized = value.replace(/[.-]/g, "_").toLowerCase();
  return SENSITIVE_IDENTIFIER_TOKENS.some((token) => normalized.includes(token));
}

function authorize(request: Request, env: Env): Response | undefined {
  if (!env.INGEST_TOKEN) return undefined;

  const expected = `Bearer ${env.INGEST_TOKEN}`;
  if (request.headers.get("authorization") === expected) return undefined;

  return json({ ok: false, error: "unauthorized" }, 401);
}

function retentionDays(env: Env): number {
  const parsed = Number(env.RETENTION_DAYS ?? DEFAULT_RETENTION_DAYS);
  return Number.isInteger(parsed) && parsed > 0 ? parsed : DEFAULT_RETENTION_DAYS;
}

function maxBatchSize(env: Env): number {
  const parsed = Number(env.MAX_BATCH_SIZE ?? DEFAULT_MAX_BATCH_SIZE);
  return Number.isInteger(parsed) && parsed > 0 ? Math.min(parsed, DEFAULT_MAX_BATCH_SIZE) : DEFAULT_MAX_BATCH_SIZE;
}

function stringProperty(properties: AnalyticsProperties, key: string): string | null {
  const value = properties[key];
  return typeof value === "string" ? value : null;
}

function integerProperty(properties: AnalyticsProperties, key: string): number | null {
  const value = properties[key];
  return typeof value === "number" ? value : null;
}

function requiredString(value: unknown, key: string): string {
  if (typeof value !== "string" || value.length === 0) throw new Error(`missing_${key}`);
  return value;
}

function optionalString(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function json(body: unknown, status = 200): Response {
  return Response.json(body, { status, headers: corsHeaders() });
}

function normalizedPathname(pathname: string): string {
  const normalized = pathname.replace(/\/+$/, "");
  return normalized.length > 0 ? normalized : "/";
}

function corsHeaders(): HeadersInit {
  return {
    "access-control-allow-origin": "*",
    "access-control-allow-methods": "GET,POST,OPTIONS",
    "access-control-allow-headers": "authorization,content-type",
    "cache-control": "no-store",
  };
}
