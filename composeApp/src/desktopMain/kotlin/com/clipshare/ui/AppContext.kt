package com.clipshare.ui

import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import com.clipshare.clipboard.JvmClipboardMonitor
import com.clipshare.db.ClipHistoryDatabase
import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import com.clipshare.settings.AppSettings
import com.clipshare.settings.defaultDeviceName
import com.clipshare.storage.ClipHistoryStore
import com.clipshare.sync.JvmLocalNetworkSync
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

/**
 * Контекст приложения: связывает хранилище истории, P2P-синхронизацию
 * и монитор буфера обмена с UI-состоянием.
 */
class AppContext private constructor(
    val scope: CoroutineScope,
    val store: ClipHistoryStore,
    val sync: JvmLocalNetworkSync,
    val clipboard: JvmClipboardMonitor,
    val deviceId: String,
    val deviceName: String,
) {

    /** Запустить все подсистемы и связать их с состоянием UI. */
    fun start(appState: AppState) {
        // 1. Загрузка истории при старте
        refreshHistory(appState)

        // 2. Монитор буфера обмена: новая запись -> БД + broadcast пирам
        clipboard.onNewEntry = { entry ->
            scope.launch {
                val id = withContext(Dispatchers.IO) { store.addEntry(entry) }
                if (id >= 0) {
                    sync.broadcast(entry)
                    refreshHistory(appState)
                }
            }
        }
        clipboard.start()

        // 3. Входящие записи с других устройств: дедупликация по хешу + в историю
        scope.launch {
            sync.incomingEntries().collectLatest { entry ->
                withContext(Dispatchers.IO) { store.addEntry(entry) }
                refreshHistory(appState)
            }
        }

        // 4. Обнаруженные пиры -> состояние UI
        scope.launch {
            sync.discoveredPeers().collectLatest { peers ->
                appState.peers.value = peers
            }
        }

        // 5. Запуск синхронизации
        sync.start()
    }

    fun stop() {
        clipboard.stop()
        sync.stop()
    }

    private fun refreshHistory(appState: AppState) {
        scope.launch {
            val history = withContext(Dispatchers.IO) {
                store.getHistory(appState.settings.value.maxHistoryEntries)
            }
            appState.history.value = history
        }
    }

    companion object {
        /** Каталог конфигурации: ~/.clipshare */
        fun configDir(): File =
            File(System.getProperty("user.home"), ".clipshare").apply { mkdirs() }

        /** Стабильный ID устройства (сохраняется между запусками). */
        fun loadOrCreateDeviceId(): String {
            val file = File(configDir(), "device-id")
            return if (file.exists()) {
                file.readText().trim().ifBlank { createDeviceId(file) }
            } else {
                createDeviceId(file)
            }
        }

        private fun createDeviceId(file: File): String =
            UUID.randomUUID().toString().take(8).also { file.writeText(it) }

        fun create(deviceName: String = defaultDeviceName()): AppContext {
            val deviceId = loadOrCreateDeviceId()
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

            val driver = JdbcSqliteDriver("jdbc:sqlite:${File(configDir(), "history.db").absolutePath}")
            ClipHistoryDatabase.Schema.create(driver)
            val store = ClipHistoryStore(ClipHistoryDatabase(driver))

            val sync = JvmLocalNetworkSync(deviceId, deviceName, scope)
            val clipboard = JvmClipboardMonitor(deviceId, deviceName, scope)

            return AppContext(scope, store, sync, clipboard, deviceId, deviceName)
        }
    }
}