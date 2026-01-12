import { createClient, SupabaseClient } from '@supabase/supabase-js';

// Validate environment variables
if (!process.env.SUPABASE_URL || !process.env.SUPABASE_SERVICE_ROLE_KEY) {
  throw new Error('Missing required Supabase environment variables');
}

// Initialize Supabase client (server-side with service role)
// Service role key bypasses RLS policies automatically
// ISO-128: Added connection pooling configuration for better scalability
// ISO-133: Query timeout protection via Vercel function timeout (30s in vercel.json)
export const supabase: SupabaseClient = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY,
  {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
    db: {
      schema: 'public',
    },
    global: {
      headers: {
        'x-application-name': 'instarep.ly-backend',
      },
    },
  }
);

// ISO-133: Create AbortController for query timeouts (20 second timeout)
// Used to prevent hung queries from blocking serverless functions
export function createQueryTimeout(timeoutMs: number = 20000): AbortController {
  const controller = new AbortController();
  setTimeout(() => controller.abort(), timeoutMs);
  return controller;
}

// Debug log to verify service role (only in development)
if (process.env.NODE_ENV !== 'production') {
  console.log('Supabase client initialized with service role key');
}

// Database types
export interface User {
  id: string;
  email?: string;
  created_at: string;
  last_login_at: string;
  apple_user_id?: string;
  google_user_id?: string;
}

export interface Usage {
  id: number;
  user_id: string;
  request_count: number;
  year_month: string;
  created_at: string;
  updated_at: string;
}

export interface UsageHistory {
  id: number;
  user_id: string;
  endpoint: string;
  tokens_used?: number;
  created_at: string;
  device_id?: string;
  ip_address?: string;
  user_agent?: string;
  success: boolean;
  error_message?: string;
}

export interface UserProfile {
  id: string;
  user_id: string;
  name: string;
  is_default: boolean;
  preset: string;
  max_length: number;
  include_emojis: boolean;
  custom_prompt?: string;
  language?: string;
  created_at: string;
  updated_at: string;
}

// User management functions

/**
 * Get or create user
 */
export async function getOrCreateUser(
  userId: string,
  email?: string,
  provider: 'apple' | 'google' | 'email' = 'apple'
): Promise<User> {
  // Try to get existing user
  const { data: existingUser, error: fetchError } = await supabase
    .from('users')
    .select('*')
    .eq('id', userId)
    .single();

  if (existingUser) {
    // Update last login
    const { data: updatedUser } = await supabase
      .from('users')
      .update({ last_login_at: new Date().toISOString() })
      .eq('id', userId)
      .select()
      .single();

    return updatedUser || existingUser;
  }

  // Create new user
  const providerField = `${provider}_user_id`;
  const newUser = {
    id: userId,
    email,
    [providerField]: userId,
  };

  const { data, error } = await supabase
    .from('users')
    .insert(newUser)
    .select()
    .single();

  if (error) {
    console.error('Error creating user:', error);
    throw new Error('Failed to create user');
  }

  return data;
}

/**
 * Get user by ID
 */
export async function getUser(userId: string): Promise<User | null> {
  const { data, error } = await supabase
    .from('users')
    .select('*')
    .eq('id', userId)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      // Not found
      return null;
    }
    throw error;
  }

  return data;
}

// Usage tracking functions

/**
 * Log usage to history table (for analytics)
 * Note: userId is optional for device-based subscription model
 */
export async function logUsageHistory(params: {
  userId?: string;
  endpoint: string;
  tokensUsed?: number;
  deviceId?: string;
  ipAddress?: string;
  userAgent?: string;
  success: boolean;
  errorMessage?: string;
}): Promise<void> {
  const { error } = await supabase.from('usage_history').insert({
    user_id: params.userId || null,
    endpoint: params.endpoint,
    tokens_used: params.tokensUsed,
    device_id: params.deviceId,
    ip_address: params.ipAddress,
    user_agent: params.userAgent,
    success: params.success,
    error_message: params.errorMessage,
  });

  if (error) {
    console.error('Error logging usage history:', error);
    // Don't throw - logging shouldn't break the request
  }
}

