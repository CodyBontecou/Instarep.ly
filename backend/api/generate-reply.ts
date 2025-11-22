import { VercelRequest, VercelResponse } from '@vercel/node';
import OpenAI from 'openai';
import { verifyJWT } from '../lib/auth';
import { logUsageHistory } from '../lib/supabase';
import {
  checkUserCredits,
  deductCredit,
  getDailyFreeRemaining,
  getTotalAvailableCredits,
} from '../lib/credit-system';
import { checkRateLimit } from '../lib/redis';

// Initialize OpenAI client
const openai = new OpenAI({
  apiKey: process.env.OPENAI_API_KEY,
});

// Device-based rate limiting configuration (ISO-128: Now using distributed Redis)
const RATE_LIMIT_WINDOW = 60 * 1000; // 1 minute
const MAX_REQUESTS_PER_WINDOW = 100; // 100 requests per minute per device

interface ReplyRequest {
  comment: string;
  deviceId?: string;
  language?: string; // Language code (e.g., "es", "fr", "en")
  settings?: {
    preset?: string;
    maxLength?: number;
    includeEmojis?: boolean;
    customPrompt?: string;
    // Legacy fields for backward compatibility
    tone?: string;
    style?: string;
  };
}

// Preset system prompts that match the iOS app
const PRESET_PROMPTS: Record<string, string> = {
  'Professional & Brief':
    'Write professional, concise replies that respect the reader\'s time. Be polished and courteous. Get straight to the point while maintaining warmth. Use clear, direct language. Acknowledge the comment thoughtfully but keep your response succinct and actionable.',
  'Professional & Detailed':
    'Write thorough, articulate replies that demonstrate expertise and care. Be professional yet approachable. Provide comprehensive responses that address all aspects of the comment. Use well-structured language. Show thoughtfulness through detailed acknowledgment and meaningful engagement.',
  'Friendly & Conversational':
    'Write as if you\'re chatting naturally with a friend. Be warm, genuine, and personable. Use conversational language and show authentic interest in what they said. Keep it natural and flowing, like you\'re continuing a real conversation. Build connection through relatability.',
  'Friendly & Quick':
    'Write quick, friendly responses that feel personal despite being brief. Be warm but efficient. Get to the heart of your reply quickly while maintaining a personable tone. Show appreciation and connection in a few well-chosen words.',
  'Enthusiastic & Engaging':
    'Write with genuine excitement and energy that\'s infectious. Show authentic enthusiasm for their comment. Be detailed in expressing your appreciation and engagement. Use energetic language that conveys passion. Make them feel heard and valued through your spirited response.',
  'Casual & Witty':
    'Write with personality, clever humor, and a relaxed vibe. Be playful but genuine. Add wit and charm when appropriate, but always be authentic. Keep it light and fun. Show personality through creative, smart responses that make them smile.',
  'Casual & Quick':
    'Write short, laid-back responses that feel effortless. Be relaxed and to the point. Keep it simple and genuine without overthinking. Use casual language that feels natural. Acknowledge their comment in a chill, straightforward way.',
  'Warm & Supportive':
    'Write with empathy, encouragement, and genuine care. Show that you truly see and appreciate them. Be nurturing and supportive in your tone. Acknowledge emotions and build them up. Make them feel valued, heard, and supported through compassionate engagement.',
};


// Language name mapping for clear prompts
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

