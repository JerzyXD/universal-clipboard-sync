# Quick Reference

## Build Commands

```bash
# Build project
./gradlew build

# Clean build
./gradlew clean build

# Run app
./gradlew composeApp:run

# Run tests
./gradlew test

# Package for distribution
./gradlew composeApp:packageMsi    # Windows
./gradlew composeApp:packageDmg    # macOS
./gradlew composeApp:packageDeb    # Linux
```

## Project Structure

```
universal-clipboard-sync/
├── shared/                 # Shared KMP logic
│   ├── commonMain/         # Common code
│   ├── jvmMain/            # JVM implementations
│   └── sqldelight/         # Database schema
├── composeApp/             # Desktop UI
│   └── jvmMain/
├── gradle/                 # Build config
└── scripts/                # Build scripts
```

## Key Files

- `gradle/libs.versions.toml` - dependency versions
- `shared/build.gradle.kts` - shared module config
- `composeApp/build.gradle.kts` - UI module config
- `settings.gradle.kts` - project settings

## Documentation

- [README.md](README.md) - user guide
- [ARCHITECTURE.md](ARCHITECTURE.md) - technical details
- [DEVELOPMENT.md](DEVELOPMENT.md) - dev setup
- [CONTRIBUTING.md](CONTRIBUTING.md) - contribution guide
- [CHANGELOG.md](CHANGELOG.md) - version history

## Troubleshooting

### Build fails
```bash
./gradlew clean
rm -rf ~/.gradle/caches/
./gradlew build --refresh-dependencies
```

### App won't start
- Check Java version: `java -version` (need 17+)
- Check JAVA_HOME is set
- Run with debug: `./gradlew composeApp:run --info`

### Sync not working
- Check firewall settings
- Verify mDNS: `dns-sd -B _clipshare._tcp local.` (macOS)
- Check logs for errors

## Useful Links

- [Kotlin Multiplatform docs](https://kotlinlang.org/docs/multiplatform.html)
- [Compose Multiplatform docs](https://www.jetbrains.com/lp/compose-multiplatform/)
- [SQLDelight docs](https://cashapp.github.io/sqldelight/)
- [Ktor docs](https://ktor.io/docs/)

## License

MIT License - see [LICENSE](LICENSE)