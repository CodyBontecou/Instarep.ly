import assert from "node:assert/strict";
import test from "node:test";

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

async function postEvents(body) {
  const db = new FakeD1Database();
  const request = new Request("https://instareply-onboarding-analytics.example/v1/events", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });

  const response = await worker.fetch(request, { DB: db });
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
