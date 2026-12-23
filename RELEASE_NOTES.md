# Universal Clipboard Sync

Синхронизация буфера обмена между устройствами в локальной сети (P2P, без облака).

## Клиенты

| Клиент | Стек | Каталог | Статус |
|--------|------|---------|--------|
| macOS | Swift + SwiftUI | `macos-client/` | v1.0.1 (релиз) |
| Windows | C#/.NET 8 + WPF | `windows-client/` | в разработке |

Оба клиента используют идентичный протокол синхронизации и обмениваются записями напрямую:
- **mDNS**: сервис `_clipshare._tcp.local`, TXT-ключи `deviceId`/`deviceName`/`port`
- **WebSocket**: JSON-сообщения `hello` / `entry` / `historyRequest` / `historyResponse`
- **Дедупликация**: SHA-256 хеш контента

## Windows-клиент

### Требования
- Windows 10/11
- .NET 8 Desktop Runtime — [скачать](https://dotnet.microsoft.com/download/dotnet/8.0)

### Запуск
1. Скачайте артефакт `windows-artifacts` из [GitHub Actions](../../actions)
2. Распакуйте и запустите `ClipShare.exe`

### Сборка из исходников
```powershell
git clone https://github.com/JerzyXD/universal-clipboard-sync.git
cd universal-clipboard-sync/windows-client
dotnet run --project ClipShare
```

## Возможности

- **Синхронизация буфера обмена** между устройствами в локальной сети
- **История записей** с указанием устройства-источника и времени
- **Полнотекстовый поиск** по истории (FTS5)
- **Закрепление** важных записей
- **Настраиваемый лимит истории** (или безлимит)

## Известные ограничения

- Пока поддерживается только текст (изображения — в планах)
- mDNS-обнаружение может не работать при VPN, перехватывающем multicast
  (224.0.0.251) — в этом случае используйте ручное подключение по `host:port`

## Планы развития

- [x] Нативный macOS-клиент (Swift + SwiftUI) — v1.0.1
- [x] Нативный Windows-клиент (C#/.NET 8 + WPF)
- [ ] Шифрование трафика между устройствами
- [ ] Поддержка изображений в буфере
- [ ] Экспорт/импорт истории

## Лицензия

MIT License
