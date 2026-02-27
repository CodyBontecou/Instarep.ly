import { Context } from 'hono';
import { Env, LLMProvider, rowToProfile } from '../types';
import { authMiddleware } from '../middleware/auth';
import { rateLimitMiddleware } from '../middleware/rate-limit';
import { getProfileById, getDefaultProfile } from '../lib/database';
import {
  checkUserCredits,
  deductCredit,
  logUsageHistory,
  getDailyFreeRemaining,
  getTotalAvailableCredits,
} from '../lib/credit-system';
import { generateReply, getDefaultProvider } from '../lib/llm-providers';

// Preset system prompts
const PRESET_PROMPTS: Record<string, string> = {
  'Professional & Brief':
    'Write professional, concise replies that respect the reader\'s time. Be polished and courteous. Get straight to the point while maintaining warmth.',
  'Professional & Detailed':
    'Write thorough, articulate replies that demonstrate expertise and care. Be professional yet approachable. Provide comprehensive responses.',
  'Friendly & Conversational':
    'Write as if you\'re chatting naturally with a friend. Be warm, genuine, and personable. Use conversational language.',
  'Friendly & Quick':
    'Write quick, friendly responses that feel personal despite being brief. Be warm but efficient.',
  'Enthusiastic & Engaging':
    'Write with genuine excitement and energy that\'s infectious. Show authentic enthusiasm for their comment.',
  'Casual & Witty':
    'Write with personality, clever humor, and a relaxed vibe. Be playful but genuine.',
  'Casual & Quick':
    'Write short, laid-back responses that feel effortless. Be relaxed and to the point.',
  'Warm & Supportive':
    'Write with empathy, encouragement, and genuine care. Show that you truly see and appreciate them.',
};

const LANGUAGE_NAMES: Record<string, string> = {
  en: 'English',
  es: 'Spanish',
  fr: 'French',
  de: 'German',
  it: 'Italian',
  pt: 'Portuguese',
  ja: 'Japanese',
  ko: 'Korean',
  zh: 'Chinese',
};

function buildSystemPrompt(profile: any, language?: string): string {
  const languageName = language && LANGUAGE_NAMES[language] ? LANGUAGE_NAMES[language] : 'English';

  let prompt = `You are a helpful assistant for a social media creator. Your job is to generate engaging, authentic replies to comments on their posts.\n\n`;
  prompt += `IMPORTANT: Generate ALL replies in ${languageName}. The entire response must be in ${languageName}.\n\n`;

  // Use preset if available
  if (profile?.preset && PRESET_PROMPTS[profile.preset]) {
    prompt += `Reply Style: ${profile.preset}\n\n${PRESET_PROMPTS[profile.preset]}\n\n`;
  }

  // Custom prompt override
  if (profile?.custom_prompt) {
    prompt += `Custom instructions: ${profile.custom_prompt}\n\n`;
  }

  // Max length constraint
  const maxLength = profile?.max_length || 280;
  prompt += `Keep your reply under ${maxLength} characters.\n`;

  // Emoji preference
  if (profile?.include_emojis) {
    prompt += `You may include appropriate emojis.\n`;
  } else {
    prompt += `Do not use emojis.\n`;
  }

  prompt += `\nGenerate only the reply text, nothing else. No quotes, no explanations.`;

  return prompt;
}

/**
 * POST /api/generate-reply
 * Generate an AI-powered reply to a social media comment
 */
