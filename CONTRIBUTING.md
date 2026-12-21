# Contributing to Universal Clipboard Sync

Thank you for your interest in contributing! This document provides guidelines for contributing to the project.

## How to Contribute

### Reporting Bugs

Before creating a bug report, please check existing issues to avoid duplicates.

When creating a bug report, include:
- **Clear title and description**
- **Steps to reproduce** the behavior
- **Expected behavior** vs **actual behavior**
- **Screenshots** if applicable
- **Environment details**: OS, Java version, app version

### Suggesting Enhancements

Enhancement suggestions are tracked as GitHub issues. When creating an enhancement suggestion, include:
- **Use case**: why is this feature needed?
- **Proposed solution**: how should it work?
- **Alternatives considered**: what other approaches were considered?

### Pull Requests

1. **Fork the repository** and create a feature branch from `main`
2. **Make your changes**:
   - Follow the existing code style
   - Add tests for new functionality
   - Update documentation if needed
3. **Test your changes** locally:
   ```bash
   ./gradlew build
   ./gradlew test
   ```
4. **Commit with clear messages**:
   ```bash
   git commit -m "Add feature: brief description"
   ```
5. **Push to your fork** and create a Pull Request

## Development Setup

### Prerequisites

- **JDK 17+** (OpenJDK recommended)
- **Git**
- **IDE** (IntelliJ IDEA recommended for Kotlin/Compose development)

### Building from Source

```bash
# Clone your fork
git clone https://github.com/YOUR_USERNAME/universal-clipboard-sync.git
cd universal-clipboard-sync

# Build the project
./gradlew build

# Run the app
./gradlew composeApp:run
```

### Project Structure

See [ARCHITECTURE.md](ARCHITECTURE.md) for detailed project structure and design decisions.

## Code Style

### Kotlin

- Follow [Kotlin coding conventions](https://kotlinlang.org/docs/coding-conventions.html)
- Use 4 spaces for indentation (no tabs)
- Maximum line length: 120 characters
- Use meaningful variable and function names

### Compose

- Follow [Compose best practices](https://developer.android.com/jetpack/compose/lists)
- Use state hoisting for reusable components
- Prefer `remember` and `derivedStateOf` for performance

### Commits

Use clear, descriptive commit messages:
- `feat: add new feature`
- `fix: fix bug in sync`
- `docs: update README`
- `refactor: improve code structure`
- `test: add tests for storage`

## Testing

### Running Tests

```bash
# Run all tests
./gradlew test

# Run specific module tests
./gradlew :shared:test
./gradlew :composeApp:test
```

### Writing Tests

- Add unit tests for new features
- Add integration tests for cross-platform functionality
- Aim for >80% code coverage on critical paths

## Documentation

- Update README.md for user-facing changes
- Update ARCHITECTURE.md for architectural changes
- Add KDoc comments for public APIs
- Update inline comments for complex logic

## License

By contributing, you agree that your contributions will be licensed under the MIT License.

## Questions?

Feel free to open an issue for any questions about contributing!