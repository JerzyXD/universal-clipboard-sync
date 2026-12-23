#!/bin/bash
# Скрипт создания релиза для GitHub

set -euo pipefail

VERSION="1.0.1"
RELEASE_DIR="release"
ARCHIVE_NAME="ClipShare-${VERSION}-macos.zip"

cd "$(dirname "$0")/.."

echo "📦 Creating release archive..."

# 1. Создать zip архив
cd "$RELEASE_DIR"
zip -r "../${ARCHIVE_NAME}" ClipShare.app ClipShare-1.0.1.dmg README.md RELEASE_NOTES.md index.md README_MAIN.md
cd ..

echo "✅ Created: ${ARCHIVE_NAME}"

# 2. Проверить размер
ls -lh "${ARCHIVE_NAME}"

# 3. Инструкции для GitHub Release
cat << EOF

🚀 다음 단계 (Next steps):

1. Create GitHub release:
   gh release create v${VERSION} \\
     --title "ClipShare v${VERSION}" \\
     --notes-file ${RELEASE_DIR}/RELEASE_NOTES.md \\
     ${ARCHIVE_NAME}

2. Or manually upload to GitHub:
   - Go to: https://github.com/JerzyXD/windows-mac-buffer/releases/new
   - Tag: v${VERSION}
   - Title: ClipShare v${VERSION}
   - Description: Copy from ${RELEASE_DIR}/RELEASE_NOTES.md
   - Attach: ${ARCHIVE_NAME}

3. Verify release:
   - Download and test on clean macOS system
   - Check code signature: codesign -dv ClipShare.app

📋 Release checklist:
   [✓] macOS app bundle signed (ad-hoc)
   [✓] DMG created
   [✓] Documentation complete
   [ ] Test on clean macOS system
   [ ] Upload to GitHub Releases
   [ ] Announce release

EOF

echo "✅ Release preparation complete!"
echo "📁 Archive: ${ARCHIVE_NAME}"