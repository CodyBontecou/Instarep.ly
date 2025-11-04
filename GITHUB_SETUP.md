# GitHub Setup Guide

This guide will help you prepare and publish your project to GitHub safely.

## ⚠️ Critical Security Steps

### 1. Sensitive Files Already Protected

The `.gitignore` has been configured to protect:
- ✅ `.mcp.json` (contains Supabase access token)
- ✅ `.env` files (contains API keys and secrets)
- ✅ `.claude/` directory (local configuration)
- ✅ `.vercel/` directory (deployment metadata)
- ✅ API keys and credentials
- ✅ Build artifacts and generated files

### 2. Configuration Examples

Template files have been created for sharing configuration structure:
- `.mcp.json.example` - MCP server configuration template
- `backend/.env.example` - Backend environment variables template

**Action Required:** Update these example files to include all required environment variables (with placeholder values).

### 3. Nested Git Repository Warning

There's a nested git repository in `InstaReply/.git/`. You have two options:

#### Option A: Use Git Submodule (Recommended if InstaReply is a separate project)
```bash
# Remove the nested .git directory first
rm -rf InstaReply/.git

# Add it as a submodule
git submodule add <repository-url> InstaReply
```

#### Option B: Merge into main repository (Recommended for monorepo)
```bash
# Remove the nested .git directory
rm -rf InstaReply/.git

# The files will be tracked by the main repository
```

Currently, the `.gitignore` is set to ignore `InstaReply/.git/` (Option B).

## 📋 Pre-Publication Checklist

Before pushing to GitHub, verify:

### Configuration Files
- [ ] Created `.mcp.json.example` with placeholder values
- [ ] Verified `backend/.env.example` exists and is up to date
- [ ] All sensitive credentials are in `.gitignore`
- [ ] No hardcoded API keys in source code

### Documentation
- [ ] Update README.md with project description
- [ ] Document setup instructions
- [ ] List required environment variables
- [ ] Include contribution guidelines (if open source)

### Code Quality
- [ ] Remove console.log debugging statements
- [ ] Remove TODO comments with sensitive info
- [ ] Update package.json metadata (name, description, author, license)
- [ ] Add LICENSE file (if not already present)

### Dependencies
- [ ] Review node_modules are ignored
- [ ] Verify package.json has correct dependencies
- [ ] Check for security vulnerabilities: `npm audit`

## 🚀 Initialize Git Repository

```bash
# Initialize repository
git init

# Add all files (respecting .gitignore)
git add .

# Review what will be committed
git status

# Verify no sensitive files are staged
git status | grep -E '\.env|\.mcp\.json|\.key|\.pem'

# Create initial commit
git commit -m "Initial commit: InstaReply project"
```

## 📤 Push to GitHub

### Create GitHub Repository

1. Go to https://github.com/new
2. Create a new repository (public or private)
3. **DO NOT** initialize with README, .gitignore, or license (you already have these)

### Push to GitHub

```bash
# Add remote repository
git remote add origin https://github.com/yourusername/instarep.ly.git

# Push to GitHub
git push -u origin main
```

If you're on 'master' branch instead of 'main':
```bash
# Rename branch to main
git branch -M main
git push -u origin main
```

## 🔒 Post-Publication Security Check

After pushing, verify:

1. **Check GitHub repository** to ensure no sensitive files were committed
2. **Search for credentials** in your repository:
   ```bash
   # Clone to a fresh directory and search
   git clone <your-repo-url> temp-check
   cd temp-check
   grep -r "sbp_" .  # Check for Supabase tokens
   grep -r "sk_" .   # Check for secret keys
   grep -r "api_key" . --include="*.swift" --include="*.ts"
   ```

3. **If credentials were exposed:**
   - ⚠️ **IMMEDIATELY** rotate all API keys and tokens
   - Remove sensitive data from git history:
     ```bash
     git filter-branch --force --index-filter \
       "git rm --cached --ignore-unmatch .mcp.json" \
       --prune-empty --tag-name-filter cat -- --all

     git push origin --force --all
     ```
   - Consider using tools like [BFG Repo-Cleaner](https://rtyley.github.io/bfg-repo-cleaner/)

## 🔐 Secrets Management for Contributors

For team members or contributors:

1. Share the example configuration files
2. Provide secrets through secure channels (1Password, AWS Secrets Manager, etc.)
3. Document required environment variables in README.md

## 📝 Recommended README Sections

Your README.md should include:

1. **Project Description** - What does InstaReply do?
2. **Features** - Key functionality
3. **Prerequisites** - Required tools and versions
4. **Installation** - Setup steps
5. **Configuration** - Environment variables needed
6. **Usage** - How to run the app
7. **Architecture** - Project structure overview
8. **Contributing** - Guidelines (if open source)
9. **License** - License information

## 🏗️ Project Structure

```
Instarep.ly/
├── App/                    # Main iOS app
├── InstaReply/            # Core InstaReply module
├── Keyboard/              # Keyboard extension
├── Shared/                # Shared code
├── backend/               # Node.js backend (Vercel)
├── api/                   # API routes
├── fastlane/              # iOS automation
├── .gitignore             # Comprehensive ignore rules
├── .mcp.json.example      # MCP configuration template
└── README.md              # Project documentation
```

## ⚙️ CI/CD Considerations

If setting up GitHub Actions:

1. Store secrets in GitHub Secrets (Settings → Secrets and variables → Actions)
2. Never log sensitive information in CI
3. Use environment-specific configurations

Example GitHub Actions secrets to add:
- `SUPABASE_ACCESS_TOKEN`
- `SUPABASE_PROJECT_REF`
- Any API keys needed for builds

## 📞 Need Help?

If you accidentally commit sensitive data:
1. Don't panic, but act quickly
2. Rotate all exposed credentials immediately
3. Clean git history using tools mentioned above
4. Consider making the repository private temporarily

## ✅ Final Verification

Before making the repository public:

```bash
# Search for common sensitive patterns
git grep -i "password"
git grep -i "secret"
git grep -i "api[_-]key"
git grep -i "token"
git grep -E "sbp_[a-zA-Z0-9]+"  # Supabase tokens
```

Review any matches to ensure they're not actual credentials.
