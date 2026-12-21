#!/usr/bin/env bash
set -euo pipefail

# Скрипт для очистки проекта

echo "🧹 Cleaning Universal Clipboard Sync project..."
echo ""

# Остановить Gradle daemon
./gradlew --stop 2>/dev/null || true

# Очистить build директории
./gradlew clean

# Удалить .gradle кэш (опционально)
if [ "${1:-}" == "--full" ]; then
    echo "Removing Gradle cache..."
    rm -rf ~/.gradle/caches/
    rm -rf .gradle/
fi

echo ""
echo "✅ Clean complete!"
echo ""
echo "To rebuild: ./gradlew build"
echo "To full clean: ./scripts/clean.sh --full"