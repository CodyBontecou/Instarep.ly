import assert from "node:assert/strict";
import test from "node:test";
import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";

import worker from "../src/index.ts";

const installId = "00000000-0000-4000-8000-000000000001";

class FakeD1Database {
  preparedSql = "";
  statements = [];

  prepare(sql) {
    this.preparedSql = sql;
    return {
      bind: (...values) => ({ values }),
    };
  }

  async batch(statements) {
    this.statements = statements;
    return statements.map(() => ({ success: true }));
  }
}

async function withQuietConsole(fn, logs = []) {
  const original = console.error;
  console.error = (...args) => logs.push(args.join(" "));
  try {
    return await fn();
  } finally {
    console.error = original;
  }
}

async function postEvents(body) {
  const db = new FakeD1Database();
  const request = new Request("https://instareply-onboarding-analytics.example/v1/events", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });

  const response = await withQuietConsole(() => worker.fetch(request, { DB: db }));
  const json = await response.json();
  return { db, response, json };
}

function baseProperties(extra = {}) {
  return {
    experimentId: "onboarding_freemium_activation",
    variantId: "baseline_20_free",
    appVersion: "2.2.1",
    buildNumber: "13",
    platform: "ios",
    ...extra,
  };
}

test("accepts onboarding and freemium events without user text", async () => {
  const events = [
    ["00000000-0000-4000-8000-000000000101", "instareply_onboarding_started", { onboardingStep: "welcome" }],
    ["00000000-0000-4000-8000-000000000102", "instareply_onboarding_step_viewed", { onboardingStep: "keyboard_setup", onboardingStepIndex: 1, onboardingStepCount: 4 }],
    ["00000000-0000-4000-8000-000000000103", "instareply_generation_succeeded", { generationSurface: "keyboard_extension", freeGenerationsUsed: 1, freeGenerationsRemaining: 19, freeGenerationLimit: 20 }],
    ["00000000-0000-4000-8000-000000000104", "instareply_paywall_shown", { paywallContext: "generation_quota", freeGenerationsUsed: 20, freeGenerationsRemaining: 0, freeGenerationLimit: 20 }],
  ].map(([eventId, eventName, properties]) => ({
    eventId,
    eventName,
    properties: baseProperties(properties),
  }));

  const { db, response, json } = await postEvents({ installId, events });

  assert.equal(response.status, 200);
  assert.deepEqual(json, { ok: true, accepted: events.length });
  assert.match(db.preparedSql, /onboarding_events/);
  assert.match(db.preparedSql, /generation_surface/);
  assert.equal(db.statements.length, events.length);

  const payloadJson = db.statements[2].values.at(-1);
  assert.equal(JSON.parse(payloadJson).properties.generationSurface, "keyboard_extension");
});

test("rejects onboardingStep values outside the coarse allowlist", async () => {
  const { response, json } = await postEvents({
    installId,
    eventId: "00000000-0000-4000-8000-000000000201",
    eventName: "instareply_onboarding_step_viewed",
    properties: baseProperties({ onboardingStep: "profile:cody" }),
  });

  assert.equal(response.status, 400);
  assert.equal(json.error, "unknown_property_value:onboardingStep");
});

test("rejects free generation counts outside the 20-reply quota", async () => {
  const { response, json } = await postEvents({
    installId,
    eventId: "00000000-0000-4000-8000-000000000301",
    eventName: "instareply_generation_succeeded",
    properties: baseProperties({
      generationSurface: "main_app",
      freeGenerationsUsed: 10000,
      freeGenerationsRemaining: 0,
      freeGenerationLimit: 20,
    }),
  });

  assert.equal(response.status, 400);
  assert.equal(json.error, "invalid_property:freeGenerationsUsed");
});

test("accepts purchase outcome with source paywall context", async () => {
  const { db, response, json } = await postEvents({
    installId,
    eventId: "00000000-0000-4000-8000-000000000401",
    eventName: "instareply_purchase_finished",
    properties: baseProperties({
      paywallContext: "generation_quota",
      productId: "com.bontecou.InstaReply.unlimited",
      purchaseOutcome: "succeeded",
      freeGenerationsUsed: 20,
      freeGenerationsRemaining: 0,
      freeGenerationLimit: 20,
    }),
  });

  assert.equal(response.status, 200);
  assert.deepEqual(json, { ok: true, accepted: 1 });

  const payload = JSON.parse(db.statements[0].values.at(-1));
  assert.equal(payload.eventName, "instareply_purchase_finished");
  assert.equal(payload.properties.paywallContext, "generation_quota");
});

