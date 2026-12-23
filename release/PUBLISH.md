# ClipShare v1.0.1 — Release Package

Готовый к публикации релиз macOS клиента.

## 📦 Содержимое

- **ClipShare-1.0.1-macos.zip** (493 KB) — архив для GitHub Releases
  - `ClipShare.app/` — подписанное приложение (ad-hoc)
  - `ClipShare-1.0.1.dmg` — установщик
  - `README.md` — инструкция по установке
  - `RELEASE_NOTES.md` — список изменений
  - `index.md` — главная страница релиза
  - `README_MAIN.md` — README для GitHub

## 🚀 Публикация

### Быстрый способ (GitHub CLI)

```bash
gh release create v1.0.1 \
  --title "ClipShare v1.0.1" \
  --notes-file release/RELEASE_NOTES.md \
  ClipShare-1.0.1-macos.zip
```

### Ручная загрузка

1. Откройте: https://github.com/JerzyXD/windows-mac-buffer/releases/new
2. Tag: `v1.0.1`
3. Title: `ClipShare v1.0.1`
4. Description: скопируйте из `release/RELEASE_NOTES.md`
5. Attach binaries: `ClipShare-1.0.1-macos.zip`
6. Publish release

## ✅ Проверка перед публикацией

- [x] Приложение подписано (ad-hoc)
- [x] DMG создан
- [x] Документация completa
- [ ] Протестировано на чистой macOS системе
- [ ] Загружено на GitHub Releases

## 📋 Инструкции для пользователей

Пользователи должны знать:

1. **При первом запуске** macOS может показать предупреждение о неизвестном разработчике
2. **Решение:** правый клик → Открыть → Открыть, или `xattr -cr /Applications/ClipShare.app`
3. **Подробности:** в `README.md` внутри архива

## 🔗 Ссылки

- Репозиторий: https://github.com/JerzyXD/windows-mac-buffer
- Релизы: https://github.com/JerzyXD/windows-mac-buffer/releases
- Проблемы: https://github.com/JerzyXD/windows-mac-buffer/issues

---

**Версия:** 1.0.1  
**Дата:** 23 декабря 2026  
**Размер:** 493 KB (архив), 274 KB (DMG)