export async function generateReplyRoute(c: Context<{ Bindings: Env }>): Promise<Response> {
  // Run auth middleware
  const authResult = await new Promise<Response | void>((resolve) => {
    authMiddleware(c, async () => resolve()).then(resolve);
  });

  if (authResult instanceof Response) {
    return authResult;
  }

  // Run rate limit middleware (if KV is available)
  if (c.env.RATE_LIMIT_KV) {
    const rateLimitResult = await new Promise<Response | void>((resolve) => {
      rateLimitMiddleware({
        windowMs: 60 * 1000,
        maxRequests: 100,
        keyPrefix: 'generate',
      })(c, async () => resolve()).then(resolve);
    });

    if (rateLimitResult instanceof Response) {
      return rateLimitResult;
    }
  }

  try {
    const user = c.get('user');
    const body = await c.req.json();
    const { comment, deviceId, language, modelProvider, settings, profileId } = body;

    if (!comment || typeof comment !== 'string') {
      return c.json({ error: 'Comment is required' }, 400);
    }

    if (comment.length > 10000) {
      return c.json({ error: 'Comment is too long (max 10000 characters)' }, 400);
    }

    const db = c.env.DB;

    // Check credits
    const creditStats = await checkUserCredits(db, user.sub);

    if (!creditStats.hasCredits) {
      return c.json(
        {
          error: 'No credits available',
          code: 'NO_CREDITS',
          creditBalance: creditStats.creditBalance,
          dailyFreeUsed: creditStats.dailyFreeUsed,
          dailyFreeLimit: creditStats.dailyFreeLimit,
          dailyResetAt: creditStats.dailyResetAt,
        },
        402
      );
    }

    // Get profile
    let profile = null;
    if (profileId) {
      const profileRow = await getProfileById(db, profileId, user.sub);
      if (profileRow) {
        profile = rowToProfile(profileRow);
      }
    }

    // Fall back to default profile
    if (!profile) {
      const profileRow = await getDefaultProfile(db, user.sub);
      if (profileRow) {
        profile = rowToProfile(profileRow);
      }
    }

    // Use settings from request if no profile
    const effectiveProfile = profile || {
      preset: settings?.preset || 'Friendly & Conversational',
      max_length: settings?.maxLength || 280,
      include_emojis: settings?.includeEmojis ?? true,
      custom_prompt: settings?.customPrompt,
    };

    // Determine provider
    const provider: LLMProvider = modelProvider || getDefaultProvider(c.env);

    // Build system prompt
    const systemPrompt = buildSystemPrompt(effectiveProfile, language || profile?.language || 'en');

    // Generate reply
    const result = await generateReply(c.env, provider, {
      comment,
      profileTone: systemPrompt,
      profileBackground: undefined,
    });

    // Deduct credit
    const deductResult = await deductCredit(db, user.sub);

    if (!deductResult.success) {
      console.error('Failed to deduct credit:', deductResult.errorMessage);
      // Still return the reply, but log the error
    }

    // Log usage
    await logUsageHistory(db, {
      userId: user.sub,
      endpoint: '/api/generate-reply',
      success: true,
      deviceId,
    });

    return c.json({
      reply: result.reply,
      provider: result.provider,
      // Credit info
      creditBalance: deductResult.creditBalance,
      dailyFreeUsed: deductResult.dailyFreeUsed,
      dailyFreeLimit: deductResult.dailyFreeLimit,
      dailyResetAt: deductResult.dailyResetAt,
      totalUsedToday: deductResult.totalUsedToday,
      hasCredits: deductResult.hasCredits,
      // Legacy compatibility
      usage: {
        usageCount: deductResult.totalUsedToday,
        usageLimit: deductResult.dailyFreeLimit + deductResult.creditBalance,
        remainingRequests:
          getDailyFreeRemaining(deductResult) + deductResult.creditBalance,
      },
    });
  } catch (error) {
    const errorMessage = error instanceof Error ? error.message : 'Unknown error';
    console.error('Generate reply error:', errorMessage);
    console.error('Full error:', error);

    // Log failure
    try {
      const user = c.get('user');
      const db = c.env.DB;
      await logUsageHistory(db, {
        userId: user.sub,
        endpoint: '/api/generate-reply',
        success: false,
        errorMessage: errorMessage,
      });
    } catch (logError) {
      console.error('Failed to log error:', logError);
    }

    return c.json({ error: 'Failed to generate reply', details: errorMessage }, 500);
  }
}
