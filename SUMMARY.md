# Universal Clipboard Sync - Project Summary

## Overview

**Universal Clipboard Sync** is a cross-platform desktop application that synchronizes clipboard content between Windows and macOS devices over the local network using P2P connections. No cloud services required — all data stays on your local network.

## Key Features

✅ **Cross-platform**: Windows and macOS support via Kotlin Multiplatform  
✅ **P2P sync**: Direct device-to-device communication (no cloud)  
✅ **History tracking**: Full clipboard history with device attribution  
✅ **Search**: Full-text search across all clipboard entries  
✅ **Pin important items**: Keep frequently used entries accessible  
✅ **Configurable limits**: Set max history size or unlimited  
✅ **Local network only**: mDNS discovery + WebSocket transport  

## Technology Stack

- **Kotlin Multiplatform** 2.1.0 — shared business logic
- **Compose Multiplatform** 1.7.3 — desktop UI (Windows + macOS)
- **SQLDelight** 2.0.2 — SQLite database with FTS5 search
- **Ktor** 3.0.3 — WebSocket client/server for P2P sync
- **JmDNS** 3.5.7 — service discovery on local network

## Project Structure

```
universal-clipboard-sync/
├── shared/                 # Shared KMP module (business logic)
│   ├── commonMain/         # Common code (models, interfaces)
│   ├── jvmMain/            # JVM implementations (clipboard, sync)
│   └── sqldelight/         # Database schema
├── composeApp/             # Compose Desktop UI
│   └── jvmMain/            # Main screen, settings dialog
├── gradle/                 # Build configuration
├── scripts/                # Build scripts
└── .github/workflows/      # CI/CD
```

## Building

### Prerequisites

- JDK 17+ (OpenJDK 21 recommended)
- Git

### Quick Start

```bash
# Clone repository
git clone https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
cd universal-clipboard-sync

# Build
./gradlew build

# Run
./gradlew composeApp:run
```

### Package for Distribution

```bash
# Windows
./gradlew composeApp:packageMsi

# macOS
./gradlew composeApp:packageDmg

# Output: composeApp/build/compose/binaries/
```

## Architecture

See [ARCHITECTURE.md](ARCHITECTURE.md) for detailed technical documentation.

### Data Flow

1. **Clipboard Monitor** polls system clipboard (500ms interval)
2. **ClipHistoryStore** saves to SQLite via SQLDelight
3. **JvmLocalNetworkSync** broadcasts to peers via WebSocket
4. **mDNS** discovers other devices on the network

### Key Components

- **ClipEntry** — data model for clipboard items
- **ClipHistoryStore** — SQLite storage wrapper
- **JvmClipboardMonitor** — AWT clipboard watcher
- **JvmLocalNetworkSync** — P2P sync implementation
- **MainScreen** — Compose UI for history list

## Development

See [DEVELOPMENT.md](DEVELOPMENT.md) for development setup and workflow.

### Running Tests

```bash
./gradlew test
```

### Code Style

- Follow Kotlin coding conventions
- Use 4 spaces for indentation
- Maximum line length: 120 characters

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.

## License

MIT License — see [LICENSE](LICENSE) file.

## Roadmap

- [ ] iOS/iPadOS support (when Apple Developer account available)
- [ ] Image support (clipboard images, OCR)
- [ ] E2E encryption for P2P transport
- [ ] Global hotkeys for quick paste
- [ ] Export/import history
- [ ] Auto-start on boot

## Support

- **Issues**: GitHub Issues
- **Discussions**: GitHub Discussions
- **Documentation**: See docs/ directory

## Acknowledgments

Built with:
- [Kotlin Multiplatform](https://kotlinlang.org/docs/multiplatform.html)
- [Compose Multiplatform](https://www.jetbrains.com/lp/compose-multiplatform/)
- [SQLDelight](https://cashapp.github.io/sqldelight/)
- [Ktor](https://ktor.io/)
- [JmDNS](https://github.com/jmdns/jmdns)