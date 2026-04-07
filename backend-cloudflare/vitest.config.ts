import { defineConfig } from "vitest/config";
import { cloudflareTest } from "@cloudflare/vitest-pool-workers";

export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: "./wrangler.toml" },
      miniflare: {
        bindings: {
          JWT_SECRET: "test-jwt-secret-key-minimum-32-characters-long",
          GOOGLE_AI_API_KEY: "test-google-key",
          OPENAI_API_KEY: "test-openai-key",
          ANTHROPIC_API_KEY: "test-anthropic-key",
          APPLE_CLIENT_ID: "com.test.app",
          APPLE_SHARED_SECRET: "test-apple-secret",
          CRON_SECRET: "test-cron-secret",
          ENVIRONMENT: "test",
        },
      },
    }),
  ],
});
