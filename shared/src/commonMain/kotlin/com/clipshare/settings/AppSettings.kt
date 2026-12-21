package com.clipshare.settings

/**
 * Ключи и значения настроек приложения.
 * Хранятся в простом JSON-файле в каталоге конфигурации пользователя.
 */
data class AppSettings(
    /** Максимум записей в истории. 0 = без лимита (безлимит). */
    val maxHistoryEntries: Int = 500,
    /** Имя этого устройства, показывается другим устройствам. */
    val deviceName: String = defaultDeviceName(),
    /** Автозапуск при входе в систему (заготовка). */
    val autoStart: Boolean = false,
    /** Синхронизация включена. */
    val syncEnabled: Boolean = true,
)

fun defaultDeviceName(): String =
    try {
        System.getProperty("os.name", "unknown") + " · " + System.getProperty("os.arch", "")
    } catch (e: Throwable) {
        "Device"
    }