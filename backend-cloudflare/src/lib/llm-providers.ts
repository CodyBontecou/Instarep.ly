import { Env, LLMProvider } from '../types';

interface GenerateOptions {
  comment: string;
  profileTone: string; // This is actually the full system prompt
  profileBackground?: string | null;
}

interface LLMResponse {
  reply: string;
  provider: LLMProvider;
}

/**
 * Generate a reply using the specified LLM provider
 */
export async function generateReply(
  env: Env,
  provider: LLMProvider,
  options: GenerateOptions
): Promise<LLMResponse> {
  const systemPrompt = options.profileTone; // Already built by the route
  const userPrompt = `Generate a reply to this comment: "${options.comment}"`;

  switch (provider) {
    case 'gemini':
      return generateWithGemini(env, systemPrompt, userPrompt);
    case 'openai':
      return generateWithOpenAI(env, systemPrompt, userPrompt);
    case 'anthropic':
      return generateWithAnthropic(env, systemPrompt, userPrompt);
    default:
      throw new Error(`Unsupported provider: ${provider}`);
  }
}

/**
 * Generate reply using Google Gemini
 */
async function generateWithGemini(
  env: Env,
  systemPrompt: string,
  userPrompt: string
): Promise<LLMResponse> {
  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${env.GOOGLE_AI_API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        contents: [
          {
            role: 'user',
            parts: [{ text: `${systemPrompt}\n\n${userPrompt}` }],
          },
        ],
        generationConfig: {
          temperature: 0.8,
          maxOutputTokens: 512,
          topP: 0.95,
        },
        safetySettings: [
          { category: 'HARM_CATEGORY_HARASSMENT', threshold: 'BLOCK_ONLY_HIGH' },
          { category: 'HARM_CATEGORY_HATE_SPEECH', threshold: 'BLOCK_ONLY_HIGH' },
          { category: 'HARM_CATEGORY_SEXUALLY_EXPLICIT', threshold: 'BLOCK_ONLY_HIGH' },
          { category: 'HARM_CATEGORY_DANGEROUS_CONTENT', threshold: 'BLOCK_ONLY_HIGH' },
        ],
      }),
    }
  );

  if (!response.ok) {
    const errorText = await response.text();
    console.error(`Gemini API error - Status: ${response.status}, Response: ${errorText}`);
    
    // Try to parse error details
    try {
      const errorJson = JSON.parse(errorText);
      const errorMessage = errorJson?.error?.message || errorText;
      console.error('Gemini error details:', errorMessage);
      throw new Error(`Gemini API error: ${response.status} - ${errorMessage}`);
    } catch {
      throw new Error(`Gemini API error: ${response.status}`);
    }
  }

  const data = (await response.json()) as {
    candidates?: Array<{
      content?: {
        parts?: Array<{ text?: string }>;
      };
    }>;
  };
  const reply = data.candidates?.[0]?.content?.parts?.[0]?.text || '';

  return { reply: reply.trim(), provider: 'gemini' };
}

/**
 * Generate reply using OpenAI
 */
async function generateWithOpenAI(
  env: Env,
  systemPrompt: string,
  userPrompt: string
): Promise<LLMResponse> {
  if (!env.OPENAI_API_KEY) {
    throw new Error('OpenAI API key not configured');
  }

  const response = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${env.OPENAI_API_KEY}`,
    },
    body: JSON.stringify({
      model: 'gpt-4o-mini',
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt },
      ],
      temperature: 0.8,
      max_tokens: 512,
    }),
  });

  if (!response.ok) {
    const error = await response.text();
    console.error('OpenAI error:', error);
    throw new Error('OpenAI API error');
  }

  const data = (await response.json()) as {
    choices?: Array<{
      message?: { content?: string };
    }>;
  };
  const reply = data.choices?.[0]?.message?.content || '';

  return { reply: reply.trim(), provider: 'openai' };
}

/**
 * Generate reply using Anthropic Claude
 */
async function generateWithAnthropic(
  env: Env,
  systemPrompt: string,
  userPrompt: string
): Promise<LLMResponse> {
  if (!env.ANTHROPIC_API_KEY) {
    throw new Error('Anthropic API key not configured');
  }

  const response = await fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-api-key': env.ANTHROPIC_API_KEY,
      'anthropic-version': '2023-06-01',
    },
    body: JSON.stringify({
      model: 'claude-3-haiku-20240307',
      system: systemPrompt,
      messages: [{ role: 'user', content: userPrompt }],
      max_tokens: 512,
      temperature: 0.8,
    }),
  });

  if (!response.ok) {
    const error = await response.text();
    console.error('Anthropic error:', error);
    throw new Error('Anthropic API error');
  }

  const data = (await response.json()) as {
    content?: Array<{ text?: string }>;
  };
  const reply = data.content?.[0]?.text || '';

  return { reply: reply.trim(), provider: 'anthropic' };
}

/**
 * Get the default provider based on available API keys
 */
export function getDefaultProvider(env: Env): LLMProvider {
  // Gemini is the default, cheapest option
  if (env.GOOGLE_AI_API_KEY) return 'gemini';
  if (env.OPENAI_API_KEY) return 'openai';
  if (env.ANTHROPIC_API_KEY) return 'anthropic';
  throw new Error('No LLM provider configured');
}
