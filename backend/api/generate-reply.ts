import { VercelRequest, VercelResponse } from '@vercel/node';
import { GoogleGenerativeAI } from '@google/generative-ai';
import { logUsageHistory } from '../lib/supabase';
import { isSubscriptionActive } from '../lib/subscription-system';
import { checkRateLimit } from '../lib/redis';

// Initialize Gemini client
const genAI = new GoogleGenerativeAI(process.env.GOOGLE_API_KEY || '');
const model = genAI.getGenerativeModel({ model: 'gemini-2.5-flash' });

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
  if (settings?.includeEmojis) {
    prompt += `- Use emojis naturally when appropriate to enhance your reply\n`;
  } else {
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
  prompt += '- Be authentic and human-like\n';
  prompt += '- Match the energy of the comment';

  return prompt;
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  let deviceId: string | undefined;

  try {
    // Extract device ID from header (new subscription-based auth)
    deviceId = req.headers['x-device-id'] as string;

    if (!deviceId) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Missing X-Device-ID header',
      });
    }

    const body = req.body as ReplyRequest;

    // Log request details for debugging
    console.log(`[Generate Reply] Request from device ${deviceId}`);
    console.log(`  Language: ${body.language || 'not specified (default: en)'}`);
    console.log(`  Comment: "${body.comment.substring(0, 50)}${body.comment.length > 50 ? '...' : ''}"`);
    console.log(`  Preset: ${body.settings?.preset || 'not specified'}`);

    // Validate request
    if (!body.comment || typeof body.comment !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid comment field' });
    }

    // Check subscription status
    const hasSubscription = await isSubscriptionActive(deviceId);

    if (!hasSubscription) {
      console.log(`[Subscription Required] Device ${deviceId} does not have an active subscription`);
      return res.status(402).json({
        error: 'subscription_required',
        message: 'Subscribe to generate replies',
      });
    }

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

    // Call Gemini API
    const prompt = `${systemPrompt}\n\nGenerate a reply to this comment in ${languageName}: "${body.comment}"`;

    const result = await model.generateContent(prompt);
    const response = result.response;

    // Debug: Log the raw completion response
    console.log(`[Generate Reply] Gemini response:`, JSON.stringify({
      text: response.text(),
      usageMetadata: response.usageMetadata,
    }, null, 2));

    const reply = response.text()?.trim();

    if (!reply) {
      console.error(`[Generate Reply] Empty reply from Gemini`);
      throw new Error('No reply generated');
    }

    // Get token usage from Gemini response
    const usageMetadata = response.usageMetadata;
    const totalTokens = (usageMetadata?.promptTokenCount || 0) + (usageMetadata?.candidatesTokenCount || 0);

    // Log successful usage to history (device-based subscription model)
    await logUsageHistory({
      deviceId: deviceId,
      endpoint: '/api/generate-reply',
      tokensUsed: totalTokens,
      ipAddress: (req.headers['x-forwarded-for'] as string) || undefined,
      userAgent: req.headers['user-agent'],
      success: true,
    });

    // Return successful response (no credit info needed with subscription model)
    return res.status(200).json({
      reply,
      usage: {
        promptTokens: usageMetadata?.promptTokenCount,
        completionTokens: usageMetadata?.candidatesTokenCount,
        totalTokens: totalTokens,
      },
    });
  } catch (error) {
    console.error('Error generating reply:', error);

    // Log error to usage history
    if (deviceId) {
      await logUsageHistory({
        deviceId: deviceId,
        endpoint: '/api/generate-reply',
        ipAddress: (req.headers['x-forwarded-for'] as string) || undefined,
        userAgent: req.headers['user-agent'],
        success: false,
        errorMessage: error instanceof Error ? error.message : 'Unknown error',
      });
    }

    // Handle Gemini specific errors
    if (error instanceof Error && error.message.includes('GoogleGenerativeAI')) {
      return res.status(500).json({
        error: 'Gemini API error',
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
