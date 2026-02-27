#!/bin/bash

# Setup D1 database for Instarep.ly
# Run this script after `wrangler login`

set -e

echo "🚀 Setting up D1 database for Instarep.ly..."

# Create production database
echo "📦 Creating production database..."
DB_OUTPUT=$(wrangler d1 create instarep-ly-db 2>&1 || true)
echo "$DB_OUTPUT"

# Extract database ID
PROD_DB_ID=$(echo "$DB_OUTPUT" | grep "database_id" | awk '{print $3}' | tr -d '"')

if [ -n "$PROD_DB_ID" ]; then
  echo "✅ Production database created with ID: $PROD_DB_ID"
  echo ""
  echo "📝 Add this to your wrangler.toml:"
  echo ""
  echo '[[d1_databases]]'
  echo 'binding = "DB"'
  echo 'database_name = "instarep-ly-db"'
  echo "database_id = \"$PROD_DB_ID\""
  echo 'migrations_dir = "migrations"'
else
  echo "⚠️  Database may already exist or there was an error."
  echo "Run 'wrangler d1 list' to see existing databases."
fi

echo ""
echo "📋 Next steps:"
echo "1. Update wrangler.toml with the database_id"
echo "2. Run: npm run db:migrate:remote"
echo "3. Set secrets: wrangler secret put JWT_SECRET"
echo "4. Deploy: npm run deploy"
