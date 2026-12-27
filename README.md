# Universal Clipboard Sync

Нативные клиенты для синхронизации буфера обмена между устройствами в локальной сети. Работает на **Windows** и **macOS** без облака — всё остаётся в вашей локальной сети (P2P).

**Версия:** 1.0.1

## Возможности

- **Синхронизация буфера обмена** между устройствами в локальной сети (P2P: UDP broadcast-обнаружение + TCP канал данных)
- **История записей** с указанием устройства-источника и времени
- **Поиск** по истории (FTS5 или LIKE)
- **Закрепление** важных записей
- **Настройка лимита истории** (или безлимит)
- **Список устройств в сети** с адресами и быстрым подключением
- **Автоподключение** к устройствам в локальной сети через UDP broadcast
- **Ручное подключение** (host:port) — fallback, если broadcast не работает
- **Настраиваемый порт соединения** (по умолчанию 8765, одинаковый на всех устройствах)
- **Синхронизация истории** (historyRequest/historyResponse)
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
│       │   └── SyncEngine.cs         # UDP broadcast + TCP синхронизация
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
    │   ├── SyncEngine.swift      # UDP broadcast + TCP синхронизация
    │   ├── MainView.swift        # Главное окно (поиск, история)
    │   ├── SettingsView.swift    # Диалог настроек
    │   └── Utils.swift           # SHA-256, парсинг адресов
    ├── Tests/ClipShareMacTests/  # Unit-тесты
    └── scripts/build-app.sh      # Сборка .app + .dmg
```

## Протокол синхронизации

Общий для всех платформ (полностью совместим Windows ↔ macOS):

- **UDP broadcast-обнаружение**: JSON-датаграммы `{"type":"discover"|"hello", deviceId, deviceName, port}`
  на порт 8765 (настраиваемый), интервал 5 секунд
- **TCP канал данных**: length-prefixed кадры (4 байта big-endian длина + UTF-8 JSON),
  сообщения `hello`, `entry`, `historyRequest`, `historyResponse`
- **Порт по умолчанию**: 8765 — все устройства в сети должны использовать один порт
- **Дедупликация**: SHA-256 хеш контента

### Настройка брандмауэра (Windows)

Чтобы другие устройства видели этот компьютер, разрешите входящие соединения:

```powershell
netsh advfirewall firewall add rule name="ClipShare TCP" dir=in action=allow protocol=TCP localport=8765
netsh advfirewall firewall add rule name="ClipShare UDP" dir=in action=allow protocol=UDP localport=8765
```

(замените 8765 на свой порт, если изменили настройку)

## Как это работает

1. **Мониторинг буфера** — приложение опрашивает системный буфер обмена каждые 500 мс
2. **Сохранение в историю** — все записи сохраняются в SQLite
3. **UDP broadcast-обнаружение** — устройства находят друг друга рассылкой discover-датаграмм на порт 8765
4. **TCP синхронизация** — при обнаружении нового устройства устанавливается P2P соединение (length-prefixed JSON)
5. **Дедупликация** — записи хешируются (SHA-256), дубликаты не сохраняются

## Настройки

- **Имя устройства** — как это устройство отображается другим
- **Порт соединения** — UDP/TCP порт (по умолчанию 8765), одинаковый на всех устройствах
- **Адрес этого устройства** (host:port) — для ручного подключения с других устройств
- **Максимум записей в истории** — число записей (0 = безлимит)
- **Синхронизация включена** — вкл/выкл синхронизации
- **Автозапуск при входе в систему** (Windows)
- **Ручное подключение** (host:port) — fallback, если broadcast не работает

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