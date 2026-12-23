# ClipShare — Универсальная синхронизация буфера обмена

Синхронизирует буфер обмена между macOS и Windows в локальной сети.

## 🚀 Быстрый старт

### macOS

1. Скачайте [ClipShare-1.0.1.dmg](ClipShare-1.0.1.dmg)
2. Откройте DMG и перетащите в Applications
3. При первом запуске: правый клик → **Открыть** → **Открыть**

### Windows

1. Скачайте установщик из [releases](https://github.com/JerzyXD/windows-mac-buffer/releases)
2. Запустите и следуйте инструкциям

## ✨ Возможности

- 🔄 **P2P синхронизация** — без облака, всё через локальную сеть
- 🔍 ** mDNS обнаружение** — устройства находятся автоматически
- 📝 **История** — полнотекстовый поиск, закладки, теги
- 🎨 **Нативный UI** — SwiftUI (macOS) и WPF (Windows)
- 🔒 **Приватность** — данные не покидают вашу сеть

## 📦 Состав релиза

- `ClipShare-1.0.1.dmg` — установщик для macOS (274 KB)
- `ClipShare.app/` — готовое приложение для macOS
- `README.md` — инструкция по установке и использованию
- `RELEASE_NOTES.md` — список изменений в версии 1.0.1

## 🐛 Решение проблем

### macOS: "Неизвестный разработчик"

При первом запуске macOS может заблокировать приложение. Решение:

**Способ 1:** Правый клик → Открыть → Открыть

**Способ 2:** Терминал:
```bash
xattr -cr /Applications/ClipShare.app
```

**Способ 3:** System Settings → Privacy & Security → Allow apps from: Anywhere

Подробнее в [README.md](README.md)

### Устройства не обнаруживаются

1. Убедитесь, что синхронизация включена на обоих устройствах
2. Проверьте, что устройства в одной подсети
3. Разрешите доступ к локальной сети при запросе
4. Используйте ручное подключение (host:port в настройках)

## 📚 Документация

- [README.md](README.md) — установка и использование
- [RELEASE_NOTES.md](RELEASE_NOTES.md) — список изменений
- [../macos-client/ARCHITECTURE.md](../macos-client/ARCHITECTURE.md) — архитектура
- [../windows-client/README.md](../windows-client/README.md) — Windows клиент

## 📄 Лицензия

MIT License — см. [LICENSE](../LICENSE)

## 🔗 Ссылки

- **Репозиторий:** https://github.com/JerzyXD/windows-mac-buffer
- **Проблемы:** https://github.com/JerzyXD/windows-mac-buffer/issues
- **Релизы:** https://github.com/JerzyXD/windows-mac-buffer/releases

---

**Версия:** 1.0.1  
**Дата:** 23 декабря 2026  
**Разработчик:** JerzyXD