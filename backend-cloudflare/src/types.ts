// Environment bindings for Cloudflare Workers
export interface Env {
  // D1 Database
  DB: D1Database;

  // KV Namespace for rate limiting
  RATE_LIMIT_KV: KVNamespace;

  // Auth
  JWT_SECRET: string;

  // LLM Providers
  GOOGLE_AI_API_KEY: string;
  OPENAI_API_KEY?: string;
  ANTHROPIC_API_KEY?: string;

  // Apple In-App Purchase
  APPLE_CLIENT_ID: string;
  APPLE_SHARED_SECRET: string;

  // Cron protection
  CRON_SECRET: string;

  // Environment
  ENVIRONMENT: string;

  // Alerting (optional - errors still logged if not set)
  NTFY_TOPIC?: string;

  // GitHub auto-fix (optional - triggers Claude to analyze errors)
  GITHUB_TOKEN?: string;
  GITHUB_REPO_OWNER?: string;
  GITHUB_REPO_NAME?: string;
}

// Hono context with environment bindings
import { Context } from 'hono';

export type AppContext = Context<{ Bindings: Env }>;

// User from JWT
export interface AuthUser {
  sub: string; // user_id
  email?: string;
  provider?: string;
  iat?: number;
  exp?: number;
}

// Database row types
export interface UserRow {
  id: string;
  email: string | null;
  tier: 'free' | 'pro' | 'premium';
  apple_user_id: string | null;
  google_user_id: string | null;
  last_login_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface ProfileRow {
  id: string;
  user_id: string;
  name: string;
  preset: string;
  max_length: number;
  include_emojis: number; // SQLite uses 0/1 for boolean
  custom_prompt: string | null;
  language: string;
  is_default: number; // SQLite uses 0/1 for boolean
  created_at: string;
  updated_at: string;
}

export interface UserCreditsRow {
  user_id: string;
  credit_balance: number;
  daily_free_used: number;
  daily_free_limit: number;
  daily_reset_date: string;
  created_at: string;
  updated_at: string;
}

export interface CreditPurchaseRow {
  id: string;
  user_id: string;
  transaction_id: string;
  product_id: string;
  credits_purchased: number;
  receipt_data: string | null;
  status: 'completed' | 'refunded' | 'pending';
  created_at: string;
}

export interface UsageHistoryRow {
  id: string;
  user_id: string;
  endpoint: string;
  tokens_used: number | null;
  device_id: string | null;
  ip_address: string | null;
  user_agent: string | null;
  success: number;
  error_message: string | null;
  created_at: string;
}

// Profile types (for API responses - converted from row)
export interface Profile {
  id: string;
  user_id: string;
  name: string;
  preset: string;
  max_length: number;
  include_emojis: boolean;
  custom_prompt: string | null;
  language: string;
  is_default: boolean;
  created_at: string;
  updated_at: string;
}

// Credit system types
export interface UserCredits {
  user_id: string;
  credit_balance: number;
  daily_free_used: number;
  daily_free_limit: number;
  daily_reset_date: string;
}

// LLM Provider types
export type LLMProvider = 'gemini' | 'openai' | 'anthropic';

export interface GenerateReplyRequest {
  comment: string;
  profileId?: string;
  provider?: LLMProvider;
}

export interface GenerateReplyResponse {
  reply: string;
  credits_remaining: {
    free: number;
    purchased: number;
  };
  provider_used: LLMProvider;
}

// Helper to convert ProfileRow to Profile
export function rowToProfile(row: ProfileRow): Profile {
  return {
    ...row,
    include_emojis: Boolean(row.include_emojis),
    is_default: Boolean(row.is_default),
  };
}
