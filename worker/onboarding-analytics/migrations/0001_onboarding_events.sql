-- Instarep.ly privacy-safe onboarding analytics event store.
-- Deliberately stores only validated, coarse onboarding/freemium fields.
-- Do not add clipboard text, generated replies, profile names, prompts,
-- language selections, URLs, file paths, IPs, user agents, or device names.

CREATE TABLE IF NOT EXISTS onboarding_events (
  id TEXT PRIMARY KEY,
  received_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  install_id TEXT NOT NULL,
  event_name TEXT NOT NULL,
  experiment_id TEXT,
  variant_id TEXT,
  app_version TEXT,
  build_number TEXT,
  platform TEXT,
  onboarding_step TEXT,
  onboarding_step_index INTEGER,
  onboarding_step_count INTEGER,
  generation_surface TEXT,
  paywall_context TEXT,
  free_generations_used INTEGER,
  free_generations_remaining INTEGER,
  free_generation_limit INTEGER,
  product_id TEXT,
  purchase_outcome TEXT,
  permission_status TEXT,
  error_category TEXT,
  payload_json TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_received_at
  ON onboarding_events(received_at);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_event_received
  ON onboarding_events(event_name, received_at);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_variant_received
  ON onboarding_events(variant_id, received_at);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_install_event_received
  ON onboarding_events(install_id, event_name, received_at);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_step_received
  ON onboarding_events(onboarding_step, received_at);

CREATE INDEX IF NOT EXISTS idx_onboarding_events_surface_received
  ON onboarding_events(generation_surface, received_at);
