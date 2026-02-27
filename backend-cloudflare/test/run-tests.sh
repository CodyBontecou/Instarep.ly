#!/bin/bash
# Run tests with integrated server startup
cd "$(dirname "$0")/.."

# Start server in background
npm run dev &
SERVER_PID=$!
echo "Started server with PID: $SERVER_PID"

# Wait for server to be ready
echo "Waiting for server..."
for i in {1..30}; do
    if curl -s http://localhost:3001/ > /dev/null 2>&1; then
        echo "Server ready!"
        break
    fi
    sleep 1
done

# Run tests
echo ""
echo "=== Test 1: Health Check ==="
curl -s http://localhost:3001/ | jq .

# Note: Auth with real Apple/Google tokens isn't possible in this test
# We'll test other endpoints by creating a test JWT manually

echo ""
echo "=== Test 2: Generate Test JWT ==="
# Using jose to create a test token (requires node)
TEST_USER_ID="test-user-$(date +%s)"
TOKEN=$(node -e "
const jose = require('jose');
const secret = new TextEncoder().encode('$JWT_SECRET' || '6nXex4DxGQXzlqcbuDqx96XcGI2cvM4ErE8ysGD/NGc=');
(async () => {
  const token = await new jose.SignJWT({ sub: '$TEST_USER_ID' })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(secret);
  console.log(token);
})();
" 2>/dev/null)

if [ -z "$TOKEN" ]; then
    echo "❌ Failed to generate test token"
    kill $SERVER_PID 2>/dev/null
    exit 1
fi
echo "✅ Generated test token: ${TOKEN:0:50}..."

echo ""
echo "=== Test 3: User Stats (will fail - no user in DB) ==="
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3001/api/user-stats | jq .

echo ""
echo "=== Test 4: List Profiles (will fail - no user in DB) ==="
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3001/api/profiles | jq .

echo ""
echo "=== Test 5: Unauthorized Request ==="
curl -s http://localhost:3001/api/user-stats | jq .

echo ""
echo "=== Test 6: Invalid Token ==="
curl -s -H "Authorization: Bearer invalid-token" http://localhost:3001/api/user-stats | jq .

echo ""
echo "=== Test 7: Cron Reset (with secret) ==="
curl -s -X POST \
    -H "x-cron-secret: test-cron-secret-for-dev" \
    "http://localhost:3001/api/cron/reset-credits" | jq .

echo ""
echo "=== Test 8: 404 Handler ==="
curl -s http://localhost:3001/api/nonexistent | jq .

echo ""
echo "=== Tests Complete ==="

# Cleanup
kill $SERVER_PID 2>/dev/null
wait $SERVER_PID 2>/dev/null
echo "Server stopped"
