#!/usr/bin/env bash
set -euo pipefail

# Скрипт инициализации проекта для новых разработчиков

echo "🚀 Universal Clipboard Sync - Development Setup"
echo "================================================"
echo ""

# Проверить JDK
if ! command -v java &> /dev/null; then
    echo "❌ Java not found. Please install JDK 17+"
    echo ""
    echo "Installation instructions:"
    echo "  macOS:   brew install openjdk@21"
    echo "  Windows: Download from https://adoptium.net/"
    echo "  Linux:   sudo apt install openjdk-21-jdk"
    exit 1
fi

JAVA_VERSION=$(java -version 2>&1 | head -n 1 | cut -d'"' -f2 | cut -d'.' -f1)
if [ "$JAVA_VERSION" -lt 17 ]; then
    echo "❌ Java 17+ required. Found: $JAVA_VERSION"
    exit 1
fi

echo "✅ Java version: $JAVA_VERSION"
echo ""

# Проверить Git
if ! command -v git &> /dev/null; then
    echo "❌ Git not found. Please install Git"
    exit 1
fi

echo "✅ Git found"
echo ""

# Инициализировать проект
echo "📦 Initializing project..."
./gradlew build -x test

echo ""
echo "✅ Setup complete!"
echo ""
echo "Next steps:"
echo "  1. Run the app:     ./gradlew composeApp:run"
echo "  2. Read the docs:    cat README.md"
echo "  3. View architecture: cat ARCHITECTURE.md"
echo ""