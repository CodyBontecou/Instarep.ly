/**
 * LLM Provider Abstraction Layer
 *
 * Supports multiple AI providers with a unified interface:
 * - Gemini (default): Google's Gemini 2.5 Flash (gemini-2.5-flash-exp)
 * - OpenAI (optional): GPT-4o-mini
 * - Anthropic (optional): Claude 3.5 Haiku
 */

import { GoogleGenerativeAI } from '@google/generative-ai';
import OpenAI from 'openai';

// ============================================================================
// Types & Interfaces
// ============================================================================

export type LLMProviderType = 'gemini' | 'openai' | 'anthropic';

export interface LLMRequest {
  systemPrompt: string;
  userPrompt: string;
  maxTokens?: number;
  temperature?: number;
}

export interface LLMResponse {
  content: string;
  usage?: {
    promptTokens?: number;
    completionTokens?: number;
    totalTokens?: number;
  };
}

export interface LLMProvider {
  generateCompletion(request: LLMRequest): Promise<LLMResponse>;
  getProviderName(): string;
}

// ============================================================================
// Gemini Provider (Default)
// ============================================================================

export class GeminiProvider implements LLMProvider {
  private client: GoogleGenerativeAI;
  private model: string;

  constructor(apiKey: string, model: string = 'gemini-2.5-flash-exp') {
    this.client = new GoogleGenerativeAI(apiKey);
    this.model = model;
  }

  async generateCompletion(request: LLMRequest): Promise<LLMResponse> {
    const model = this.client.getGenerativeModel({ model: this.model });

    // Combine system and user prompts for Gemini
    const fullPrompt = `${request.systemPrompt}\n\nUser Request: ${request.userPrompt}`;

    const result = await model.generateContent({
      contents: [{ role: 'user', parts: [{ text: fullPrompt }] }],
      generationConfig: {
        maxOutputTokens: request.maxTokens || 150,
        temperature: request.temperature || 0.7,
      },
    });

    const response = result.response;
    const text = response.text();

    // Gemini doesn't always provide token usage, so we estimate or return undefined
    const usage = response.usageMetadata
      ? {
          promptTokens: response.usageMetadata.promptTokenCount,
          completionTokens: response.usageMetadata.candidatesTokenCount,
          totalTokens: response.usageMetadata.totalTokenCount,
        }
      : undefined;

    return {
      content: text,
      usage,
    };
  }

  getProviderName(): string {
    return 'Gemini';
  }
}

// ============================================================================
// OpenAI Provider (Optional)
// ============================================================================

export class OpenAIProvider implements LLMProvider {
  private client: OpenAI;
  private model: string;

  constructor(apiKey: string, model: string = 'gpt-4o-mini') {
    this.client = new OpenAI({ apiKey });
    this.model = model;
  }

  async generateCompletion(request: LLMRequest): Promise<LLMResponse> {
    const completion = await this.client.chat.completions.create({
      model: this.model,
      messages: [
        { role: 'system', content: request.systemPrompt },
        { role: 'user', content: request.userPrompt },
      ],
      max_tokens: request.maxTokens || 150,
      temperature: request.temperature || 0.7,
    });

    const content = completion.choices[0]?.message?.content?.trim() || '';

    return {
      content,
      usage: {
        promptTokens: completion.usage?.prompt_tokens,
        completionTokens: completion.usage?.completion_tokens,
        totalTokens: completion.usage?.total_tokens,
      },
    };
  }

  getProviderName(): string {
    return 'OpenAI';
  }
}

// ============================================================================
// Anthropic Provider (Optional)
// ============================================================================

export class AnthropicProvider implements LLMProvider {
  private apiKey: string;
  private model: string;

  constructor(apiKey: string, model: string = 'claude-3-5-haiku-20241022') {
    this.apiKey = apiKey;
    this.model = model;
  }

  async generateCompletion(request: LLMRequest): Promise<LLMResponse> {
    // Make direct API call to Anthropic
    const response = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': this.apiKey,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model: this.model,
        max_tokens: request.maxTokens || 150,
        temperature: request.temperature || 0.7,
        system: request.systemPrompt,
        messages: [
          {
            role: 'user',
            content: request.userPrompt,
          },
        ],
      }),
    });

    if (!response.ok) {
      throw new Error(`Anthropic API error: ${response.statusText}`);
    }

    const data = await response.json();
    const content = data.content[0]?.text || '';

    return {
      content,
      usage: {
        promptTokens: data.usage?.input_tokens,
        completionTokens: data.usage?.output_tokens,
        totalTokens:
          (data.usage?.input_tokens || 0) + (data.usage?.output_tokens || 0),
      },
    };
  }

  getProviderName(): string {
    return 'Anthropic';
  }
}

// ============================================================================
// Provider Factory
// ============================================================================

export function createLLMProvider(
  providerType?: LLMProviderType
): LLMProvider {
  // Default to Gemini if no provider specified
  const provider = providerType || 'gemini';

  switch (provider) {
    case 'gemini': {
      const apiKey = process.env.GOOGLE_AI_API_KEY;
      if (!apiKey) {
        throw new Error('GOOGLE_AI_API_KEY environment variable is not set');
      }
      return new GeminiProvider(apiKey);
    }

    case 'openai': {
      const apiKey = process.env.OPENAI_API_KEY;
      if (!apiKey) {
        throw new Error('OPENAI_API_KEY environment variable is not set');
      }
      return new OpenAIProvider(apiKey);
    }

    case 'anthropic': {
      const apiKey = process.env.ANTHROPIC_API_KEY;
      if (!apiKey) {
        throw new Error('ANTHROPIC_API_KEY environment variable is not set');
      }
      return new AnthropicProvider(apiKey);
    }

    default:
      throw new Error(`Unknown LLM provider: ${provider}`);
  }
}
