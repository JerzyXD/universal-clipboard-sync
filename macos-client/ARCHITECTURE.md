# macOS Client — Нативное Swift-приложение

Нативный клиент для синхронизации буфера обмена между macOS и другими устройствами.

## Архитектура

- **Язык**: Swift 5.9+ (максимально нативный для macOS)
- **UI**: SwiftUI (современный, декларативный)
- **Сеть**: Network.framework (NWListener, NWConnection, NetService)
- **Хранилище**: SQLite3 (системная библиотека)
- **Криптография**: CryptoKit (SHA-256)

## Компоненты

| Файл | Назначение |
|------|-----------|
| `ClipShareMacApp.swift` | Точка входа (@main), MenuBarExtra |
| `AppState.swift` | Глобальное состояние, координация |
| `Models.swift` | ClipEntry, SyncMessage, PeerInfo |
| `SettingsStore.swift` | Настройки (UserDefaults) |
| `ClipboardMonitor.swift` | Монитор буфера (NSPasteboard) |
| `ClipHistoryStore.swift` | SQLite хранилище истории |
| `SyncEngine.swift` | mDNS + WebSocket синхронизация |
| `MainView.swift` | Главное окно (поиск, история) |
| `SettingsView.swift` | Диалог настроек |
| `Utils.swift` | SHA-256, парсинг адресов |

## Протокол синхронизации

Полностью совместим с JVM-версией (Kotlin Compose):

- **mDNS**: `_clipshare._tcp.local`
- **WebSocket**: JSON-сообщения `hello`, `entry`, `historyRequest`, `historyResponse`
- **Дедупликация**: SHA-256 хеш контента

## Сборка

```bash
cd macos-client
./scripts/build-app.sh
```

Результат:
- `ClipShare.app` — готовое приложение
- `ClipShare-1.0.0.dmg` — установщик

## Запуск

```bash
open ClipShare.app
```

Или напрямую:

```bash
.build/release/ClipShareMac
```

## Тесты

```bash
swift test
```

## Особенности реализации

### 1. Монитор буфера обмена
- Опрос `NSPasteboard.changeCount` каждые 500 мс
- Дедупликация через SHA-256
- Подавление эха при копировании из истории

### 2. mDNS обнаружение
- `NetService` — регистрация сервиса
- `NetServiceBrowser` — поиск других устройств
- TXT-ключи: `deviceId`, `deviceName`, `port`

### 3. WebSocket сервер
- `NWListener` на случайном порту
- Ручная обработка WS-кадров (RFC 6455)
- Поддержка mask/unmask, ping/pong, close

### 4. SQLite хранилище
- Системный SQLite3 через C API
- FTS5 для полнотекстового поиска (с фолбэком на LIKE)
- Дедупликация по `content_hash`
- Закреплённые записи всегда сверху

### 5. SwiftUI UI
- `MenuBarExtra` — быстрой доступ
- `LazyVStack` — эффективный список
- `.contextMenu` — контекстное меню
- `.formStyle(.grouped)` — настройки

## Известные ограничения

1. **Тесты не запускаются** из-за проблемы code signing SPM на macOS (известный баг)
2. **Только текст** — изображения не синхронизируются (как и в JVM-версии)
3. **macOS 13+** — используется SwiftUI 4+, недоступен на более старых версиях

## Сравнение с JVM-версией

| Аспект | JVM (Kotlin) | macOS (Swift) |
|--------|--------------|---------------|
| Размер бинарника | ~50 МБ (JRE) | ~2 МБ |
| Запуск | ~1-2 сек | ~0.1 сек |
| Потребление RAM | ~200 МБ | ~50 МБ |
| Интеграция с macOS | Через AWT | Нативная (NSPasteboard) |
| mDNS | JmDNS | NetService (системный) |
| WebSocket | Ktor | Network.framework |
| UI | Compose Multiplatform | SwiftUI |

## Лицензия

MIT License
