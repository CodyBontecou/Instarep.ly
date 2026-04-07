import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { logger } from 'hono/logger';
import { Env } from './types';
import { alertError } from './lib/alerts';

// Import route handlers
import { authRoutes } from './routes/auth';
import { profileRoutes } from './routes/profiles';
import { generateReplyRoute } from './routes/generate-reply';
import { userStatsRoute } from './routes/user-stats';
import { creditPurchaseRoute } from './routes/credit-purchase';
import { refreshRoute } from './routes/refresh';
import { webhookRoutes } from './routes/webhooks';
import { cronHandler } from './routes/cron';
import { userDeleteRoute } from './routes/user-delete';

const app = new Hono<{ Bindings: Env }>();

// Global middleware
app.use('*', logger());
app.use('*', cors({
  origin: '*', // iOS app
  allowHeaders: ['Content-Type', 'Authorization'],
  allowMethods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
}));

// Health check
app.get('/', (c) => {
  return c.json({
    status: 'ok',
    service: 'instarep.ly-api',
    version: '1.0.0',
    environment: c.env.ENVIRONMENT,
  });
});

// API Routes
app.route('/api/auth', authRoutes);
app.route('/api/profiles', profileRoutes);
app.post('/api/generate-reply', generateReplyRoute);
app.get('/api/user-stats', userStatsRoute);
app.post('/api/credit-purchase', creditPurchaseRoute);
app.post('/api/refresh', refreshRoute);
app.route('/api/webhooks', webhookRoutes);
app.post('/api/cron/reset-credits', cronHandler);
app.delete('/api/user/delete', userDeleteRoute);

// 404 handler
app.notFound((c) => {
  return c.json({ error: 'Not Found' }, 404);
});

// Error handler
app.onError(async (err, c) => {
  console.error('Unhandled error:', err);

  // Send alert if NTFY_TOPIC is configured
  if (c.env.NTFY_TOPIC) {
    const context = `${c.req.method} ${c.req.path}`;
    
    // GitHub auto-fix options (optional)
    const githubOptions = c.env.GITHUB_TOKEN && c.env.GITHUB_REPO_OWNER && c.env.GITHUB_REPO_NAME
      ? {
          token: c.env.GITHUB_TOKEN,
          owner: c.env.GITHUB_REPO_OWNER,
          repo: c.env.GITHUB_REPO_NAME,
        }
      : undefined;

    // Use waitUntil to not block the response
    c.executionCtx.waitUntil(alertError(err, c.env.NTFY_TOPIC, context, githubOptions));
  }

  return c.json({ error: 'Internal Server Error' }, 500);
});

// Export for Cloudflare Workers
export default {
  fetch: app.fetch,

  // Scheduled handler for cron triggers
  async scheduled(event: ScheduledEvent, env: Env, ctx: ExecutionContext): Promise<void> {
    console.log('Cron triggered:', event.cron);

    // Call the reset credits endpoint internally
    const request = new Request('https://internal/api/cron/reset-credits', {
      method: 'POST',
      headers: {
        'x-cron-secret': env.CRON_SECRET,
      },
    });

    // Create a minimal app context for the cron
    const honoApp = new Hono<{ Bindings: Env }>();
    honoApp.post('/api/cron/reset-credits', cronHandler);

    const response = await honoApp.fetch(request, env);
    const result = await response.json();
    console.log('Cron result:', result);
  },
};
