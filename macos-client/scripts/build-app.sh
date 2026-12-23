#!/bin/bash
# Сборка macOS .app bundle из Swift Package
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="ClipShare"
BUNDLE_ID="com.clipshare.mac"
VERSION="1.0.1"

echo "🔨 Building $APP_NAME v$VERSION..."

# 1. Сборка release-бинарника
swift build -c release

BIN_PATH=".build/release/ClipShareMac"
APP_BUNDLE="$APP_NAME.app"

# 2. Создание структуры .app
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# 3. Копирование бинарника
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# 4. Info.plist
cat > "$APP_BUNDLE/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>Universal Clipboard Sync</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSSupportsAutomaticTermination</key>
    <true/>
    <key>NSSupportsSuddenTermination</key>
    <true/>
</dict>
</plist>
EOF

# 5. Подпись (ad-hoc, для локального использования)
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

# 6. Создание DMG (опционально)
if command -v hdiutil &> /dev/null; then
    echo "📦 Creating DMG..."
    DMG_NAME="$APP_NAME-$VERSION.dmg"
    hdiutil create -volname "$APP_NAME" -srcfolder "$APP_BUNDLE" -ov -format UDZO "$DMG_NAME"
    echo "✅ Created: $DMG_NAME"
fi

echo "✅ Build complete: $APP_BUNDLE"
echo "🚀 Run: open $APP_BUNDLE"
