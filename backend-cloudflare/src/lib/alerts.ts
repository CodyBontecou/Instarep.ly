/**
 * Error alerting via ntfy.sh + GitHub Actions auto-fix
 * 
 * - ntfy.sh: Push notifications to your phone
 * - GitHub Actions: Trigger Claude to analyze and fix errors
 */

interface AlertOptions {
  title?: string;
  priority?: 'min' | 'low' | 'default' | 'high' | 'urgent';
  tags?: string[];
}

interface GitHubAlertOptions {
  owner: string;
  repo: string;
  token: string;
}

/**
 * Send a push notification via ntfy.sh
 */
export async function sendAlert(
  message: string,
  ntfyTopic: string,
  options: AlertOptions = {}
): Promise<void> {
  const { title = 'Instarep.ly Alert', priority = 'high', tags = ['warning'] } = options;

  try {
    await fetch(`https://ntfy.sh/${ntfyTopic}`, {
      method: 'POST',
      headers: {
        // Strip non-ASCII from title (HTTP header limitation)
        'Title': title.replace(/[^\x00-\x7F]/g, '').trim() || 'Alert',
        'Priority': priority,
        'Tags': tags.join(','),
      },
      body: message,
    });
  } catch (e) {
    console.error('Failed to send ntfy alert:', e);
  }
}

/**
 * Trigger GitHub Actions workflow to auto-fix error with Claude
 */
export async function triggerGitHubAutoFix(
  error: Error,
  context: string,
  options: GitHubAlertOptions
): Promise<void> {
  const { owner, repo, token } = options;

  try {
    await fetch(`https://api.github.com/repos/${owner}/${repo}/dispatches`, {
      method: 'POST',
      headers: {
        'Accept': 'application/vnd.github+json',
        'Authorization': `Bearer ${token}`,
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        event_type: 'worker-error',
        client_payload: {
          endpoint: context,
          error: error.message,
          stack: error.stack || '',
          timestamp: new Date().toISOString(),
        },
      }),
    });
  } catch (e) {
    console.error('Failed to trigger GitHub auto-fix:', e);
  }
}

/**
 * Send error alert via ntfy + optionally trigger GitHub auto-fix
 */
export async function alertError(
  error: Error,
  ntfyTopic: string,
  context?: string,
  githubOptions?: GitHubAlertOptions
): Promise<void> {
  const message = [
    context ? `Context: ${context}` : null,
    `Error: ${error.message}`,
    error.stack ? `\nStack: ${error.stack.split('\n').slice(0, 3).join('\n')}` : null,
  ]
    .filter(Boolean)
    .join('\n');

  // Send ntfy notification
  await sendAlert(message, ntfyTopic, {
    title: 'Instarep.ly Error',
    priority: 'high',
    tags: ['rotating_light', 'x'],
  });

  // Trigger GitHub auto-fix if configured
  if (githubOptions) {
    await triggerGitHubAutoFix(error, context || 'unknown', githubOptions);
  }
}

/**
 * Send critical alert (urgent priority)
 */
export async function alertCritical(
  message: string,
  ntfyTopic: string
): Promise<void> {
  await sendAlert(message, ntfyTopic, {
    title: 'CRITICAL - Instarep.ly',
    priority: 'urgent',
    tags: ['fire', 'skull'],
  });
}
