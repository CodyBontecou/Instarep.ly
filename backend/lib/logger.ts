/**
 * Structured logging utility for production monitoring
 * Logs are formatted as JSON in production for easy parsing by log aggregators
 */

type LogLevel = 'debug' | 'info' | 'warn' | 'error';

interface LogContext {
  [key: string]: any;
}

interface LogEntry {
  timestamp: string;
  level: LogLevel;
  message: string;
  context?: LogContext;
  environment: string;
  service: string;
}

class Logger {
  private readonly service: string;
  private readonly isProduction: boolean;

  constructor(service: string) {
    this.service = service;
    this.isProduction = process.env.NODE_ENV === 'production';
  }

  private formatLog(level: LogLevel, message: string, context?: LogContext): void {
    const entry: LogEntry = {
      timestamp: new Date().toISOString(),
      level,
      message,
      context,
      environment: this.isProduction ? 'production' : 'development',
      service: this.service,
    };

    if (this.isProduction) {
      // Production: JSON format for log aggregators (Datadog, CloudWatch, etc.)
      console.log(JSON.stringify(entry));
    } else {
      // Development: Human-readable format
      const prefix = `[${entry.timestamp}] [${level.toUpperCase()}] [${this.service}]`;
      const contextStr = context ? ` ${JSON.stringify(context)}` : '';
      console.log(`${prefix} ${message}${contextStr}`);
    }
  }

  debug(message: string, context?: LogContext): void {
    if (!this.isProduction) {
      this.formatLog('debug', message, context);
    }
  }

  info(message: string, context?: LogContext): void {
    this.formatLog('info', message, context);
  }

  warn(message: string, context?: LogContext): void {
    this.formatLog('warn', message, context);
  }

  error(message: string, error?: Error | unknown, context?: LogContext): void {
    const errorContext = {
      ...context,
      ...(error instanceof Error
        ? {
            error: {
              name: error.name,
              message: error.message,
              stack: error.stack,
            },
          }
        : { error: String(error) }),
    };
    this.formatLog('error', message, errorContext);
  }

  /**
   * Log a credit transaction event
   */
  creditTransaction(event: {
    action: 'purchase' | 'deduct' | 'refund';
    userId: string;
    transactionId?: string;
    creditAmount: number;
    balance: number;
    source: 'api' | 'webhook' | 'system';
  }): void {
    this.info(`Credit ${event.action}`, {
      ...event,
      metric: 'credit_transaction',
    });
  }

  /**
   * Log a security event
   */
  security(event: {
    type: 'auth_failure' | 'invalid_signature' | 'rate_limit' | 'suspicious_activity';
    message: string;
    context?: LogContext;
  }): void {
    this.warn(`Security: ${event.type}`, {
      ...event.context,
      securityEvent: event.type,
      metric: 'security_event',
    });
  }

  /**
   * Log a performance metric
   */
  performance(metric: {
    operation: string;
    durationMs: number;
    context?: LogContext;
  }): void {
    this.info(`Performance: ${metric.operation}`, {
      ...metric.context,
      durationMs: metric.durationMs,
      metric: 'performance',
    });
  }

  /**
   * Log a webhook event
   */
  webhook(event: {
    provider: 'apple' | 'google' | 'stripe';
    type: string;
    status: 'received' | 'processed' | 'failed' | 'duplicate';
    context?: LogContext;
  }): void {
    this.info(`Webhook ${event.status}: ${event.provider}/${event.type}`, {
      ...event.context,
      metric: 'webhook_event',
    });
  }
}

// Export logger instances for different services
export const creditLogger = new Logger('credit-system');
export const webhookLogger = new Logger('webhook');
export const authLogger = new Logger('auth');
export const apiLogger = new Logger('api');

// Export Logger class for custom instances
export { Logger };
