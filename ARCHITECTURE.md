# Architecture

## Overview

Universal Clipboard Sync is a Kotlin Multiplatform project that synchronizes clipboard content between Windows and macOS devices over the local network using P2P connections.

## Project Structure

```
universal-clipboard-sync/
├── shared/                 # Shared KMP module (business logic)
│   ├── commonMain/         # Common code (models, interfaces)
│   │   └── com/clipshare/
│   │       ├── model/      # Data models (ClipEntry, PeerInfo)
│   │       ├── settings/   # App configuration
│   │       ├── storage/    # SQLDelight database store
│   │       └── sync/       # Sync interfaces
│   ├── jvmMain/            # JVM-specific implementations
│   │   └── com/clipshare/
│   │       ├── clipboard/  # AWT clipboard monitor
│   │       └── sync/       # JmDNS + Ktor WebSocket sync
│   └── sqldelight/         # Database schema
│       └── com/clipshare/db/
│           └── ClipHistory.sq
├── composeApp/             # Compose Desktop UI
│   └── jvmMain/
│       └── com/clipshare/ui/
│           ├── Main.kt           # Application entry point
│           ├── MainScreen.kt     # History list UI
│           ├── SettingsDialog.kt # Settings UI
│           └── AppState.kt       # Global state
└── gradle/                 # Build configuration
    └── libs.versions.toml  # Version catalog
```

## Key Components

### 1. Data Model (`shared/commonMain`)

**ClipEntry** - represents a single clipboard item:
- `id`: unique identifier
- `contentType`: TEXT or IMAGE
- `text`: clipboard text content
- `imagePath`: path to saved image (future)
- `sourceDeviceId`: which device created this entry
- `sourceDeviceName`: human-readable device name
- `createdAt`: timestamp (epoch millis)
- `contentHash`: SHA-256 hash for deduplication
- `pinned`: user pinned this entry
- `tags`: categorization tags

### 2. Storage (`shared`)

**ClipHistoryStore** - SQLDelight wrapper:
- `addEntry()`: insert new clipboard entry
- `getHistory()`: retrieve history with pagination
- `search()`: full-text search via FTS5
- `trimToLimit()`: enforce max history limit
- `pin()`: pin/unpin entries

Database schema uses:
- Main table: `ClipEntry` with indexes on timestamp, hash, device
- FTS5 virtual table: `ClipEntryFTS` for full-text search
- Triggers to keep FTS in sync

### 3. Clipboard Monitoring (`shared/jvmMain`)

**JvmClipboardMonitor** - AWT-based clipboard watcher:
- Polls system clipboard every 500ms
- Detects changes via content hash comparison
- Emits new entries via callback
- Cross-platform (Windows + macOS) via AWT Toolkit

### 4. P2P Synchronization (`shared/jvmMain`)

**JvmLocalNetworkSync** - mDNS + WebSocket:
- **Discovery**: JmDNS registers `_clipshare._tcp.local` service
- **Transport**: Ktor WebSocket for bidirectional communication
- **Protocol**: JSON messages for entry exchange
- **Deduplication**: content hash prevents duplicate entries

### 5. UI (`composeApp`)

**MainScreen** - Compose Desktop history view:
- Search bar with FTS5 backend
- LazyColumn list of clipboard entries
- Each entry shows: text preview, device name, timestamp
- Pin indicator for starred entries

**SettingsDialog** - Configuration:
- Max history entries slider (0 = unlimited)
- Device name text field
- Sync enable/disable toggle

## Data Flow

```
┌─────────────────┐
│ System Clipboard│
└────────┬────────┘
         │ poll (500ms)
         ▼
┌─────────────────┐
│JvmClipboardMon │
└────────┬────────┘
         │ onNewEntry callback
         ▼
┌─────────────────┐
│ClipHistoryStore│◄──── SQLDelight (SQLite)
└────────┬────────┘
         │ broadcast()
         ▼
┌─────────────────┐
│JvmLocalNetwork │
│     Sync        │◄──── mDNS discovery
└────────┬────────┘      WebSocket P2P
         │
         ▼
┌─────────────────┐
│  Other Devices  │
└─────────────────┘
```

## Build Configuration

### Gradle Version Catalog (`gradle/libs.versions.toml`)

Centralized dependency versions:
- Kotlin 2.1.0
- Compose Multiplatform 1.7.3
- SQLDelight 2.0.2
- Ktor 3.0.3
- JmDNS 3.5.7

### Multiplatform Setup

**shared/build.gradle.kts**:
- `jvm("desktop")` target
- SQLDelight plugin for database generation
- Ktor client/server for WebSocket
- JmDNS for service discovery

**composeApp/build.gradle.kts**:
- Compose Desktop plugin
- Native distribution packaging (DMG, MSI, EXE)
- Material3 theme

## Future Enhancements

1. **iOS/iPadOS support**: Add `iosMain` source set with UIPasteboard integration
2. **Image support**: Capture clipboard images, save to disk, OCR for text extraction
3. **E2E encryption**: libsodium for encrypted P2P transport
4. **Global hotkeys**: Quick paste panel (like Ditto on Windows)
5. **Export/Import**: Backup history to JSON/CSV
6. **Auto-start**: Platform-specific launch on boot

## Testing Strategy

- **Unit tests**: Storage layer, hash deduplication
- **Integration tests**: mDNS discovery, WebSocket sync
- **UI tests**: Compose Desktop testing (future)
- **Manual testing**: Cross-platform clipboard sync

## Performance Considerations

- Clipboard polling: 500ms interval (configurable)
- Database: SQLite with FTS5 index for fast search
- Network: WebSocket keeps connection alive, minimal overhead
- Memory: LazyColumn for large history lists

## Security Notes

- **Current**: No encryption (LAN-only, trusted network)
- **Future**: E2E encryption with device pairing
- **Local storage**: SQLite database in user application support directory
- **Network**: mDNS + WebSocket on local network only (no internet exposure)