test("returns 429 without touching D1 when the IP limiter rejects", async () => {
  const db = new FakeD1Database();
  let batched = false;
  db.batch = async () => { batched = true; return []; };
  const request = new Request("https://x.example/v1/events", {
    method: "POST",
    headers: { "cf-connecting-ip": "203.0.113.9" },
    body: JSON.stringify({ installId, eventId: "00000000-0000-4000-8000-000000000301", eventName: "instareply_onboarding_started", properties: baseProperties() }),
  });
  const keys = [];
  const response = await worker.fetch(request, {
    DB: db,
    IP_RATE_LIMITER: { limit: async ({ key }) => { keys.push(key); return { success: false }; } },
  });
  assert.equal(response.status, 429);
  assert.deepEqual(keys, ["203.0.113.9"]);
  assert.equal(batched, false);
});

test("rejects batches with mixed install IDs", async () => {
  const ev = (n, id) => ({ eventId: `00000000-0000-4000-8000-00000000040${n}`, installId: id, eventName: "instareply_onboarding_started", properties: baseProperties() });
  const { db, response, json } = await postEvents({ events: [ev(1, installId), ev(2, "00000000-0000-4000-8000-000000000002")] });
  assert.equal(response.status, 400);
  assert.equal(json.error, "mixed_install_ids");
  assert.equal(db.statements.length, 0);
});

test("rejects batches over the reduced size limit", async () => {
  const events = Array.from({ length: 11 }, (_, i) => ({
    eventId: `00000000-0000-4000-8000-0000000005${String(i).padStart(2, "0")}`,
    eventName: "instareply_onboarding_started",
    properties: baseProperties(),
  }));
  const { response, json } = await postEvents({ installId, events });
  assert.equal(response.status, 400);
  assert.equal(json.error, "batch_too_large");
});

const okLimiter = { limit: async () => ({ success: true }) };

function singleEventRequest(n = 600, headers = {}) {
  return new Request("https://x.example/v1/events", {
    method: "POST",
    headers: { "cf-connecting-ip": "203.0.113.9", ...headers },
    body: JSON.stringify({
      installId,
      eventId: `00000000-0000-4000-8000-000000000${n}`,
      eventName: "instareply_onboarding_started",
      properties: baseProperties(),
    }),
  });
}

test("per-install limiter returns 429 with no DB write, keyed on the install ID", async () => {
  const db = new FakeD1Database();
  const keys = [];
  const response = await worker.fetch(singleEventRequest(), {
    DB: db,
    IP_RATE_LIMITER: okLimiter,
    INSTALL_RATE_LIMITER: { limit: async ({ key }) => { keys.push(key); return { success: false }; } },
  });
  assert.equal(response.status, 429);
  assert.deepEqual(keys, [installId]);
  assert.equal(db.statements.length, 0);
});

// Daily cap semantics: a request is accepted only if rows already stored today plus
// the rows in this request stay <= MAX_DAILY_ROWS; otherwise 429 daily_cap_reached
// and nothing is inserted (the batch is rejected as a whole, never partially stored).
class CapDb extends FakeD1Database {
  constructor(count) { super(); this.count = count; this.countSql = ""; }
  prepare(sql) {
    if (/COUNT\(\*\)/.test(sql)) {
      this.countSql = sql;
      return { bind: () => ({}), first: async () => ({ n: this.count }) };
    }
    return super.prepare(sql);
  }
}

async function postWithCap(count, cap, eventCount) {
  const db = new CapDb(count);
  const events = Array.from({ length: eventCount }, (_, i) => ({
    eventId: `00000000-0000-4000-8000-0000000007${String(i).padStart(2, "0")}`,
    eventName: "instareply_onboarding_started",
    properties: baseProperties(),
  }));
  const request = new Request("https://x.example/v1/events", { method: "POST", body: JSON.stringify({ installId, events }) });
  const response = await withQuietConsole(() => worker.fetch(request, { DB: db, MAX_DAILY_ROWS: String(cap) }));
  return { db, response, json: await response.json() };
}

