package com.clipshare.clipboard

import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import java.awt.Toolkit
import java.awt.datatransfer.DataFlavor
import java.awt.datatransfer.StringSelection
import java.awt.datatransfer.Transferable
import java.security.MessageDigest

/**
 * Монитор буфера обмена для JVM desktop (Windows + macOS).
 * Использует AWT Toolkit для доступа к системному буферу.
 */
class JvmClipboardMonitor(
    private val deviceId: String,
    private val deviceName: String,
    private val scope: CoroutineScope,
) {
    /** Вызывается при обнаружении новой записи (можно заменить после создания). */
    var onNewEntry: (ClipEntry) -> Unit = {}

    private val systemClipboard = Toolkit.getDefaultToolkit().systemClipboard
    private val _changes = MutableSharedFlow<ClipEntry>()
    private var lastHash: String = ""
    private var monitoringJob: Job? = null

    /**
     * Запустить мониторинг буфера обмена.
     * @param pollIntervalMs интервал опроса в миллисекундах (по умолчанию 500мс)
     */
    fun start(pollIntervalMs: Long = 500) {
        monitoringJob = scope.launch {
            while (isActive) {
                try {
                    checkClipboard()
                    delay(pollIntervalMs)
                } catch (e: Exception) {
                    delay(pollIntervalMs) // при ошибке продолжить
                }
            }
        }
    }

    fun stop() {
        monitoringJob?.cancel()
    }

    /**
     * Скопировать текст в системный буфер.
     */
    fun copyText(text: String) {
        val selection = StringSelection(text)
        systemClipboard.setContents(selection, null)
    }

    private fun checkClipboard() {
        try {
            val contents = systemClipboard.getData(DataFlavor.stringFlavor)
            if (contents != null) {
                val text = contents.toString()
                val hash = hashText(text)
                
                if (hash != lastHash && text.isNotBlank()) {
                    lastHash = hash
                    
                    val entry = ClipEntry(
                        contentType = ContentType.TEXT,
                        text = text,
                        sourceDeviceId = deviceId,
                        sourceDeviceName = deviceName,
                        createdAt = System.currentTimeMillis(),
                        contentHash = hash,
                    )
                    
                    onNewEntry(entry)
                    scope.launch { _changes.emit(entry) }
                }
            }
        } catch (e: Exception) {
            // Буфер пуст или недоступен
        }
    }

    private fun hashText(text: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val hashBytes = digest.digest(text.toByteArray(Charsets.UTF_8))
        return hashBytes.joinToString("") { "%02x".format(it) }
    }
}