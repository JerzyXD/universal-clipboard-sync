# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Нативный Windows-клиент** (C#/.NET 8 + WPF):
  - P2P-синхронизация буфера обмена в локальной сети (mDNS-обнаружение + WebSocket)
  - SQLite-хранилище истории с FTS5-полнотекстовым поиском (фолбэк на LIKE)
  - Дедупликация записей по SHA-256
  - Закрепление записей, настраиваемый лимит истории
  - Настройки в Windows Registry, автозапуск при входе в систему
  - Ручное подключение к пиру по `host:port` (fallback, если mDNS заблокирован)
  - Панель устройств в сети с адресами и быстрым подключением
  - Автоподключение к устройствам в локальной сети через mDNS
  - Отображение локального адреса (host:port) в настройках
- Раздельные CI workflow: `macos-client.yml` и `windows-client.yml`
  с paths-триггерами по каталогам соответствующих клиентов

### Fixed (Windows client)
- **SyncEngine**: исправлен парсер WebSocket-кадров (маскировка, фрагментация, RFC 6455)
- **App.xaml.cs**: исправлена привязка DataContext главного окна
- **SettingsStore**: корректное чтение bool-значений из реестра (string/int)
- **MainWindow**: добавлен индикатор количества записей в заголовке окна
- **SettingsWindow**: исправлена обработка Owner при открытии окна настроек

## [1.0.1] - 2026-12-23

### Added
- **Нативный Windows-клиент** (C#/.NET 8 + WPF) — первая версия
- Единый README.md с описанием обеих платформ

### Fixed (macOS client)
- **AddressParser**: поддержка IPv6-адресов (`[::1]:8080`)
- **ClipHistoryStore**: атомарная вставка (`INSERT OR IGNORE`) — устранена гонка при конкурентных записях
- **ClipboardMonitor**: синхронизированный доступ к буферу обмена (NSPasteboard)
- **AppState**: корректная очистка Combine-подписок (утечки памяти)
- **SyncEngine**: thread-safe доступ к словарям пиров и задач, очистка WebSocket-соединений при остановке
- **WebSocket**: поддержка фрагментированных сообщений (RFC 6455)

## [1.0.0] - 2026-12-22

### Added
- **Нативный macOS-клиент** (Swift + SwiftUI):
  - P2P-синхронизация буфера обмена (mDNS `_clipshare._tcp.local` + WebSocket)
  - SQLite-история с полнотекстовым поиском (FTS5)
  - Дедупликация по SHA-256, закреплённые записи, лимит истории
  - Menu-bar приложение
- **Протокол синхронизации**: JSON-сообщения `hello` / `entry` / `historyRequest` / `historyResponse`
- Сборка .app + .dmg (`macos-client/scripts/build-app.sh`)

[Unreleased]: https://github.com/JerzyXD/universal-clipboard-sync/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/JerzyXD/universal-clipboard-sync/releases/tag/v1.0.1