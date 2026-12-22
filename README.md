# Universal Clipboard Sync

Кроссплатформенное приложение для синхронизации буфера обмена между Windows и macOS устройствами через локальную сеть.

## Возможности

- **Синхронизация буфера обмена** между всеми устройствами в локальной сети (P2P: mDNS-обнаружение + WebSocket)
- **История записей** с указанием устройства-источника и времени
- **Поиск и теги** для быстрого доступа к часто используемым записям
- **Закрепление** важных записей
- **Настройка лимита истории** (или безлимит через чек-бокс)
- **P2P синхронизация** без облака — всё остаётся в вашей локальной сети
- **Два нативных клиента**: Kotlin/Compose (кроссплатформенный) и Swift/SwiftUI (только macOS, максимальная производительность)

## Клиенты

### 1. Kotlin Compose Multiplatform (кроссплатформенный)

- **Платформы**: Windows, macOS, Linux
- **Технологии**: Kotlin Multiplatform, Compose Multiplatform, SQLDelight, Ktor WebSocket, JmDNS
- **Размер**: ~50 МБ (включает JRE)
- **Запуск**: ~1-2 сек
- **RAM**: ~200 МБ

### 2. Swift SwiftUI (только macOS, v1.0)

- **Платформы**: macOS 13.0+
- **Технологии**: Swift 5.9+, SwiftUI, Network.framework, CryptoKit, SQLite3
- **Размер**: ~2 МБ (нативный бинарник)
- **Запуск**: ~0.1 сек
- **RAM**: ~30 МБ
- **Особенности**: только системные фреймворки, без внешних зависимостей

## Технологии

### Kotlin-версия
- **Kotlin Multiplatform** — общая логика для всех платформ
- **Compose Multiplatform** — единый UI для Desktop (Windows + macOS)
- **SQLDelight** — локальная база данных SQLite для истории
- **Ktor WebSocket** — P2P синхронизация между устройствами
- **JmDNS** — обнаружение устройств в локальной сети

### Swift-версия (macOS)
- **Swift 5.9+** — нативная производительность
- **SwiftUI** — современный декларативный UI
- **Network.framework** — mDNS + WebSocket без внешних зависимостей
- **SQLite3** — системная библиотека для хранения истории
- **CryptoKit** — SHA-256 для дедупликации

## Сборка

### Требования

**Kotlin-версия:**
- JDK 17+ (OpenJDK recommended)
- Gradle 8.5+

**Swift-версия (macOS):**
- macOS 13.0+
- Xcode 15+ или Swift 5.9+

### Сборка Kotlin-версии

```bash
# Windows .msi / .exe (только на Windows)
./gradlew composeApp:packageMsi
./gradlew composeApp:packageExe

# macOS .dmg (JVM-версия)
./gradlew composeApp:packageDmg
# или через скрипт (обходит проблему xattr в.managed-каталогах):
./scripts/build-dmg.sh

# Запуск в режиме разработки
./gradlew composeApp:run
```

### Сборка Swift-версии (macOS)

```bash
cd macos-client
./scripts/build-app.sh
```

Создаст:
- `ClipShare.app` — готовое приложение
- `ClipShare-1.0.dmg` — установщик

Или вручную:
```bash
cd macos-client
swift build -c release
.build/release/ClipShareMac
```

### Нативные установщики

| Платформа | Формат | Команда | Примечание |
|-----------|--------|---------|------------|
| macOS (Swift) | `.dmg` | `cd macos-client && ./scripts/build-app.sh` | v1.0, ~2 МБ |
| macOS (JVM) | `.dmg` | `./gradlew composeApp:packageDmg` | требует JDK 17+, ~50 МБ |
| Windows | `.msi` | `./gradlew composeApp:packageMsi` | только на Windows |
| Windows | `.exe` | `./gradlew composeApp:packageExe` | только на Windows |

Установщики JVM-версии собираются через `jpackage` (настройка `nativeDistributions` в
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
├── macos-client/           # Нативный macOS-клиент (Swift)
│   ├── Sources/ClipShareMac/
│   │   ├── ClipShareMacApp.swift    # Точка входа (@main)
│   │   ├── AppState.swift            # Глобальное состояние
│   │   ├── Models.swift              # ClipEntry, SyncMessage, PeerInfo
│   │   ├── SettingsStore.swift        # Настройки (UserDefaults)
│   │   ├── ClipboardMonitor.swift     # Монитор буфера (NSPasteboard)
│   │   ├── ClipHistoryStore.swift     # SQLite хранилище
│   │   ├── SyncEngine.swift           # mDNS + WebSocket синхронизация
│   │   ├── MainView.swift             # Главное окно
│   │   ├── SettingsView.swift          # Диалог настроек
│   │   └── Utils.swift                # SHA-256, парсинг адресов
│   ├── Tests/ClipShareMacTests/
│   └── scripts/build-app.sh
└── gradle/                 # Version catalog
```

## Протокол синхронизации

Полностью совместим между Kotlin и Swift версиями:

- **mDNS**: сервис `_clipshare._tcp.local`
- **TXT-ключи**: `deviceId`, `deviceName`, `port`
- **WebSocket**: JSON-сообщения `hello`, `entry`, `historyRequest`, `historyResponse`
- **Дедупликация**: SHA-256 хеш контента

## Как это работает

1. **Мониторинг буфера** — приложение опрашивает системный буфер обмена (AWT Toolkit в JVM, NSPasteboard в Swift)
2. **Сохранение в историю** — все записи сохраняются в SQLite (SQLDelight в JVM, системный SQLite3 в Swift)
3. **mDNS обнаружение** — устройства находят друг друга через `_clipshare._tcp.local`
4. **WebSocket синхронизация** — при обнаружении нового устройства устанавливается P2P соединение
5. **Дедупликация** — записи хешируются (SHA-256), дубликаты не сохраняются

## Настройки

- **Max history entries** — максимальное количество записей (0 = безлимит)
- **Без лимита записей** (чек-бокс, только Swift-версия) — блокирует поле ввода, но не меняет значение
- **Device name** — имя устройства, отображаемое другим устройствам
- **Enable sync** — включить/выключить синхронизацию
- **Ручное подключение** (host:port) — fallback, если mDNS не работает

## Планы развития

- [x] P2P синхронизация между устройствами (mDNS + WebSocket) — реализовано
- [x] Нативные установщики (.msi, .dmg) — настроено, собирается через CI
- [x] Нативный macOS-клиент (Swift + SwiftUI) — v1.0
- [ ] Шифрование трафика между устройствами
- [ ] Экспорт/импорт истории
- [ ] Глобальные горячие клавиши для быстрого доступа
- [ ] OCR для изображений в буфере
- [ ] Linux-клиент (Swift или Kotlin Native)

## Сравнение версий

| Аспект | Kotlin/Compose | Swift/SwiftUI |
|--------|----------------|---------------|
| Платформы | Windows, macOS, Linux | Только macOS 13+ |
| Размер бинарника | ~50 МБ (JRE) | ~2 МБ |
| Запуск | ~1-2 сек | ~0.1 сек |
| RAM | ~200 МБ | ~30 МБ |
| mDNS | JmDNS | NetService (системный) |
| WebSocket | Ktor | Network.framework |
| UI | Compose Multiplatform | SwiftUI |
| Зависимости | Внешние библиотеки | Только системные фреймворки |

## Лицензия

MIT License — см. LICENSE файл

## Вклад

Приветствуется! Создавайте Issues и Pull Requests.
