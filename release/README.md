# ClipShare для macOS

Универсальная синхронизация буфера обмена между устройствами.

## Установка

### Способ 1: DMG (рекомендуется)

1. Скачайте `ClipShare-1.0.1.dmg`
2. Откройте DMG и перетащите `ClipShare.app` в папку `Applications`
3. При первом запуске:
   - macOS может показать предупреждение о неизвестном разработчике
   - Кликните правой кнопкой → **Открыть** → **Открыть** в диалоге
   - Или: System Settings → Privacy & Security → "Allow apps downloaded from: Anywhere"

### Способ 2: Прямой запуск

```bash
# Сделайте бинарник исполняемым
chmod +x ClipShare.app/Contents/MacOS/ClipShare

# Запустите
./ClipShare.app/Contents/MacOS/ClipShare
```

## Первый запуск

При первом запуске macOS может показать:
- **"ClipShare.app can't be opened because it is from an unidentified developer"**
- **"ClipShare.app contains malware that may harm your computer"**

### Как открыть:

**Вариант 1 (быстрый):**
1. Кликните правой кнопкой по `ClipShare.app`
2. Выберите **Открыть**
3. В диалоге подтверждения нажмите **Открыть**

**Вариант 2 (через System Settings):**
1. Откройте **System Settings** → **Privacy & Security**
2. Прокрутите вниз до раздела **Security**
3. Нажмите **"Allow apps downloaded from: Anywhere"**
4. Введите пароль администратора

**Вариант 3 (через терминал):**
```bash
# Снять quarantine атрибут
xattr -cr /Applications/ClipShare.app

# Переподписать (если нужно)
codesign --force --deep --sign - /Applications/ClipShare.app
```

## Использование

1. Запустите приложение — оно появится в меню-баре (иконка буфера обмена)
2. Откройте главное окно: клик по иконке в меню-баре → "Открыть окно…"
3. Скопируйте что-нибудь — запись появится в истории
4. Другие устройства в той же сети обнаружатся автоматически

### Настройки

- **Имя устройства**: как вас видят другие устройства
- **Максимум записей**: лимит истории (0 = безлимит)
- **Синхронизация**: вкл/выкл P2P синхронизацию
- **Доступные устройства**: список обнаруженных пиров (кнопка с иконкой монитора)

## Требования

- macOS 13.0 или новее
- Разрешение на доступ к буферу обмена (запрашивается при первом копировании)
- Разрешение на локальную сеть (для mDNS обнаружения)

## Устранение проблем

### Приложение не запускается

```bash
# Проверить подпись
codesign -dv ClipShare.app

# Переподписать
codesign --force --deep --sign - ClipShare.app

# Снять атрибуты
xattr -cr ClipShare.app
```

### Устройства не обнаруживаются

1. Убедитесь, что синхронизация включена на обоих устройствах
2. Проверьте, что оба устройства в одной подсети
3. Разрешите доступ к локальной сети при запросе macOS
4. Попробуйте ручное подключение (host:port в настройках)

### "Cannot open application"

```bash
# Удалить quarantine
xattr -cr /Applications/ClipShare.app

# Или запустить через терминал
/Applications/ClipShare.app/Contents/MacOS/ClipShare
```

## Сборка из исходников

```bash
cd macos-client
bash scripts/build-app.sh
open ClipShare.app
```

## Лицензия

MIT License

## Версия

1.0.1 (23 декабря 2026)