// Build system prompt based on settings and language
function buildSystemPrompt(settings?: ReplyRequest['settings'], language?: string): string {
  const languageName = language && LANGUAGE_NAMES[language] ? LANGUAGE_NAMES[language] : 'English';

  let prompt = `You are a helpful assistant for a social media creator. Your job is to generate engaging, authentic replies to comments on their posts.\n\n`;

  // Add language instruction upfront
  prompt += `IMPORTANT: Generate ALL replies in ${languageName}. The entire response must be in ${languageName}.\n\n`;

  // Use preset if available, otherwise fall back to legacy tone/style
  if (settings?.preset) {
    const presetPrompt = PRESET_PROMPTS[settings.preset];
    if (presetPrompt) {
      prompt += `Reply Style: ${settings.preset}\n\n${presetPrompt}\n\n`;
    }
  } else if (settings?.tone || settings?.style) {
    // Legacy fallback for old clients
    if (settings.tone) {
      prompt += `Use a ${settings.tone} tone. `;
    }
    if (settings.style) {
      prompt += `Write in a ${settings.style} style. `;
    }
    prompt += '\n\n';
  }

  // Add emoji guidance
  if (settings?.includeEmojis === true) {
    prompt += `- Use emojis naturally when appropriate to enhance your reply\n`;
  } else if (settings?.includeEmojis === false) {
    prompt += `- CRITICAL: Absolutely do NOT include any emojis in your reply. No emojis whatsoever.\n`;
  } else {
    // Default behavior when not specified - no emojis
    prompt += `- Do not use emojis in your reply\n`;
  }

  // Add character limit
  if (settings?.maxLength) {
    prompt += `- Keep replies under ${settings.maxLength} characters\n`;
  }

  // Add custom instructions if provided
  if (settings?.customPrompt && settings.customPrompt.trim()) {
    prompt += `\nAdditional Custom Instructions:\n${settings.customPrompt}\n`;
  }

  prompt += '\nIMPORTANT:\n';
  prompt += `- Generate ONLY the reply text in ${languageName}, no quotes or explanations\n`;
  prompt += `- The entire response MUST be in ${languageName}\n`;

  // Reinforce the emoji instruction in the IMPORTANT section
  if (settings?.includeEmojis === false) {
    prompt += '- REMINDER: Do NOT use ANY emojis. This is a strict requirement.\n';
  }

  prompt += '- Be authentic and human-like\n';
  prompt += '- Match the energy of the comment';

  return prompt;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  let userId: string | undefined;

  try {
    // Verify authentication
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing or invalid authorization header',
      });
    }

    // Extract and verify token
    const token = authHeader.substring(7); // Remove 'Bearer ' prefix
    try {
      const decoded = verifyJWT(token);
      userId = decoded.userId;
    } catch (error) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Invalid or expired token',
      });
    }

    const body = req.body as ReplyRequest;

    // Log request details for debugging
    console.log(`[Generate Reply] Request from user ${userId}`);
    console.log(`  Language: ${body.language || 'not specified (default: en)'}`);
    console.log(`  Comment: "${body.comment.substring(0, 50)}${body.comment.length > 50 ? '...' : ''}"`);
    console.log(`  Preset: ${body.settings?.preset || 'not specified'}`);
    console.log(`  Include Emojis: ${body.settings?.includeEmojis ?? 'not specified (undefined)'} (type: ${typeof body.settings?.includeEmojis})`);

    // Validate request
    if (!body.comment || typeof body.comment !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid comment field' });
    }

    // Check user credit balance
    const creditStats = await checkUserCredits(userId);
    const dailyFreeRemaining = getDailyFreeRemaining(creditStats);
    const totalAvailable = getTotalAvailableCredits(creditStats);

    if (totalAvailable <= 0) {
      console.log(`[Insufficient Credits] User ${userId} has 0 credits available`);
      return res.status(402).json({
        error: 'insufficient_credits',
        message:
          'You have 0 credits remaining. Free credits reset at midnight UTC or purchase more credits.',
        creditBalance: creditStats.creditBalance,
        dailyFreeRemaining: 0,
        dailyResetAt: creditStats.dailyResetAt,
      });
    }

    // Get device ID for rate limiting (prevents spam)
    const deviceId = body.deviceId || req.headers['x-forwarded-for'] as string || 'unknown';

    // Check device rate limit using distributed Redis (ISO-128)
    const rateLimit = await checkRateLimit(deviceId, MAX_REQUESTS_PER_WINDOW, RATE_LIMIT_WINDOW);
    if (!rateLimit.allowed) {
      console.log(`[Rate Limit] Device ${deviceId} exceeded limit. Retry after ${rateLimit.retryAfter}s`);
      return res.status(429).json({
        error: 'too_many_requests',
        retryAfter: rateLimit.retryAfter,
        message: `You're generating replies too quickly. Please wait ${rateLimit.retryAfter} seconds.`,
      });
    }

    // Build system prompt with language
    const systemPrompt = buildSystemPrompt(body.settings, body.language);
    const languageName = body.language && LANGUAGE_NAMES[body.language]
      ? LANGUAGE_NAMES[body.language]
      : 'English';

    console.log(`[Generate Reply] Language: ${languageName} (${body.language || 'default'})`);

    // Call OpenAI API
    const completion = await openai.chat.completions.create({
      model: 'gpt-4o-mini',
      messages: [
        { role: 'system', content: systemPrompt },
        {
          role: 'user',
          content: `Generate a reply to this comment in ${languageName}: "${body.comment}"`,
        },
      ],
      max_tokens: 150,
      temperature: 0.7,
    });

    const reply = completion.choices[0]?.message?.content?.trim();

    if (!reply) {
      throw new Error('No reply generated');
    }

    // Deduct credit from user (ISO-127: Returns full stats, eliminating need for subsequent query)
    const deductionResult = await deductCredit(userId);

    if (!deductionResult.success) {
      // This shouldn't happen since we checked credits above, but handle it
      console.log(`[Deduction Failed] User ${userId} - ${deductionResult.errorMessage}`);
      return res.status(402).json({
        error: 'insufficient_credits',
        message: deductionResult.errorMessage || 'Failed to deduct credit',
        creditBalance: deductionResult.creditBalance,
        dailyFreeRemaining: Math.max(0, deductionResult.dailyFreeLimit - deductionResult.dailyFreeUsed),
        dailyResetAt: deductionResult.dailyResetAt,
      });
    }

    // Log successful usage to history
    await logUsageHistory({
      userId,
      endpoint: '/api/generate-reply',
      tokensUsed: completion.usage?.total_tokens,
      deviceId: body.deviceId,
      ipAddress: (req.headers['x-forwarded-for'] as string) || undefined,
      userAgent: req.headers['user-agent'],
      success: true,
    });

    // ISO-127: Use stats from deductionResult instead of making another DB call
    const updatedStats = {
      creditBalance: deductionResult.creditBalance,
      dailyFreeUsed: deductionResult.dailyFreeUsed,
      dailyFreeLimit: deductionResult.dailyFreeLimit,
      dailyResetAt: deductionResult.dailyResetAt,
      totalUsedToday: deductionResult.totalUsedToday,
      hasCredits: deductionResult.hasCredits,
    };

    // Return successful response
    return res.status(200).json({
      reply,
      usage: {
        promptTokens: completion.usage?.prompt_tokens,
        completionTokens: completion.usage?.completion_tokens,
        totalTokens: completion.usage?.total_tokens,
      },
      creditBalance: updatedStats.creditBalance,
      dailyFreeRemaining: getDailyFreeRemaining(updatedStats),
      dailyResetAt: updatedStats.dailyResetAt,
    });
  } catch (error) {
    console.error('Error generating reply:', error);

    // Log error to usage history
    if (userId) {
      await logUsageHistory({
        userId,
        endpoint: '/api/generate-reply',
        deviceId: (req.body as ReplyRequest).deviceId,
        ipAddress: (req.headers['x-forwarded-for'] as string) || undefined,
        userAgent: req.headers['user-agent'],
        success: false,
        errorMessage: error instanceof Error ? error.message : 'Unknown error',
      });
    }

    // Handle OpenAI specific errors
    if (error instanceof OpenAI.APIError) {
      return res.status(error.status || 500).json({
        error: 'OpenAI API error',
        message: error.message,
      });
    }

    // Generic error response
    return res.status(500).json({
      error: 'Internal server error',
      message: error instanceof Error ? error.message : 'Unknown error',
    });
  }
}
