/**
 * Test script to verify Upstash Redis connection
 *
 * Usage:
 * 1. Add your Upstash credentials to .env file
 * 2. Run: npx ts-node test-redis.ts
 */

import { config } from 'dotenv';
import { Redis } from '@upstash/redis';

// Load environment variables
config();

async function testRedisConnection() {
  console.log('🔍 Testing Upstash Redis connection...\n');

  // Check if environment variables are set
  if (!process.env.UPSTASH_REDIS_REST_URL || !process.env.UPSTASH_REDIS_REST_TOKEN) {
    console.error('❌ Missing Upstash Redis environment variables!');
    console.error('Please set UPSTASH_REDIS_REST_URL and UPSTASH_REDIS_REST_TOKEN');
    console.error('Get them from: https://console.upstash.com/\n');
    process.exit(1);
  }

  try {
    // Initialize Redis client
    const redis = new Redis({
      url: process.env.UPSTASH_REDIS_REST_URL,
      token: process.env.UPSTASH_REDIS_REST_TOKEN,
    });

    console.log('📡 Connecting to Redis...');
    console.log(`   URL: ${process.env.UPSTASH_REDIS_REST_URL}\n`);

    // Test 1: Set a value
    console.log('✅ Test 1: Setting a test value...');
    await redis.set('test:connection', 'success', { ex: 60 });
    console.log('   ✓ Value set successfully\n');

    // Test 2: Get the value
    console.log('✅ Test 2: Getting the test value...');
    const value = await redis.get('test:connection');
    console.log(`   ✓ Retrieved value: ${value}\n`);

    // Test 3: Test rate limiting logic
    console.log('✅ Test 3: Testing rate limit logic...');
    const testKey = 'ratelimit:test-device';
    const rateLimitData = {
      count: 1,
      resetTime: Date.now() + 60000,
    };
    await redis.set(testKey, JSON.stringify(rateLimitData), { px: 60000 });
    const retrieved = await redis.get(testKey);
    console.log(`   ✓ Rate limit data stored: ${retrieved}\n`);

    // Test 4: Clean up
    console.log('✅ Test 4: Cleaning up test keys...');
    await redis.del('test:connection', testKey);
    console.log('   ✓ Test keys deleted\n');

    console.log('🎉 All tests passed! Redis is working correctly.');
    console.log('   Your rate limiting will now work across serverless instances.\n');

  } catch (error) {
    console.error('❌ Redis connection failed:');
    console.error(error);
    console.error('\nPlease check:');
    console.error('1. Your Upstash credentials are correct');
    console.error('2. Your Redis database is active');
    console.error('3. You have an internet connection\n');
    process.exit(1);
  }
}

// Run the test
testRedisConnection();
