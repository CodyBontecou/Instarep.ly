-- Add email_user_id column to users table for email/password authentication
-- Run this migration in your Supabase SQL Editor

ALTER TABLE public.users
ADD COLUMN IF NOT EXISTS email_user_id TEXT UNIQUE;

-- Create index for faster lookups
CREATE INDEX IF NOT EXISTS idx_users_email_id ON public.users(email_user_id);

-- Add comment
COMMENT ON COLUMN public.users.email_user_id IS 'User ID for email/password authentication provider';
