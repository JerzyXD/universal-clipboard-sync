#!/bin/bash
# Сборка macOS .dmg в обход проблемы com.apple.FinderInfo xattr.
#
# В некоторых окружениях (когда каталог проекта управляется file-провайдером
# синхронизации) macOS добавляет xattr com.apple.FinderInfo к файлам сборки,
# из-за чего codesign внутри jpackage падает с ошибкой
# "resource fork, Finder information, or similar detritus not allowed".
#
# Решение: сборка во временном каталоге вне зоны действия file-провайдера.
# Готовый .dmg копируется в dist/ проекта.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 21 2>/dev/null || echo "$JAVA_HOME")}"

echo "==> Сборка .dmg во временном каталоге: $BUILD_DIR"
./gradlew :composeApp:packageDmg \
    -p "$PROJECT_DIR" \
    --project-cache-dir "$BUILD_DIR/cache" \
    -Dorg.gradle.project.buildDir="$BUILD_DIR/build"

# Найти и скопировать .dmg
DMG=$(find "$BUILD_DIR/build" -name "*.dmg" -print -quit)
if [ -z "$DMG" ]; then
    echo "ERROR: .dmg не найден после сборки" >&2
    exit 1
fi

mkdir -p "$PROJECT_DIR/dist"
cp "$DMG" "$PROJECT_DIR/dist/"
echo "==> Готово: dist/$(basename "$DMG")"
ls -lh "$PROJECT_DIR/dist/$(basename "$DMG")"