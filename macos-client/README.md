# ClipShare macOS Client

Нативный macOS-клиент для синхронизации буфера обмена, написанный на **Swift + SwiftUI**.

**Версия:** 1.0

## Возможности

- ✅ **Синхронизация буфера обмена** между Mac и Windows через локальную сеть
- ✅ **P2P обнаружение** устройств через mDNS (Bonjour)
- ✅ **WebSocket синхронизация** в реальном времени
- ✅ **История записей** с SQLite хранением
- ✅ **Полнотекстовый поиск** (FTS5)
- ✅ **Закрепление** важных записей
- ✅ **Меню-бар** для быстрого доступа
- ✅ **Ручное подключение** по IP:порт (fallback)

## Технологии

- **Swift 5.9+** — нативная производительность
- **SwiftUI** — современный UI
- **Network.framework** — mDNS + WebSocket без внешних зависимостей
- **SQLite3** — локальное хранение истории
- **CryptoKit** — SHA-256 для дедупликации

## Архитектура

```
macos-client/
├── Package.swift                 # SPM конфигурация
├── Sources/ClipShareMac/
│   ├── ClipShareMacApp.swift     # Точка входа (@main)
│   ├── AppState.swift            # Глобальное состояние
│   ├── Models.swift              # ClipEntry, SyncMessage, PeerInfo
│   ├── SettingsStore.swift       # Настройки (UserDefaults)
│   ├── ClipboardMonitor.swift    # Монитор буфера (NSPasteboard)
│   ├── ClipHistoryStore.swift    # SQLite хранилище
│   ├── SyncEngine.swift          # mDNS + WebSocket синхронизация
│   ├── MainView.swift            # Главное окно
│   ├── SettingsView.swift        # Диалог настроек
│   └── Utils.swift              # SHA-256, парсинг адресов
├── Tests/ClipShareMacTests/     # Unit-тесты
└── scripts/build-app.sh          # Сборка .app + .dmg
```

## Протокол синхронизации

Полностью совместим с JVM-версией (Kotlin Compose Multiplatform):

- **mDNS**: сервис `_clipshare._tcp.local`
- **TXT-ключи**: `deviceId`, `deviceName`, `port`
- **WebSocket**: JSON-сообщения `hello`, `entry`, `historyRequest`, `historyResponse`

## Сборка

### Требования

- macOS 13.0+
- Xcode 15+ или Swift 5.9+

### Быстрая сборка

```bash
cd macos-client
./scripts/build-app.sh
```

Создаст:
- `ClipShare.app` — готовое приложение
- `ClipShare-1.0.0.dmg` — установщик (опционально)

### Ручная сборка

```bash
cd macos-client
swift build -c release
.build/release/ClipShareMac
```

### Тесты

```bash
swift test
```

## Использование

1. Запустите приложение на Mac и Windows
2. Устройства автоматически найдут друг друга через mDNS
3. Копируйте текст — он синхронизируется в реальном времени
4. Используйте поиск для быстрого доступа к истории
5. Закрепляйте важные записи (звёздочка)

## Настройки

- **Имя устройства** — как это устройство отображается другим
- **Максимум записей в истории** — 0 = безлимит
- **Синхронизация включена** — вкл/выкл синхронизации
- **Ручное подключение** — host:port (fallback, если mDNS не работает)

## Совместимость

| Платформа | Статус |
|-----------|--------|
| macOS 13+ | ✅ Полная поддержка |
| Windows   | ✅ Через JVM-версию |
| Linux     | 🚧 В планах |

## Лицензия

MIT License — см. LICENSE файл
