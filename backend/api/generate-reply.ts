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
    tone?: string;
    style?: string;
    maxLength?: number;
    includeEmojis?: boolean;
    customPrompt?: string;
  };
}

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
  if (settings?.customPrompt) {
    return settings.customPrompt;
  }

  let prompt = 'You are a helpful assistant that generates thoughtful, engaging replies to social media comments.';

  if (settings?.tone) {
    prompt += ` Use a ${settings.tone} tone.`;
  }

  if (settings?.style) {
    prompt += ` Write in a ${settings.style} style.`;
  }

  if (settings?.includeEmojis) {
    prompt += ' You may include relevant emojis to make the reply more engaging.';
  } else {
    prompt += ' Do not use emojis.';
  }

  if (settings?.maxLength) {
    prompt += ` Keep the reply under ${settings.maxLength} characters.`;
  }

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
