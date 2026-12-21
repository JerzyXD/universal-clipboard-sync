# Xcode License Acceptance Guide

## Problem

Git operations are blocked on macOS because the Xcode license has not been accepted.

## Solution

### Option 1: Accept License via Terminal (Recommended)

1. Open Terminal app
2. Run:
   ```bash
   sudo xcodebuild -license accept
   ```
3. Enter your administrator password when prompted
4. Verify:
   ```bash
   git --version
   ```

### Option 2: Accept License via Xcode App

1. Open Xcode app from Applications
2. Click "Agree" when prompted to accept the license agreement
3. Close Xcode
4. Verify:
   ```bash
   git --version
   ```

### Option 3: Accept License via Command Line (Alternative)

If Option 1 doesn't work, try:

```bash
sudo xcodebuild -license
```

Then press `space` to scroll to the end, type `agree`, and press `enter`.

## Verification

After accepting the license, verify Git works:

```bash
cd /Users/jerzy/Documents/Projects/windows-mac-buffer
git status
```

You should see repository status without license errors.

## Next Steps

Once Git is working, run the repository creation script:

```bash
./scripts/create-github-repo.sh
```

## Troubleshooting

### "sudo: a terminal is required to read the password"

If you get this error, you need to run the command in a real terminal (not in a script or CI environment).

### "xcodebuild: error: license agreement not found"

Try reinstalling Command Line Tools:

```bash
xcode-select --install
```

### Still not working?

Try resetting Xcode preferences:

```bash
defaults delete com.apple.dt.Xcode
```

Then accept the license again.

## Why This Happens

macOS requires acceptance of the Xcode license before allowing certain development operations, including Git commands that interact with the system's development tools.

## Security Note

Accepting the Xcode license is required for:
- Git operations
- Swift compilation
- iOS/macOS development
- Command Line Tools usage

The license is the standard Apple software license agreement.