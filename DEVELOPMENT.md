# Universal Clipboard Sync - Development Setup

## Quick Start

### Prerequisites

1. **JDK 17+** (OpenJDK 21 recommended)
   - macOS: `brew install openjdk@21`
   - Windows: Download from [adoptium.net](https://adoptium.net/)
   - Linux: `sudo apt install openjdk-21-jdk`

2. **Git** (for version control)

3. **IDE** (recommended): IntelliJ IDEA or Android Studio

### First Build

```bash
# Clone the repository
git clone https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
cd universal-clipboard-sync

# Build the project
./gradlew build

# Run the app
./gradlew composeApp:run
```

## Project Structure

```
universal-clipboard-sync/
├── shared/                 # Shared KMP module
│   ├── build.gradle.kts
│   └── src/
│       ├── commonMain/     # Common code (models, interfaces)
│       ├── jvmMain/        # JVM implementations
│       └── sqldelight/     # Database schema
├── composeApp/             # Compose Desktop UI
│   ├── build.gradle.kts
│   └── src/jvmMain/
├── gradle/                 # Gradle wrapper & version catalog
└── scripts/                # Build scripts
```

## Development Workflow

### Running the App

```bash
# Run in development mode
./gradlew composeApp:run

# Run with specific configuration
./gradlew composeApp:run --args="--debug"
```

### Building Distribution

```bash
# Build all platforms
./gradlew composeApp:packageMsi    # Windows
./gradlew composeApp:packageDmg    # macOS
./gradlew composeApp:packageDeb    # Linux

# Output: composeApp/build/compose/binaries/
```

### Running Tests

```bash
# All tests
./gradlew test

# Specific module
./gradlew :shared:test
./gradlew :composeApp:test

# With coverage
./gradlew test --tests "*Test"
```

## Key Dependencies

- **Kotlin Multiplatform** 2.1.0
- **Compose Multiplatform** 1.7.3
- **SQLDelight** 2.0.2
- **Ktor** 3.0.3 (WebSocket client/server)
- **JmDNS** 3.5.7 (service discovery)

See `gradle/libs.versions.toml` for full version catalog.

## Architecture Overview

See [ARCHITECTURE.md](ARCHITECTURE.md) for detailed architecture documentation.

### Data Flow

1. **Clipboard Monitor** polls system clipboard (500ms interval)
2. **ClipHistoryStore** saves to SQLite via SQLDelight
3. **JvmLocalNetworkSync** broadcasts to peers via WebSocket
4. **mDNS** discovers other devices on the network

### Key Classes

- `ClipEntry` - data model for clipboard items
- `ClipHistoryStore` - SQLite storage wrapper
- `JvmClipboardMonitor` - AWT clipboard watcher
- `JvmLocalNetworkSync` - P2P sync implementation
- `MainScreen` - Compose UI for history list

## Debugging

### Enable Debug Logging

Edit `composeApp/src/jvmMain/resources/logback.xml`:

```xml
<root level="DEBUG">
  <appender-ref ref="STDOUT" />
</root>
```

### inspect Database

```bash
# Find database file
find ~/Library/Application\ Support/ -name "*.db" | grep clip

# Open with sqlite3
sqlite3 /path/to/database.db
sqlite> SELECT * FROM ClipEntry LIMIT 10;
```

### Network Debugging

```bash
# Check mDNS services
dns-sd -B _clipshare._tcp local.  # macOS
# Or use: avahi-browse -r _clipshare._tcp  # Linux
```

## Troubleshooting

### Build Fails

```bash
# Clean build
./gradlew clean

# Clear Gradle cache
rm -rf ~/.gradle/caches/

# Rebuild
./gradlew build --refresh-dependencies
```

### App Won't Start

- Check Java version: `java -version` (need 17+)
- Check JAVA_HOME is set correctly
- Try: `./gradlew composeApp:run --info`

### Sync Not Working

- Check firewall allows incoming connections
- Verify mDNS is working: check network discovery settings
- Check logs for WebSocket connection errors

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.

## License

MIT License - see [LICENSE](LICENSE) file.