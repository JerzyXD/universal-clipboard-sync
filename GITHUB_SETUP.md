# GitHub Repository Creation Guide

## Prerequisites

1. **Accept Xcode License** (see XCODE_LICENSE_GUIDE.md)
2. **GitHub CLI installed** (already done: ~/tools/gh_2.108.0_macOS_arm64/bin/gh)
3. **GitHub authentication** (run: `gh auth login`)

## Quick Start

Once you've accepted the Xcode license and authenticated with GitHub:

```bash
cd /Users/jerzy/Documents/Projects/windows-mac-buffer
./scripts/create-github-repo.sh
```

## Manual Steps (if script fails)

### 1. Authenticate with GitHub

```bash
export PATH="$HOME/tools/gh_2.108.0_macOS_arm64/bin:$PATH"
gh auth login --hostname github.com --git-protocol https --web
```

This will open a browser window for authentication.

### 2. Create Repository

```bash
gh repo create universal-clipboard-sync \
    --private \
    --description "Cross-platform clipboard sync between Windows and macOS using Kotlin Multiplatform" \
    --license mit
```

### 3. Initialize Git Repository

```bash
cd /Users/jerzy/Documents/Projects/windows-mac-buffer
git init
git add -A
git commit -m "Initial commit: Universal Clipboard Sync v0.1.0"
```

### 4. Add Remote and Push

```bash
git remote add origin https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
git branch -M main
git push -u origin main
```

## Verification

After creating the repository:

1. **Check on GitHub**: https://github.com/YOUR_USERNAME/universal-clipboard-sync
2. **Verify files**: All source code and documentation should be visible
3. **Check README**: GitHub should render the README.md automatically
4. **Verify license**: MIT license should be displayed

## Repository Settings

After creation, configure these settings on GitHub:

### Basic Settings
- **Description**: Cross-platform clipboard sync between Windows and macOS
- **Website**: (add later if you have a website)
- **Topics**: kotlin, multiplatform, compose, clipboard, sync, windows, macos

### Features
- ✅ Issues (enabled by default)
- ✅ Projects (optional)
- ✅ Wikis (optional)
- ✅ Sponsorships (optional)

### Branch Protection (Recommended)
1. Go to Settings → Branches
2. Add rule for `main` branch:
   - ✅ Require status checks to pass before merging
   - ✅ Require branches to be up to date before merging
   - ✅ Require linear history
   - ✅ Include administrators (optional)

### GitHub Actions
- ✅ Actions should work automatically
- Check: https://github.com/YOUR_USERNAME/universal-clipboard-sync/actions

## Next Steps

After repository creation:

1. **Clone on other devices**:
   ```bash
   git clone https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
   ```

2. **Set up development environment**:
   ```bash
   ./scripts/setup.sh
   ```

3. **Start development**:
   ```bash
   ./gradlew composeApp:run
   ```

4. **Create issues** for features and bugs
5. **Accept pull requests** from contributors

## Troubleshooting

### "gh: command not found"

Add GitHub CLI to PATH:
```bash
export PATH="$HOME/tools/gh_2.108.0_macOS_arm64/bin:$PATH"
```

Add to your shell config (~/.zshrc or ~/.bashrc):
```bash
echo 'export PATH="$HOME/tools/gh_2.108.0_macOS_arm64/bin:$PATH"' >> ~/.zshrc
```

### "Permission denied (publickey)"

If using SSH instead of HTTPS:
```bash
ssh-keygen -t ed25519 -C "your_email@example.com"
# Add to GitHub: Settings → SSH and GPG keys
```

### "Repository not found"

Make sure you're authenticated:
```bash
gh auth status
```

If not authenticated:
```bash
gh auth login
```

### "Push failed"

Check remote URL:
```bash
git remote -v
```

If wrong, update:
```bash
git remote set-url origin https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
```

## Security Notes

- **Private repository**: Only you can see the code
- **MIT license**: Others can use your code
- **Branch protection**: Prevents accidental force pushes
- **Secrets**: Never commit API keys or passwords

## Resources

- [GitHub CLI Manual](https://cli.github.com/manual/)
- [GitHub Docs](https://docs.github.com/)
- [Git Documentation](https://git-scm.com/doc)

---

**Ready to create?** Run: `./scripts/create-github-repo.sh`