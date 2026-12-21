#!/usr/bin/env bash
set -euo pipefail

# Скрипт быстрой сборки и запуска для разработки

echo "🔨 Building Universal Clipboard Sync..."

# Проверить JDK
if ! command -v java &> /dev/null; then
    echo "❌ Java not found. Please install JDK 17+"
    exit 1
fi

JAVA_VERSION=$(java -version 2>&1 | head -n 1 | cut -d'"' -f2 | cut -d'.' -f1)
if [ "$JAVA_VERSION" -lt 17 ]; then
    echo "❌ Java 17+ required. Found: $JAVA_VERSION"
    exit 1
fi

# Собрать проект
./gradlew clean build -x test

echo "✅ Build complete!"
echo ""
echo "📦 Artifacts:"
echo "   - composeApp/build/compose/binaries/main/"
echo ""
echo "🚀 To run:"
echo "   ./gradlew composeApp:run"