# Universal Clipboard Sync - FAQ

## Frequently Asked Questions

### General

**Q: What platforms are supported?**  
A: Currently Windows and macOS (desktop). iOS/iPadOS support is planned for future releases.

**Q: Does this require an internet connection?**  
A: No! All synchronization happens over your local network using P2P connections. No cloud services involved.

**Q: Is my data encrypted?**  
A: Currently, data is not encrypted (LAN-only, trusted network). E2E encryption is on the roadmap.

**Q: Can I use this across different networks (e.g., home and office)?**  
A: No, mDNS discovery only works within the same local network segment. For cross-network sync, you would need a relay server (not implemented).

### Installation

**Q: Do I need to install Java separately?**  
A: The packaged distributions (.msi, .dmg) bundle a JRE, so no separate Java installation is needed for end users. Developers need JDK 17+ for building.

**Q: Will this work on Linux?**  
A: Theoretically yes (Compose Multiplatform supports Linux), but it's not officially tested or packaged yet.

### Sync & Privacy

**Q: How does device discovery work?**  
A: Uses mDNS (multicast DNS) with the service type `_clipshare._tcp.local`. Devices on the same network automatically discover each other.

**Q: Can I control which devices sync?**  
A: Currently, all devices on the same network sync automatically. Device whitelist/blacklist is on the roadmap.

**Q: What happens if a device goes offline?**  
A: Sync resumes automatically when the device comes back online. History is stored locally on each device.

**Q: Is there a limit to how many devices can sync?**  
A: No hard limit, but performance may degrade with many devices (>10) due to broadcast nature of P2P sync.

### Data & Storage

**Q: Where is clipboard history stored?**  
A: In a SQLite database in your user application support directory:
- **macOS**: `~/Library/Application Support/Universal Clipboard Sync/`
- **Windows**: `%APPDATA%/Universal Clipboard Sync/`

**Q: Can I export my history?**  
A: Export functionality is on the roadmap. Currently, you can query the SQLite database directly.

**Q: How is history limited?**  
A: Configurable in settings (0 = unlimited). Old entries are automatically trimmed when the limit is reached.

**Q: Are images supported?**  
A: Text only in current version. Image support (with OCR) is on the roadmap.

### Troubleshooting

**Q: Sync not working between devices?**  
A: Check:
1. Both devices on same local network
2. Firewall allows incoming connections
3. mDNS is working: `dns-sd -B _clipshare._tcp local.` (macOS)
4. Check logs for errors

**Q: App won't start?**  
A: Verify:
1. Java 17+ installed (for development)
2. Correct JAVA_HOME set
3. Check console output for errors
4. Try: `./gradlew composeApp:run --info`

**Q: High CPU usage?**  
A: Clipboard polling interval is 500ms by default. This can be adjusted in settings (future feature).

**Q: Database corrupted?**  
A: Delete the database file and restart the app. History will be rebuilt from sync.

### Development

**Q: How do I contribute?**  
A: See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

**Q: What's the build process?**  
A: See [DEVELOPMENT.md](DEVELOPMENT.md) for detailed setup and build instructions.

**Q: How do I run tests?**  
A: `./gradlew test`

**Q: Where is the architecture documented?**  
A: See [ARCHITECTURE.md](ARCHITECTURE.md) for detailed technical documentation.

### Roadmap

**Q: When will iOS support be available?**  
A: When Apple Developer account is available. The KMP architecture makes this straightforward.

**Q: When will E2E encryption be added?**  
A: E2E encryption is on the roadmap for v0.2.0. Will use libsodium for encrypted P2P transport.

**Q: When will image support be added?**  
A: Image support (with OCR) is planned for v0.3.0.

## Still have questions?

- Open an issue on GitHub
- Check existing issues and discussions
- Read the documentation files:
  - [README.md](README.md) - user guide
  - [ARCHITECTURE.md](ARCHITECTURE.md) - technical details
  - [DEVELOPMENT.md](DEVELOPMENT.md) - dev setup
  - [CONTRIBUTING.md](CONTRIBUTING.md) - contribution guide