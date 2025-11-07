import { VercelRequest, VercelResponse } from '@vercel/node';
import {
  verifyAppleToken,
  verifyGoogleToken,
  generateJWT,
  generateRefreshToken,
  getOrCreateUser,
  getUserStats,
} from '../lib/auth';
import { supabase } from '../lib/supabase';

interface AuthRequest {
  identityToken?: string; // Apple or Google Sign In identity token
  provider?: string; // 'apple', 'google', or 'email'
  email?: string; // For email/password auth
  password?: string; // For email/password auth
  action?: 'signup' | 'signin' | 'reset'; // For email auth actions
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const body = req.body as AuthRequest;

    // Determine which provider to use (default to Apple for backward compatibility)
    const provider = body.provider || 'apple';

    let userId: string;
    let email: string | undefined;
    let accessToken: string;
    let refreshToken: string;

    // Handle email/password authentication
    if (provider === 'email') {
      if (!body.email || !body.password) {
        return res.status(400).json({
          error: 'Missing email or password for email authentication',
        });
      }

      // Handle password reset
      if (body.action === 'reset') {
        const { error } = await supabase.auth.resetPasswordForEmail(body.email, {
          redirectTo: 'instarep://reset-password',
        });

        if (error) {
          return res.status(400).json({
            error: 'Password reset failed',
            message: error.message,
          });
        }

        return res.status(200).json({
          message: 'Password reset email sent. Please check your inbox.',
        });
      }

      // Handle sign up
      if (body.action === 'signup') {
        const { data: signUpData, error: signUpError } = await supabase.auth.signUp({
          email: body.email,
          password: body.password,
          options: {
            emailRedirectTo: 'instarep://email-confirmation',
          },
        });

        if (signUpError) {
          return res.status(400).json({
            error: 'Sign up failed',
            message: signUpError.message,
          });
        }

        if (!signUpData.user) {
          return res.status(400).json({
            error: 'Sign up failed',
            message: 'No user data returned',
          });
        }

        // Don't authenticate user until email is verified
        // Return a success message instead of a token
        return res.status(200).json({
          message: 'Sign up successful! Please check your email to verify your account.',
          requiresEmailVerification: true,
          email: signUpData.user.email,
        });
      } else {
        // Handle sign in (default action)
        const { data: signInData, error: signInError } = await supabase.auth.signInWithPassword({
          email: body.email,
          password: body.password,
        });

        if (signInError) {
          return res.status(401).json({
            error: 'Sign in failed',
            message: signInError.message,
          });
        }

        if (!signInData.user) {
          return res.status(401).json({
            error: 'Sign in failed',
            message: 'Invalid credentials',
          });
        }

        // Check if email is verified
        if (!signInData.user.email_confirmed_at) {
          return res.status(401).json({
            error: 'Email not verified',
            message: 'Please verify your email before signing in. Check your inbox for the verification link.',
            requiresEmailVerification: true,
          });
        }

        userId = signInData.user.id;
        email = signInData.user.email;

        // Generate custom JWT for consistency with OAuth flows
        accessToken = generateJWT(userId);
        refreshToken = generateRefreshToken(userId);
      }
    } else {
      // Handle OAuth providers (Apple, Google)
      if (!body.identityToken || typeof body.identityToken !== 'string') {
        return res.status(400).json({
          error: 'Missing or invalid identityToken field',
        });
      }

      // Verify token based on provider
      if (provider === 'google') {
        const result = await verifyGoogleToken(body.identityToken);
        userId = result.userId;
        email = result.email;
      } else {
        // Default to Apple
        const result = await verifyAppleToken(body.identityToken);
        userId = result.userId;
        email = result.email;
      }

      // Generate JWT tokens for OAuth providers
      accessToken = generateJWT(userId);
      refreshToken = generateRefreshToken(userId);
    }

    // Get or create user
    const user = await getOrCreateUser(userId, email, provider as 'apple' | 'google' | 'email');

    // Get user stats
    const stats = await getUserStats(userId);

    // Return success response (matches iOS AuthResponse model)
    return res.status(200).json({
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresIn: 900, // 15 minutes in seconds
      user: {
        id: user.id,
        email: user.email,
        name: user.email?.split('@')[0] || null, // Use email prefix as name
        tier: user.tier,
        createdAt: new Date(user.created_at).getTime(),
      },
      usage: stats,
    });
  } catch (error) {
    console.error('Authentication error:', error);

    // Handle specific errors
    if (error instanceof Error) {
      if (error.message.includes('Invalid Apple Sign In token') ||
          error.message.includes('Invalid Google Sign In token')) {
        return res.status(401).json({
          error: 'Authentication failed',
          message: error.message,
        });
      }
    }

    // Generic error response
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
