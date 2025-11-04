#!/bin/bash

# Security Check Script for GitHub Publication
# This script helps identify potential sensitive data before pushing to GitHub

echo "🔍 Checking for sensitive data in the repository..."
echo ""

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Counter for issues found
ISSUES=0

# Function to check for patterns
check_pattern() {
    local pattern=$1
    local description=$2
    local results=$(find . -type f \
        ! -path "*/node_modules/*" \
        ! -path "*/.git/*" \
        ! -path "*/build/*" \
        ! -path "*/dist/*" \
        ! -path "*/.vercel/*" \
        ! -path "*/DerivedData/*" \
        ! -name "check-sensitive.sh" \
        ! -name "*.md" \
        -exec grep -l "$pattern" {} \; 2>/dev/null)

    if [ ! -z "$results" ]; then
        echo -e "${RED}⚠️  Found: $description${NC}"
        echo "$results" | while read -r file; do
            echo "   - $file"
        done
        echo ""
        ((ISSUES++))
    fi
}

# Check for environment files
echo "📝 Checking for environment files..."
if [ -f ".env" ]; then
    echo -e "${YELLOW}⚠️  Found .env file (should be in .gitignore)${NC}"
    ((ISSUES++))
fi

if [ -f "backend/.env" ]; then
    echo -e "${YELLOW}⚠️  Found backend/.env file (should be in .gitignore)${NC}"
    ((ISSUES++))
fi

if [ -f ".mcp.json" ]; then
    echo -e "${YELLOW}⚠️  Found .mcp.json file (should be in .gitignore)${NC}"
    ((ISSUES++))
fi

echo ""

# Check for common sensitive patterns in code
echo "🔎 Scanning code for sensitive patterns..."
check_pattern "sbp_[a-zA-Z0-9]\{30,\}" "Supabase tokens"
check_pattern "sk_live_[a-zA-Z0-9]\{24,\}" "Stripe secret keys"
check_pattern "pk_live_[a-zA-Z0-9]\{24,\}" "Stripe public keys"
check_pattern "AIza[0-9A-Za-z\\-_]\{35\}" "Google API keys"
check_pattern "AKIA[0-9A-Z]\{16\}" "AWS access keys"
check_pattern "[0-9a-f]\{8\}-[0-9a-f]\{4\}-[0-9a-f]\{4\}-[0-9a-f]\{4\}-[0-9a-f]\{12\}" "UUIDs in code (might be API keys)"

# Check for hardcoded passwords
check_pattern "password['\"]\\s*[:=]\\s*['\"][^'\"]\+" "Hardcoded passwords"
check_pattern "api[_-]key['\"]\\s*[:=]\\s*['\"][^'\"]\+" "Hardcoded API keys"
check_pattern "secret['\"]\\s*[:=]\\s*['\"][^'\"]\+" "Hardcoded secrets"

# Check for private keys
echo "🔑 Checking for key files..."
if find . -name "*.pem" -o -name "*.key" -o -name "*.p12" | grep -v node_modules; then
    echo -e "${RED}⚠️  Found private key files${NC}"
    ((ISSUES++))
fi

# Check for TODO comments with sensitive info
echo ""
echo "📌 Checking for potentially sensitive TODO comments..."
check_pattern "TODO.*\(password\|secret\|key\)" "TODO comments mentioning credentials"

# Check if .gitignore exists
echo ""
echo "📋 Checking .gitignore configuration..."
if [ ! -f ".gitignore" ]; then
    echo -e "${RED}❌ No .gitignore file found!${NC}"
    ((ISSUES++))
else
    echo -e "${GREEN}✅ .gitignore file exists${NC}"

    # Check if essential patterns are in .gitignore
    if ! grep -q "\.env" .gitignore; then
        echo -e "${RED}❌ .gitignore doesn't include .env${NC}"
        ((ISSUES++))
    fi

    if ! grep -q "node_modules" .gitignore; then
        echo -e "${RED}❌ .gitignore doesn't include node_modules${NC}"
        ((ISSUES++))
    fi

    if ! grep -q "\.mcp\.json" .gitignore; then
        echo -e "${YELLOW}⚠️  .gitignore doesn't include .mcp.json${NC}"
        ((ISSUES++))
    fi
fi

# Check for nested git repos
echo ""
echo "🔗 Checking for nested git repositories..."
nested_git=$(find . -name ".git" -type d | grep -v "^\./\.git$")
if [ ! -z "$nested_git" ]; then
    echo -e "${YELLOW}⚠️  Found nested git repositories:${NC}"
    echo "$nested_git"
    echo "   Consider using submodules or merging into main repo"
    ((ISSUES++))
fi

# Check example files
echo ""
echo "📄 Checking for example configuration files..."
if [ ! -f ".mcp.json.example" ] && [ -f ".mcp.json" ]; then
    echo -e "${YELLOW}⚠️  Consider creating .mcp.json.example${NC}"
fi

if [ ! -f "backend/.env.example" ] && [ -f "backend/.env" ]; then
    echo -e "${YELLOW}⚠️  Consider creating backend/.env.example${NC}"
fi

# Summary
echo ""
echo "=========================================="
if [ $ISSUES -eq 0 ]; then
    echo -e "${GREEN}✅ No issues found! Repository looks safe to publish.${NC}"
    exit 0
else
    echo -e "${RED}⚠️  Found $ISSUES potential issue(s).${NC}"
    echo "Please review the findings above before publishing to GitHub."
    echo ""
    echo "Recommendations:"
    echo "1. Add sensitive files to .gitignore"
    echo "2. Remove hardcoded credentials from code"
    echo "3. Use environment variables for secrets"
    echo "4. Create .example files for configuration templates"
    exit 1
fi
