package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import kotlinx.coroutines.flow.Flow

/**
 * Интерфейс синхронизации между устройствами.
 * Реализация: P2P в локальной сети (mDNS обнаружение + WebSocket).
 */
interface SyncTransport {
    /** Запустить прослушивание и обнаружение пиров. */
    fun start()
    
    /** Остановить синхронизацию. */
    fun stop()
    
    /** Отправить запись на все подключённые устройства. */
    fun broadcast(entry: ClipEntry)
    
    /** Запросить историю с всех доступных пиров. */
    fun requestHistory()
    
    /** Flow новых записей от других устройств. */
    fun incomingEntries(): Flow<ClipEntry>
    
    /** Flow обнаруженных пиров. */
    fun discoveredPeers(): Flow<List<PeerInfo>>
}