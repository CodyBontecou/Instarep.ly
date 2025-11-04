import { VercelRequest, VercelResponse } from '@vercel/node';
import OpenAI from 'openai';
import { verifyJWT } from '../lib/auth';
import {
  canUserMakeRequest,
  incrementUserUsage,
  getUserStats,
  logUsageHistory,
} from '../lib/supabase';

// Initialize OpenAI client
const openai = new OpenAI({
  apiKey: process.env.OPENAI_API_KEY,
});

// Device-based rate limiting (prevents spam even with valid auth)
const rateLimitMap = new Map<string, { count: number; resetTime: number }>();
const RATE_LIMIT_WINDOW = 60 * 1000; // 1 minute
const MAX_REQUESTS_PER_WINDOW = 10; // 10 requests per minute per device

interface ReplyRequest {
  comment: string;
  deviceId?: string;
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

// Rate limiting helper
function checkRateLimit(deviceId: string): { allowed: boolean; retryAfter?: number } {
  const now = Date.now();
  const record = rateLimitMap.get(deviceId);

  if (!record || now > record.resetTime) {
    // Reset or create new record
    rateLimitMap.set(deviceId, {
      count: 1,
      resetTime: now + RATE_LIMIT_WINDOW,
    });
    return { allowed: true };
  }

  if (record.count >= MAX_REQUESTS_PER_WINDOW) {
    const retryAfter = Math.ceil((record.resetTime - now) / 1000);
    return { allowed: false, retryAfter };
  }

  record.count++;
  return { allowed: true };
}

// Build system prompt based on settings
function buildSystemPrompt(settings?: ReplyRequest['settings']): string {
  let prompt = 'You are a helpful assistant for a social media creator. Your job is to generate engaging, authentic replies to comments on their posts.\n\n';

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
    prompt += '- Use emojis naturally when appropriate to enhance your reply\n';
  } else {
    prompt += '- Do not use emojis in your reply\n';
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
  prompt += '- Generate ONLY the reply text, no quotes or explanations\n';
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

    // Validate request
    if (!body.comment || typeof body.comment !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid comment field' });
    }

    // Check user usage limits (now async)
    const usageCheck = await canUserMakeRequest(userId);
    if (!usageCheck.allowed) {
      const resetDate = new Date(usageCheck.resetAt).toLocaleDateString();
      return res.status(429).json({
        error: 'Usage limit exceeded',
        message: `You've reached your monthly limit of ${usageCheck.usageLimit} requests. Resets on ${resetDate}.`,
        remainingRequests: 0,
        resetAt: usageCheck.resetAt,
      });
    }

    // Get user tier for premium feature gating
    const userStats = await getUserStats(userId);
    const userTier = userStats?.tier || 'free';

    // Validate premium features
    if (body.settings?.customPrompt && body.settings.customPrompt.trim()) {
      if (userTier !== 'premium') {
        return res.status(403).json({
          error: 'Premium feature required',
          message: 'Custom prompt instructions are only available for Premium members. Upgrade to unlock this feature.',
          feature: 'custom_prompt',
        });
      }
    }

    // Enforce character limits based on tier
    if (body.settings?.maxLength) {
      const maxAllowed = userTier === 'premium' ? 2000 : 280;
      if (body.settings.maxLength > maxAllowed) {
        body.settings.maxLength = maxAllowed;
      }
    }

    // Get device ID for rate limiting (prevents spam)
    const deviceId = body.deviceId || req.headers['x-forwarded-for'] as string || 'unknown';

    // Check device rate limit
    const rateLimit = checkRateLimit(deviceId);
    if (!rateLimit.allowed) {
      return res.status(429).json({
        error: 'Rate limit exceeded',
        retryAfter: rateLimit.retryAfter,
        message: `Too many requests. Please try again in ${rateLimit.retryAfter} seconds.`,
      });
    }

    // Build system prompt
    const systemPrompt = buildSystemPrompt(body.settings);

    // Call OpenAI API
    const completion = await openai.chat.completions.create({
      model: 'gpt-4o-mini',
      messages: [
        { role: 'system', content: systemPrompt },
        {
          role: 'user',
          content: `Generate a reply to this comment: "${body.comment}"`,
        },
      ],
      max_tokens: 150,
      temperature: 0.7,
    });

    const reply = completion.choices[0]?.message?.content?.trim();

    if (!reply) {
      throw new Error('No reply generated');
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

    // Increment user usage count (async)
    await incrementUserUsage(userId);

    // Get updated stats (async)
    const stats = await getUserStats(userId);

    // Return successful response
    return res.status(200).json({
      reply,
      usage: {
        promptTokens: completion.usage?.prompt_tokens,
        completionTokens: completion.usage?.completion_tokens,
        totalTokens: completion.usage?.total_tokens,
      },
      userUsage: stats
        ? {
            remainingRequests: stats.remainingRequests,
            resetAt: stats.resetAt,
          }
        : undefined,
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
