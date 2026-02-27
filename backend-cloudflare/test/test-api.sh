#!/bin/bash
# API Test Script for Cloudflare Workers Backend
# Run with: ./test/test-api.sh

BASE_URL="${1:-http://localhost:3001}"
TOKEN=""

echo "🧪 Testing Instarep.ly Cloudflare Workers API"
echo "Base URL: $BASE_URL"
echo "=============================================="

# Helper function
test_endpoint() {
    local name="$1"
    local method="$2"
    local endpoint="$3"
    local data="$4"
    local auth="$5"
    
    echo -n "Testing $name... "
    
    if [ "$auth" = "true" ] && [ -n "$TOKEN" ]; then
        AUTH_HEADER="-H \"Authorization: Bearer $TOKEN\""
    else
        AUTH_HEADER=""
    fi
    
    if [ "$method" = "GET" ]; then
        RESPONSE=$(curl -s -w "\n%{http_code}" $AUTH_HEADER "$BASE_URL$endpoint")
    else
        RESPONSE=$(curl -s -w "\n%{http_code}" -X "$method" \
            -H "Content-Type: application/json" \
            $AUTH_HEADER \
            -d "$data" \
            "$BASE_URL$endpoint")
    fi
    
    HTTP_CODE=$(echo "$RESPONSE" | tail -n 1)
    BODY=$(echo "$RESPONSE" | sed '$d')
    
    if [[ "$HTTP_CODE" =~ ^2 ]]; then
        echo "✅ $HTTP_CODE"
    else
        echo "❌ $HTTP_CODE"
        echo "   Response: $BODY"
    fi
    
    echo "$BODY"
}

# Test 1: Health Check
echo ""
echo "📍 Test 1: Health Check"
RESPONSE=$(curl -s "$BASE_URL/")
echo "$RESPONSE" | jq . 2>/dev/null || echo "$RESPONSE"

# Test 2: Auth (create test user)
echo ""
echo "📍 Test 2: Authentication"
AUTH_RESPONSE=$(curl -s -X POST \
    -H "Content-Type: application/json" \
    -d '{"provider":"apple","id_token":"test-token","apple_user_id":"test-user-cloudflare-001","email":"test@example.com"}' \
    "$BASE_URL/api/auth")
echo "$AUTH_RESPONSE" | jq . 2>/dev/null || echo "$AUTH_RESPONSE"

# Extract token
TOKEN=$(echo "$AUTH_RESPONSE" | jq -r '.token // empty')
if [ -n "$TOKEN" ]; then
    echo "✅ Got JWT token"
else
    echo "❌ No token received"
    exit 1
fi

# Test 3: User Stats
echo ""
echo "📍 Test 3: User Stats"
STATS_RESPONSE=$(curl -s \
    -H "Authorization: Bearer $TOKEN" \
    "$BASE_URL/api/user-stats")
echo "$STATS_RESPONSE" | jq . 2>/dev/null || echo "$STATS_RESPONSE"

# Test 4: List Profiles
echo ""
echo "📍 Test 4: List Profiles"
PROFILES_RESPONSE=$(curl -s \
    -H "Authorization: Bearer $TOKEN" \
    "$BASE_URL/api/profiles")
echo "$PROFILES_RESPONSE" | jq . 2>/dev/null || echo "$PROFILES_RESPONSE"

# Test 5: Create Profile
echo ""
echo "📍 Test 5: Create Profile"
CREATE_PROFILE_RESPONSE=$(curl -s -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $TOKEN" \
    -d '{"name":"Test Work Profile","tone":"professional","background":"Software engineer at a tech company"}' \
    "$BASE_URL/api/profiles")
echo "$CREATE_PROFILE_RESPONSE" | jq . 2>/dev/null || echo "$CREATE_PROFILE_RESPONSE"

PROFILE_ID=$(echo "$CREATE_PROFILE_RESPONSE" | jq -r '.profile.id // empty')

# Test 6: Generate Reply
echo ""
echo "📍 Test 6: Generate Reply"
REPLY_RESPONSE=$(curl -s -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $TOKEN" \
    -d '{"comment":"Great photo! Where was this taken?"}' \
    "$BASE_URL/api/generate-reply")
echo "$REPLY_RESPONSE" | jq . 2>/dev/null || echo "$REPLY_RESPONSE"

# Test 7: Token Refresh
echo ""
echo "📍 Test 7: Token Refresh"
REFRESH_RESPONSE=$(curl -s -X POST \
    -H "Authorization: Bearer $TOKEN" \
    "$BASE_URL/api/refresh")
echo "$REFRESH_RESPONSE" | jq . 2>/dev/null || echo "$REFRESH_RESPONSE"

# Test 8: Delete Profile (if created)
if [ -n "$PROFILE_ID" ]; then
    echo ""
    echo "📍 Test 8: Delete Profile"
    DELETE_RESPONSE=$(curl -s -X DELETE \
        -H "Authorization: Bearer $TOKEN" \
        "$BASE_URL/api/profiles/$PROFILE_ID")
    echo "$DELETE_RESPONSE" | jq . 2>/dev/null || echo "$DELETE_RESPONSE"
fi

# Test 9: Cron endpoint (with secret)
echo ""
echo "📍 Test 9: Cron Reset Credits"
CRON_RESPONSE=$(curl -s -X POST \
    -H "x-cron-secret: test-cron-secret-for-dev" \
    "$BASE_URL/api/cron/reset-credits")
echo "$CRON_RESPONSE" | jq . 2>/dev/null || echo "$CRON_RESPONSE"

# Test 10: Rate limiting (optional - sends many requests)
echo ""
echo "📍 Test 10: Rate Limiting (skipped - enable manually)"
# Uncomment to test rate limiting:
# for i in {1..35}; do
#     curl -s -X POST \
#         -H "Content-Type: application/json" \
#         -H "Authorization: Bearer $TOKEN" \
#         -d '{"comment":"test"}' \
#         "$BASE_URL/api/generate-reply" | jq -r '.error // .reply // "ok"'
# done

echo ""
echo "=============================================="
echo "🎉 Tests complete!"
