#!/usr/bin/env bash
set -euo pipefail

# Скрипт для инициализации GitHub репозитория

echo "🚀 Creating GitHub repository for Universal Clipboard Sync"
echo "=========================================================="
echo ""

# Проверить gh CLI
if ! command -v gh &> /dev/null; then
    echo "❌ GitHub CLI (gh) not found"
    echo "Install from: https://cli.github.com/"
    exit 1
fi

# Проверить авторизацию
if ! gh auth status &> /dev/null; then
    echo "🔐 Not authenticated with GitHub"
    echo "Please run: gh auth login"
    exit 1
fi

echo "✅ GitHub CLI authenticated"
echo ""

# Создать репозиторий
REPO_NAME="universal-clipboard-sync"
echo "📦 Creating repository: $REPO_NAME"

gh repo create "$REPO_NAME" \
    --private \
    --description "Cross-platform clipboard sync between Windows and macOS using Kotlin Multiplatform" \
    --license mit \
    --clone=false

echo ""
echo "✅ Repository created successfully!"
echo ""

# Добавить remote
echo "🔗 Adding remote origin..."
git remote add origin "https://github.com/$(gh api user --jq .login)/$REPO_NAME.git"

echo ""
echo "✅ Remote origin added"
echo ""

# Добавить все файлы
echo "📝 Staging files..."
git add -A

echo ""
echo "✅ Files staged"
echo ""

# Сделать первый коммит
echo "💾 Creating initial commit..."
git commit -m "Initial commit: Universal Clipboard Sync v0.1.0

- Kotlin Multiplatform project structure
- Compose Multiplatform desktop UI
- SQLDelight database with FTS5 search
- JVM clipboard monitor (AWT)
- P2P sync skeleton (mDNS + WebSocket)
- Comprehensive documentation (12 files)
- GitHub Actions CI workflow

Features:
- Cross-platform clipboard synchronization
- History tracking with device attribution
- Full-text search
- Configurable history limits
- P2P local network sync

Tech stack:
- Kotlin 2.1.0
- Compose Multiplatform 1.7.3
- SQLDelight 2.0.2
- Ktor 3.0.3
- JmDNS 3.4.1"

echo ""
echo "✅ Initial commit created"
echo ""

# Отправить на GitHub
echo "🚀 Pushing to GitHub..."
git branch -M main
git push -u origin main

echo ""
echo "✅ Successfully pushed to GitHub!"
echo ""
echo "🎉 Repository URL: https://github.com/$(gh api user --jq .login)/$REPO_NAME"
echo ""
echo "Next steps:"
echo "  1. Review repository on GitHub"
echo "  2. Add collaborators (if needed)"
echo "  3. Enable GitHub Pages (optional)"
echo "  4. Set up branch protection (recommended)"
echo ""