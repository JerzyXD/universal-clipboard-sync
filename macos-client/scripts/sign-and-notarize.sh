#!/bin/bash
# Подпись Developer ID + нотаризация macOS .app / .dmg.
#
# Используется в GitHub Actions. Требует секретов репозитория:
#   MACOS_CERTIFICATE_P12      — base64 Developer ID Application证书 (.p12)
#   MACOS_CERTIFICATE_PASSWORD — пароль от .p12
#   MACOS_NOTARIZE_APPLE_ID    — Apple ID (email) для нотаризации
#   MACOS_NOTARIZE_APP_PASSWORD— app-specific password (не пароль Apple ID!)
#   MACOS_TEAM_ID             — 10-символьный Team ID (необязательно,
#                                извлекается из сертификата, если не задан)
#
# Если секреты не заданы — скрипт gracefully откатывается на ad-hoc подпись
# (локальное использование, без Gatekeeper-предупреждений на других Mac).
set -euo pipefail

cd "$(dirname "$0")/.."

APP_BUNDLE="ClipShare.app"
VERSION="1.0.1"
DMG_NAME="ClipShare-$VERSION.dmg"
KEYCHAIN="$RUNNER_TEMP/signing.keychain-db"
KEYCHAIN_PASSWORD="$(openssl rand -hex 16)"

# Определяем, есть ли сертификаты для полноценной подписи
HAS_CERT=${MACOS_CERTIFICATE_P12:+yes}

if [ -z "$HAS_CERT" ]; then
    echo "⚠️  Секреты подписи не заданы — использую ad-hoc подпись."
    echo "   Для подписанных сборок добавьте секреты в настройки репозитория."
    codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true
    exit 0
fi

echo "🔐 Импортирую Developer ID сертификат..."

# 1. декодируем .p12 из base64
echo "$MACOS_CERTIFICATE_P12" | base64 --decode > "$RUNNER_TEMP/certificate.p12"

# 2. создаём временный keychain
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$RUNNER_TEMP/certificate.p12" -k "$KEYCHAIN" -P "$MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/xcrun
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
security default-keychain -s "$KEYCHAIN"

# 3. определяем identity сертификата
IDENTITY=$(security find-identity -v -p codesigning "$KEYCHAIN" | grep "Developer ID Application" | head -1 | awk -d'"' '{print $2}')
if [ -z "$IDENTITY" ]; then
    echo "❌ Developer ID Application сертификат не найден в keychain"
    security delete-keychain "$KEYCHAIN"
    exit 1
fi
echo "✅ Identity: $IDENTITY"

# 4. подписываем .app с hardened runtime + timestamp
echo "✍️  Подписываю $APP_BUNDLE (Developer ID + hardened runtime)..."
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP_BUNDLE"

# 5. проверяем подпись
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
echo "✅ Подпись проверена"

# 6. подписываем DMG (если он уже создан build-app.sh)
if [ -f "$DMG_NAME" ]; then
    echo "✍️  Подписываю $DMG_NAME..."
    codesign --force --timestamp --sign "$IDENTITY" "$DMG_NAME"
fi

# 7. нотаризация
if [ -n "${MACOS_NOTARIZE_APPLE_ID:-}" ] && [ -n "${MACOS_NOTARIZE_APP_PASSWORD:-}" ]; then
    echo "🚀 Загружаю на нотаризацию..."

    # архивируем .app для нотаризации
    ditto -c -k --keepParent "$APP_BUNDLE" "$RUNNER_TEMP/$APP_BUNDLE.zip"

    xcrun notarytool submit "$RUNNER_TEMP/$APP_BUNDLE.zip" \
        --apple-id "$MACOS_NOTARIZE_APPLE_ID" \
        --password "$MACOS_NOTARIZE_APP_PASSWORD" \
        --wait --timeout 1800

    echo "📌 Стаплю ticket на .app..."
    xcrun stapler staple "$APP_BUNDLE"

    if [ -f "$DMG_NAME" ]; then
        echo "📌 Стаплю ticket на DMG..."
        xcrun stapler staple "$DMG_NAME"
    fi

    echo "✅ Нотаризация завершена"
else
    echo "⚠️  Секреты нотаризации не заданы — пропускаю (подписано, но не нотаризовано)"
fi

# 8. чистка keychain
security delete-keychain "$KEYCHAIN"
rm -f "$RUNNER_TEMP/certificate.p12" "$RUNNER_TEMP/$APP_BUNDLE.zip"

echo "✅ Подпись и нотаризация завершены"
