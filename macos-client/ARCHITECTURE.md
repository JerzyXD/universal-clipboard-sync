# macOS Client — Нативное Swift-приложение

Нативный клиент для синхронизации буфера обмена между macOS и другими устройствами.

## Архитектура

- **Язык**: Swift 5.9+ (максимально нативный для macOS)
- **UI**: SwiftUI (современный, декларативный)
- **Сеть**: BSD-сокеты (POSIX): UDP broadcast-обнаружение + TCP канал данных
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
| `SyncEngine.swift` | UDP broadcast + TCP синхронизация |
| `MainView.swift` | Главное окно (поиск, история) |
| `SettingsView.swift` | Диалог настроек |
| `Utils.swift` | SHA-256, парсинг адресов |

## Протокол синхронизации

Полностью совместим с Windows-клиентом (один и тот же протокол на обеих платформах):

- **UDP broadcast-обнаружение**: JSON-датаграммы `{"type":"discover"|"hello", deviceId, deviceName, port}`
  рассылаются на 255.255.255.255:PORT каждые 5 секунд
- **TCP канал данных**: length-prefixed кадры (4 байта big-endian длина + UTF-8 JSON),
  сообщения `hello`, `entry`, `historyRequest`, `historyResponse`
- **Порт**: настраиваемый, по умолчанию **8765** (одинаковый на всех устройствах)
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

## Особенности реализации

### 1. Монитор буфера обмена
- Опрос `NSPasteboard.changeCount` каждые 500 мс
- Дедупликация через SHA-256
- Подавление эха при копировании из истории

### 2. UDP broadcast-обнаружение
- Периодические discover-датаграммы на broadcast-адреса подсети (255.255.255.255 + directed broadcast)
- Unicast hello-ответы обнаруженным пирам
- Пир считается живым, пока получает от него датаграммы (таймаут 30 с)

### 3. TCP канал данных
- `TcpListener`/listen-сокет на настраиваемом порту (по умолчанию 8765)
- Length-prefixed кадры: 4 байта big-endian длина + UTF-8 JSON
- Без WebSocket: меньше кода, нет handshake-оверхеда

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

1. **Только текст** — изображения не синхронизируются (как и в JVM-версии)
2. **macOS 13+** — используется SwiftUI 4+, недоступен на более старых версиях

## Сравнение с JVM-версией

| Аспект | JVM (Kotlin) | macOS (Swift) |
|--------|--------------|---------------|
| Размер бинарника | ~50 МБ (JRE) | ~2 МБ |
| Запуск | ~1-2 сек | ~0.1 сек |
| Потребление RAM | ~200 МБ | ~50 МБ |
| Интеграция с macOS | Через AWT | Нативная (NSPasteboard) |
| Обнаружение | JmDNS (mDNS) | UDP broadcast (BSD-сокеты) |
| Канал данных | WebSocket (Ktor) | TCP length-prefixed (BSD-сокеты) |
| UI | Compose Multiplatform | SwiftUI |

## Лицензия

MIT License