/**
 * Get usage analytics for a user
 */
export async function getUserAnalytics(
  userId: string,
  months: number = 6
): Promise<Array<{ month: string; count: number }>> {
  const { data, error } = await supabase
    .from('usage')
    .select('year_month, request_count')
    .eq('user_id', userId)
    .order('year_month', { ascending: false })
    .limit(months);

  if (error) {
    console.error('Error fetching analytics:', error);
    return [];
  }

  return data.map((item) => ({
    month: item.year_month,
    count: item.request_count,
  }));
}

// Profile management functions

/**
 * Get all profiles for a user
 * ISO-133: Added pagination support to prevent unbounded result sets
 */
export async function getUserProfiles(
  userId: string,
  options?: { limit?: number; offset?: number }
): Promise<UserProfile[]> {
  const limit = options?.limit ?? 100; // Default limit of 100
  const offset = options?.offset ?? 0;

  const { data, error } = await supabase
    .from('user_profiles')
    .select('*')
    .eq('user_id', userId)
    .order('created_at', { ascending: true })
    .range(offset, offset + limit - 1);

  if (error) {
    console.error('Error fetching user profiles:', error);
    throw error;
  }

  return data || [];
}

/**
 * Get a specific profile by ID
 */
export async function getProfile(profileId: string, userId: string): Promise<UserProfile | null> {
  const { data, error } = await supabase
    .from('user_profiles')
    .select('*')
    .eq('id', profileId)
    .eq('user_id', userId)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      return null;
    }
    console.error('Error fetching profile:', error);
    throw error;
  }

  return data;
}

/**
 * Create a new profile
 */
export async function createProfile(params: {
  userId: string;
  name: string;
  preset: string;
  maxLength: number;
  includeEmojis: boolean;
  customPrompt?: string;
  language?: string;
}): Promise<UserProfile> {
  const { data, error } = await supabase
    .from('user_profiles')
    .insert({
      user_id: params.userId,
      name: params.name,
      preset: params.preset,
      max_length: params.maxLength,
      include_emojis: params.includeEmojis,
      custom_prompt: params.customPrompt,
      language: params.language || 'en',
      is_default: false,
    })
    .select()
    .single();

  if (error) {
    console.error('Error creating profile:', {
      message: error.message,
      code: error.code,
      details: error.details,
      hint: error.hint,
      userId: params.userId,
      profileName: params.name
    });
    throw error;
  }

  return data;
}

/**
 * Update a profile
 */
export async function updateProfile(params: {
  profileId: string;
  userId: string;
  name?: string;
  preset?: string;
  maxLength?: number;
  includeEmojis?: boolean;
  customPrompt?: string;
  language?: string;
}): Promise<UserProfile> {
  const updateData: any = {};
  if (params.name !== undefined) updateData.name = params.name;
  if (params.preset !== undefined) updateData.preset = params.preset;
  if (params.maxLength !== undefined) updateData.max_length = params.maxLength;
  if (params.includeEmojis !== undefined) updateData.include_emojis = params.includeEmojis;
  if (params.customPrompt !== undefined) updateData.custom_prompt = params.customPrompt;
  if (params.language !== undefined) updateData.language = params.language;

  const { data, error } = await supabase
    .from('user_profiles')
    .update(updateData)
    .eq('id', params.profileId)
    .eq('user_id', params.userId)
    .select()
    .single();

  if (error) {
    console.error('Error updating profile:', error);
    throw error;
  }

  return data;
}

/**
 * Delete a profile
 */
export async function deleteProfile(profileId: string, userId: string): Promise<void> {
  const { error } = await supabase
    .from('user_profiles')
    .delete()
    .eq('id', profileId)
    .eq('user_id', userId);

  if (error) {
    console.error('Error deleting profile:', error);
    throw error;
  }
}

