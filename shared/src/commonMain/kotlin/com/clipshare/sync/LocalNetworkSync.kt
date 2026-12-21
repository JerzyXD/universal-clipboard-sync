package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * P2P синхронизация через локальную сеть.
 * mDNS для обнаружения + WebSocket для передачи данных.
 */
class LocalNetworkSync(
    private val deviceId: String,
    private val deviceName: String,
) : SyncTransport {

    private val _peers = MutableStateFlow<List<PeerInfo>>(emptyList())
    private val _incoming = MutableSharedFlow<ClipEntry>()

    override fun start() {
        TODO("Реализация в desktopMain")
    }

    override fun stop() {
        TODO("Реализация в desktopMain")
    }

    override fun broadcast(entry: ClipEntry) {
        TODO("Реализация в desktopMain")
    }

    override fun requestHistory() {
        TODO("Реализация в desktopMain")
    }

    override fun incomingEntries(): Flow<ClipEntry> {
        return _incoming
    }

    override fun discoveredPeers(): Flow<List<PeerInfo>> {
        return _peers.asStateFlow()
    }
}