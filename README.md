# Universal Clipboard Sync

Нативные клиенты для синхронизации буфера обмена между устройствами в локальной сети. Работает на **Windows** и **macOS** без облака — всё остаётся в вашей локальной сети (P2P).

**Версия:** 1.0.1

## Возможности

- **Синхронизация буфера обмена** между устройствами в локальной сети (P2P: mDNS-обнаружение + WebSocket)
- **История записей** с указанием устройства-источника и времени
- **Поиск** по истории (FTS5 или LIKE)
- **Закрепление** важных записей
- **Настройка лимита истории** (или безлимит)
- **Список устройств в сети** с адресами и быстрым подключением
- **Автоподключение** к устройствам в локальной сети через mDNS
- **Ручное подключение** (host:port) — fallback, если mDNS не работает
- **P2P синхронизация** без облака — всё остаётся в вашей локальной сети

## Платформы

| Платформа | Технологии | Статус |
|-----------|-----------|--------|
| **Windows** | C# / .NET 8 + WPF | ✅ Готово |
| **macOS** | Swift 5.9+ / SwiftUI | ✅ Готово |

Клиенты полностью совместимы по протоколу синхронизации — Windows-клиент обменивается данными с macOS-клиентом.

## Сборка

### Windows

**Требования:**
- Windows 10/11
- .NET 8.0 SDK

```powershell
cd windows-client
dotnet build ClipShare/ClipShare.csproj -c Release
```

Исполняемый файл: `windows-client/ClipShare/bin/Release/net8.0-windows/ClipShare.exe`

### macOS

**Требования:**
- macOS 13.0+
- Xcode 15+ или Swift 5.9+

```bash
cd macos-client
./scripts/build-app.sh
```

Создаст `ClipShare.app` и `ClipShare-1.0.dmg`.

Или вручную:
```bash
cd macos-client
swift build -c release
.build/release/ClipShareMac
```

## Архитектура

```
universal-clipboard-sync/
├── windows-client/               # Windows-клиент (C#/.NET 8 + WPF)
│   ├── ClipShare.sln
│   └── ClipShare/
│       ├── App.xaml(.cs)         # Точка входа WPF
│       ├── AppState.cs           # Глобальное состояние, координация
│       ├── MainWindow.xaml(.cs)  # Главное окно (поиск, история, устройства)
│       ├── SettingsWindow.xaml(.cs) # Диалог настроек
│       ├── Models/ClipEntry.cs   # ClipEntry, SyncMessage, PeerInfo
│       ├── Services/
│       │   ├── ClipboardMonitor.cs   # Монитор буфера (Windows Clipboard)
│       │   ├── ClipHistoryStore.cs   # SQLite хранилище истории
│       │   ├── SettingsStore.cs      # Настройки (реестр Windows)
│       │   └── SyncEngine.cs         # mDNS + WebSocket синхронизация
│       └── Converters/           # WPF-конвертеры
│
└── macos-client/                # macOS-клиент (Swift + SwiftUI)
    ├── Package.swift             # SPM конфигурация
    ├── Sources/ClipShareMac/
    │   ├── ClipShareMacApp.swift # Точка входа (@main), MenuBarExtra
    │   ├── AppState.swift        # Глобальное состояние, координация
    │   ├── Models.swift          # ClipEntry, SyncMessage, PeerInfo
    │   ├── SettingsStore.swift   # Настройки (UserDefaults)
    │   ├── ClipboardMonitor.swift # Монитор буфера (NSPasteboard)
    │   ├── ClipHistoryStore.swift # SQLite хранилище истории
    │   ├── SyncEngine.swift      # mDNS + WebSocket синхронизация
    │   ├── MainView.swift        # Главное окно (поиск, история)
    │   ├── SettingsView.swift    # Диалог настроек
    │   └── Utils.swift           # SHA-256, парсинг адресов
    ├── Tests/ClipShareMacTests/  # Unit-тесты
    └── scripts/build-app.sh      # Сборка .app + .dmg
```

## Протокол синхронизации

Общий для всех платформ:

- **mDNS**: сервис `_clipshare._tcp.local`
- **TXT-ключи**: `deviceId`, `deviceName`, `port`
- **WebSocket**: JSON-сообщения `hello`, `entry`, `historyRequest`, `historyResponse`
- **Дедупликация**: SHA-256 хеш контента

## Как это работает

1. **Мониторинг буфера** — приложение опрашивает системный буфер обмена каждые 500 мс
2. **Сохранение в историю** — все записи сохраняются в SQLite
3. **mDNS обнаружение** — устройства находят друг друга через `_clipshare._tcp.local`
4. **WebSocket синхронизация** — при обнаружении нового устройства устанавливается P2P соединение
5. **Дедупликация** — записи хешируются (SHA-256), дубликаты не сохраняются

## Настройки

- **Имя устройства** — как это устройство отображается другим
- **Адрес этого устройства** (host:port) — для ручного подключения с других устройств
- **Максимум записей в истории** — число записей (0 = безлимит)
- **Синхронизация включена** — вкл/выкл синхронизации
- **Автозапуск при входе в систему** (Windows)
- **Ручное подключение** (host:port) — fallback, если mDNS не работает

## Известные ограничения

1. **Только текст** — изображения не синхронизируются
2. **macOS 13+** — используется SwiftUI 4+
3. **Windows 10/11** — требуется .NET 8.0 Runtime

## Планы развития

- [x] Нативный macOS-клиент (Swift + SwiftUI) — v1.0
- [x] Нативный Windows-клиент (C#/.NET 8 + WPF) — v1.0
- [ ] Шифрование трафика между устройствами
- [ ] Экспорт/импорт истории
- [ ] Глобальные горячие клавиши для быстрого доступа
- [ ] OCR для изображений в буфере
- [ ] Linux-клиент

## Лицензия

MIT License — см. LICENSE файл

## Вклад

Приветствуется! Создавайте Issues и Pull Requests.