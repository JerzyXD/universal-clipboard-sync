package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.json.*
import javax.jmdns.JmDNS
import javax.jmdns.ServiceEvent
import javax.jmdns.ServiceListener
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.ConcurrentHashMap

/**
 * P2P синхронизация через локальную сеть (JVM desktop).
 * mDNS (JmDNS) для обнаружения устройств + WebSocket (Ktor) для передачи.
 */
class JvmLocalNetworkSync(
    private val deviceId: String,
    private val deviceName: String,
    private val scope: CoroutineScope,
) : SyncTransport {

    private val _peers = MutableStateFlow<List<PeerInfo>>(emptyList())
    private val _incoming = MutableSharedFlow<ClipEntry>()
    private var jmdns: JmDNS? = null
    private var serverSocket: ServerSocket? = null
    private val connectedPeers = ConcurrentHashMap<String, PeerConnection>()

    override fun start() {
        scope.launch {
            try {
                // 1. Запустить WebSocket сервер на случайном порту
                val port = startWebSocketServer()
                
                // 2. Объявить себя в mDNS
                startMdnsAdvertising(port)
                
                // 3. Начать поиск других устройств
                startMdnsDiscovery()
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun stop() {
        scope.launch {
            jmdns?.close()
            serverSocket?.close()
            connectedPeers.values.forEach { it.close() }
            connectedPeers.clear()
        }
    }

    override fun broadcast(entry: ClipEntry) {
        scope.launch {
            val message = encodeEntry(entry)
            connectedPeers.values.forEach { conn ->
                try {
                    conn.send(message)
                } catch (e: Exception) {
                    connectedPeers.remove(conn.peerId)
                }
            }
        }
    }

    override fun requestHistory() {
        // TODO: отправить запрос на получение истории
    }

    override fun incomingEntries(): Flow<ClipEntry> = _incoming

    override fun discoveredPeers(): Flow<List<PeerInfo>> = _peers.asStateFlow()

    private suspend fun startWebSocketServer(): Int = coroutineScope {
        val socket = ServerSocket(0) // случайный свободный порт
        serverSocket = socket
        
        launch {
            while (isActive) {
                try {
                    val clientSocket = socket.accept()
                    handleIncomingConnection(clientSocket)
                } catch (e: Exception) {
                    if (isActive) e.printStackTrace()
                }
            }
        }
        
        socket.localPort
    }

    private fun startMdnsAdvertising(port: Int) {
        scope.launch {
            try {
                val jmdnsInstance = JmDNS.create(InetAddress.getLocalHost())
                jmdns = jmdnsInstance
                
                // Зарегистрировать сервис _clipshare._tcp.local
                val props = mutableMapOf<String, Any>(
                    "deviceId" to deviceId,
                    "deviceName" to deviceName,
                    "port" to port.toString()
                )
                
                jmdnsInstance.registerServiceType("_clipshare._tcp.local.")
                // TODO: ServiceInfo registration
                
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun startMdnsDiscovery() {
        scope.launch {
            try {
                val jmdnsInstance = JmDNS.create()
                
                jmdnsInstance.addServiceListener("_clipshare._tcp.local.", object : ServiceListener {
                    override fun serviceAdded(event: ServiceEvent?) {
                        // Перезапросить информацию о сервисе
                        scope.launch {
                            delay(1000)
                            refreshPeersList()
                        }
                    }

                    override fun serviceRemoved(event: ServiceEvent?) {
                        scope.launch { refreshPeersList() }
                    }

                    override fun serviceResolved(event: ServiceEvent?) {
                        scope.launch { refreshPeersList() }
                    }
                })
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private suspend fun refreshPeersList() {
        // TODO: собрать список пиров из mDNS
    }

    private suspend fun handleIncomingConnection(socket: java.net.Socket) {
        // TODO: WebSocket handshake + обработка сообщений
    }

    private fun encodeEntry(entry: ClipEntry): String {
        // TODO: сериализация в JSON
        return "{}"
    }
}

private data class PeerConnection(
    val peerId: String,
    // TODO: WebSocket connection
) {
    suspend fun send(message: String) {
        // TODO
    }
    
    fun close() {
        // TODO
    }
}