# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-22

### Added
- **P2P синхронизация между устройствами** (mDNS-обнаружение + WebSocket транспорт) — полностью реализована:
  - `JvmLocalNetworkSync`: регистрация/обнаружение сервисов `_clipshare._tcp.local`, WebSocket сервер (Ktor CIO) и клиенты с автопереподключением
  - Дедупликация записей по contentHash (SQLite + FTS5)
  - Полнотекстовый поиск истории (FTS5) с санитизацией запросов
  - Ручное подключение к пиру по `host:port` (fallback когда mDNS заблокирован VPN)
  - Интеграционные тесты: WebSocket-синхронизация между двумя инстансами, хранилище (дедупликация, поиск, лимиты)
- **Нативные установщики**: .dmg (macOS), .msi/.exe (Windows) через jpackage (`nativeDistributions`)
- Скрипт `scripts/build-dmg.sh` — обход проблемы xattr `com.apple.FinderInfo` в управляемых каталогах

### Changed
- `Main.kt`: полная проводка AppContext (БД + синхронизация + буфер обмена + UI)
- `MainScreen.kt`: индикатор пиров в топбаре, поиск через FTS5
- `ClipHistoryStore`: дедупликация при добавлении, рабочие FTS-поиск и безлимитная история

### Removed
- `LocalNetworkSync.kt` — мёртвая заглушка с TODO (заменена на `JvmLocalNetworkSync`)

### Fixed
- `ClipHistoryStore.pin`: перепутанные аргументы `updatePinned(pinned, id)`
- Дедупликация: одинаковые записи больше не сохраняются дважды

## [Unreleased]

### Added
- Initial project structure with Kotlin Multiplatform setup
- Compose Desktop UI with history list and settings dialog
- SQLDelight database schema for clip history storage
- JVM clipboard monitor using AWT Toolkit
- Build scripts and documentation
- GitHub Actions CI workflow for multi-platform builds

## [0.1.0] - TBD

### Added
- First stable release with basic clipboard sync functionality

[Unreleased]: https://github.com/JerzyXD/universal-clipboard-sync/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/JerzyXD/universal-clipboard-sync/releases/tag/v1.1.0