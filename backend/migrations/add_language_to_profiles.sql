-- Add language column to user_profiles table
-- This allows each profile to have its own language preference

ALTER TABLE user_profiles
ADD COLUMN language VARCHAR(10);

-- Set default language to 'en' for existing profiles
UPDATE user_profiles
SET language = 'en'
WHERE language IS NULL;

-- Add comment to the column
COMMENT ON COLUMN user_profiles.language IS 'Language code for this profile (e.g., "en", "es", "fr")';