test("daily cap: under the cap inserts", async () => {
  const { db, response } = await postWithCap(5, 10, 2);
  assert.equal(response.status, 200);
  assert.equal(db.statements.length, 2);
});

test("daily cap: exactly reaching the cap is still accepted", async () => {
  const { db, response } = await postWithCap(8, 10, 2);
  assert.equal(response.status, 200);
  assert.equal(db.statements.length, 2);
});

test("daily cap: a batch that would cross the cap is refused whole with 429", async () => {
  const { db, response, json } = await postWithCap(9, 10, 2);
  assert.equal(response.status, 429);
  assert.equal(json.error, "daily_cap_reached");
  assert.equal(db.statements.length, 0);
});

test("daily cap: at or over the cap is refused with 429 and no insert", async () => {
  for (const count of [10, 11]) {
    const { db, response } = await postWithCap(count, 10, 1);
    assert.equal(response.status, 429);
    assert.equal(db.statements.length, 0);
  }
});

test("missing limiter bindings log a clear error without IP or install ID, and still serve", async () => {
  const db = new FakeD1Database();
  const logs = [];
  const response = await withQuietConsole(() => worker.fetch(singleEventRequest(), { DB: db }), logs);
  assert.equal(response.status, 200);
  assert.equal(logs.length, 2);
  assert.ok(logs.some((l) => l.includes("rate_limiter_binding_missing: IP_RATE_LIMITER")));
  assert.ok(logs.some((l) => l.includes("rate_limiter_binding_missing: INSTALL_RATE_LIMITER")));
  for (const l of logs) {
    assert.ok(!l.includes("203.0.113.9"));
    assert.ok(!l.includes(installId));
  }
});

test("no missing-binding log when both limiters are bound", async () => {
  const logs = [];
  const response = await withQuietConsole(() => worker.fetch(singleEventRequest(), {
    DB: new FakeD1Database(), IP_RATE_LIMITER: okLimiter, INSTALL_RATE_LIMITER: okLimiter,
  }), logs);
  assert.equal(response.status, 200);
  assert.equal(logs.length, 0);
});

// Scheduled retention against a real SQLite database with the repo migration applied.
function sqliteD1(sqlite) {
  return {
    prepare(sql) {
      return {
        bind: (...values) => ({
          run: async () => { const r = sqlite.prepare(sql).run(...values); return { success: true, meta: { changes: r.changes } }; },
        }),
      };
    },
  };
}

test("scheduled handler deletes only rows older than the retention window", async () => {
  const sqlite = new DatabaseSync(":memory:");
  const migrationDir = new URL("../migrations/", import.meta.url);
  for (const file of ["0001_onboarding_events.sql"]) sqlite.exec(readFileSync(new URL(file, migrationDir), "utf8"));

  const insert = sqlite.prepare("INSERT INTO onboarding_events (id, received_at, install_id, event_name, payload_json) VALUES (?, ?, ?, ?, '{}')");
  const fmt = (daysAgo) => new Date(Date.now() - daysAgo * 86400_000).toISOString();
  insert.run("old-91", fmt(91), installId, "instareply_onboarding_started");
  insert.run("old-200", fmt(200), installId, "instareply_onboarding_started");
  insert.run("new-89", fmt(89), installId, "instareply_onboarding_started");
  insert.run("new-0", fmt(0), installId, "instareply_onboarding_started");

  await worker.scheduled({}, { DB: sqliteD1(sqlite) });
  assert.deepEqual(sqlite.prepare("SELECT id FROM onboarding_events ORDER BY id").all().map((r) => r.id), ["new-0", "new-89"]);

  // received_at is stored as strftime('%Y-%m-%dT%H:%M:%fZ'); the cutoff must use the same format.
  assert.match(sqlite.prepare("SELECT strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-90 days') AS c").get().c, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/);

  // RETENTION_DAYS overrides the default.
  await worker.scheduled({}, { DB: sqliteD1(sqlite), RETENTION_DAYS: "30" });
  assert.equal(sqlite.prepare("SELECT COUNT(*) AS n FROM onboarding_events WHERE id = 'new-89'").get().n, 0);
  assert.equal(sqlite.prepare("SELECT COUNT(*) AS n FROM onboarding_events WHERE id = 'new-0'").get().n, 1);
});
