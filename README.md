# Universal Clipboard Sync

Кроссплатформенное приложение для синхронизации буфера обмена между Windows и macOS устройствами через локальную сеть.

## Возможности

- **Синхронизация буфера обмена** между всеми устройствами в локальной сети (P2P: mDNS-обнаружение + WebSocket)
- **История записей** с указанием устройства-источника и времени
- **Поиск и теги** для быстрого доступа к часто используемым записям
- **Закрепление** важных записей
- **Настройка лимита истории** (или безлимит)
- **P2P синхронизация** без облака — всё остаётся в вашей локальной сети

## Технологии

- **Kotlin Multiplatform** — общая логика для всех платформ
- **Compose Multiplatform** — единый UI для Desktop (Windows + macOS)
- **SQLDelight** — локальная база данных SQLite для истории
- **Ktor WebSocket** — P2P синхронизация между устройствами
- **JmDNS** — обнаружение устройств в локальной сети

## Сборка

### Требования

- JDK 17+ (OpenJDK recommended)
- Gradle 8.5+

### Сборка для Desktop

```bash
# Windows .msi / .exe (только на Windows)
./gradlew composeApp:packageMsi
./gradlew composeApp:packageExe

# macOS .dmg
./gradlew composeApp:packageDmg
# или через скрипт (обходит проблему xattr в.managed-каталогах):
./scripts/build-dmg.sh

# Запуск в режиме разработки
./gradlew composeApp:run
```

### Нативные установщики

| Платформа | Формат | Команда | Примечание |
|-----------|--------|---------|------------|
| macOS | `.dmg` | `./gradlew composeApp:packageDmg` | требует JDK 17+ |
| Windows | `.msi` | `./gradlew composeApp:packageMsi` | только на Windows |
| Windows | `.exe` | `./gradlew composeApp:packageExe` | только на Windows |

Установщики собираются через `jpackage` (настройка `nativeDistributions` в
`composeApp/build.gradle.kts`). CI (GitHub Actions) собирает все форматы
нативно на соответствующих раннерах.

## Архитектура

```
universal-clipboard-sync/
├── shared/                 # Общая логика (KMP)
│   ├── commonMain/         # Модель данных, настройки, интерфейс синхронизации
│   ├── jvmMain/            # JVM реализация (clipboard, sync, storage)
│   └── sqldelight/         # Схема БД
├── composeApp/             # UI (Compose Desktop)
│   └── jvmMain/            # MainScreen, SettingsDialog
└── gradle/                 # Version catalog
```

## Как это работает

1. **Мониторинг буфера** — JVM приложение опрашивает системный буфер обмена (AWT Toolkit)
2. **Сохранение в историю** — все записи сохраняются в SQLite через SQLDelight
3. **mDNS обнаружение** — устройства находят друг друга через `_clipshare._tcp.local`
4. **WebSocket синхронизация** — при обнаружении нового устройства устанавливается P2P соединение
5. **Дедупликация** — записи хешируются (SHA-256), дубликаты не сохраняются

## Настройки

- **Max history entries** — максимальное количество записей (0 = безлимит)
- **Device name** — имя устройства, отображаемое другим устройствам
- **Enable sync** — включить/выключить синхронизацию

## Планы развития

- [x] P2P синхронизация между устройствами (mDNS + WebSocket) — реализовано
- [x] Нативные установщики (.msi, .dmg) — настроено, собирается через CI
- [ ] Шифрование трафика между устройствами
- [ ] Экспорт/импорт истории
- [ ] Глобальные горячие клавиши для быстрого доступа
- [ ] OCR для изображений в буфере

## Лицензия

MIT License — см. LICENSE файл

## Вклад

Приветствуется! Создавайте Issues и Pull Requests.
