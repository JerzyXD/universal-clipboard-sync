package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.PeerInfo
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO as ClientCIO
import io.ktor.client.plugins.websocket.WebSockets as ClientWebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.plugins.websocket.DefaultClientWebSocketSession
import io.ktor.server.application.install
import io.ktor.server.cio.CIO as ServerCIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import io.ktor.server.websocket.DefaultWebSocketServerSession
import io.ktor.server.websocket.WebSockets as ServerWebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.util.concurrent.ConcurrentHashMap
import javax.jmdns.JmDNS
import javax.jmdns.ServiceEvent
import javax.jmdns.ServiceInfo
import javax.jmdns.ServiceListener

/**
 * P2P синхронизация через локальную сеть (JVM desktop).
 *
 * - mDNS (JmDNS) — регистрация сервиса `_clipshare._tcp.local` и обнаружение других устройств
 * - WebSocket (Ktor CIO) — двусторонняя передача записей между устройствами
 *
 * Протокол (JSON):
 * - `hello`           — приветствие при установке соединения (deviceId, deviceName)
 * - `entry`           — новая запись буфера обмена
 * - `historyRequest`  — запрос истории
 * - `historyResponse` — ответ с историей записей
 */
class JvmLocalNetworkSync(
    private val deviceId: String,
    private val deviceName: String,
    private val scope: CoroutineScope,
) : SyncTransport {

    private val json = Json { ignoreUnknownKeys = true }

    private val _peers = MutableStateFlow<List<PeerInfo>>(emptyList())
    private val _incoming = MutableSharedFlow<ClipEntry>(extraBufferCapacity = 64)

    private var jmdns: JmDNS? = null
    private var discoveryJmdns: JmDNS? = null
    private var server: EmbeddedServer<*, *>? = null

    private val httpClient = HttpClient(ClientCIO) {
        install(ClientWebSockets)
        engine {
            requestTimeout = 10_000
        }
    }
    private val clientJobs = ConcurrentHashMap<String, Job>()
    /** Каналы отправки: deviceId -> очередь исходящих сообщений. */
    private val clientOutgoing = ConcurrentHashMap<String, Channel<String>>()
    private val serverSessions = ConcurrentHashMap<String, DefaultWebSocketServerSession>()
    /** Пры, созданные вручную через [connectTo], keyed by "host:port". */
    private val manualJobs = ConcurrentHashMap<String, Job>()

    @Volatile
    private var running = false

    /** Фактический порт WebSocket-сервера (0 если не запущен). Для тестов. */
    internal var serverPort: Int = 0
        private set

    override fun start() {
        if (running) return
        running = true
        scope.launch {
            try {
                val port = startWebSocketServer()
                startMdnsAdvertising(port)
                startMdnsDiscovery()
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    override fun stop() {
        running = false
        clientJobs.values.forEach { it.cancel() }
        clientJobs.clear()
        manualJobs.values.forEach { it.cancel() }
        manualJobs.clear()
        clientOutgoing.values.forEach { it.close() }
        clientOutgoing.clear()
        scope.launch {
            serverSessions.values.forEach { runCatching { it.close() } }
            serverSessions.clear()
        }
        runCatching { server?.stop(500, 1000) }
        server = null
        runCatching { discoveryJmdns?.close() }
        discoveryJmdns = null
        runCatching { jmdns?.close() }
        jmdns = null
        _peers.value = emptyList()
    }

    override fun broadcast(entry: ClipEntry) {
        val message = json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "entry", deviceId = deviceId, entry = entry))
        // 1. Отправить всем подключённым клиентским сессиям
        clientOutgoing.keys.forEach { peerId -> sendToPeer(peerId, message) }
        // 2. Разослать всем входящим серверным сессиям
        serverSessions.values.forEach { session ->
            scope.launch {
                try {
                    session.send(Frame.Text(message))
                } catch (e: Exception) {
                    // соединение могло закрыться — игнорируем
                }
            }
        }
    }

    override fun requestHistory() {
        val message = json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "historyRequest", deviceId = deviceId, deviceName = deviceName))
        clientOutgoing.keys.forEach { peerId -> sendToPeer(peerId, message) }
        serverSessions.values.forEach { session ->
            scope.launch {
                try {
                    session.send(Frame.Text(message))
                } catch (e: Exception) { }
            }
        }
    }

    override fun incomingEntries(): Flow<ClipEntry> = _incoming

    override fun discoveredPeers(): Flow<List<PeerInfo>> = _peers.asStateFlow()

    //region WebSocket сервер

    private suspend fun startWebSocketServer(): Int = coroutineScope {
        val embedded = embeddedServer(ServerCIO, port = 0) {
            install(ServerWebSockets)
            routing {
                webSocket("/sync") {
                    handleServerSession(this)
                }
            }
        }
        embedded.start(wait = false)
        server = embedded
        val port = embedded.engine.resolvedConnectors().firstOrNull()?.port ?: 0
        serverPort = port
        port
    }

    private suspend fun handleServerSession(session: DefaultWebSocketServerSession) {
        var remoteDeviceId: String? = null
        try {
            for (frame in session.incoming) {
                if (frame is Frame.Text) {
                    val msg = runCatching {
                        json.decodeFromString(SyncMessage.serializer(), frame.data.toString(Charsets.UTF_8))
                    }.getOrNull() ?: continue

                    when (msg.type) {
                        "hello" -> {
                            remoteDeviceId = msg.deviceId
                            if (msg.deviceId != deviceId) {
                                // Зарегистрировать сессию, чтобы broadcast дошёл до пира
                                serverSessions[msg.deviceId] = session
                                addPeer(PeerInfo(msg.deviceId, msg.deviceName, "remote", 0))
                                // Ответное приветствие, чтобы удалённая сторона узнала нас
                                runCatching {
                                    session.send(Frame.Text(json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "hello", deviceId = deviceId, deviceName = deviceName))))
                                }
                            }
                        }
                        "entry" -> msg.entry?.let { emitIncoming(it) }
                        "historyRequest" -> {
                            // Отправить свою историю обратно запросившему
                            val response = SyncMessage(type = "historyResponse", deviceId = deviceId, deviceName = deviceName)
                            runCatching { session.send(Frame.Text(json.encodeToString(SyncMessage.serializer(), response))) }
                        }
                        "historyResponse" -> msg.entries.forEach { emitIncoming(it) }
                    }
                }
            }
        } catch (e: Exception) {
            // соединение закрыто
        } finally {
            remoteDeviceId?.let { removePeer(it) }
            serverSessions.remove(remoteDeviceId)
        }
    }

    //endregion

    //region WebSocket клиент

    /**
     * Ручное подключение к пиру по "host:port" (fallback, если mDNS не работает).
     * Возвращает true, если подключение запущено.
     */
    fun connectTo(address: String): Boolean {
        val parts = address.trim().removePrefix("ws://").split(":")
        val host = parts.getOrNull(0)?.trim().orEmpty()
        val port = parts.getOrNull(1)?.trim()?.toIntOrNull() ?: return false
        if (host.isBlank()) return false

        val key = "$host:$port"
        manualJobs[key]?.let { if (it.isActive) return true }

        val peer = PeerInfo(deviceId = "manual-$key", displayName = key, host = host, port = port)
        val outgoing = Channel<String>(Channel.UNLIMITED)
        clientOutgoing[key] = outgoing

        val job = scope.launch {
            var backoff = 1000L
            while (running && isActive) {
                try {
                    httpClient.webSocket("ws://$host:$port/sync") {
                        backoff = 1000L
                        clientOutgoing[key] = outgoing
                        send(Frame.Text(json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "hello", deviceId = deviceId, deviceName = deviceName))))
                        send(Frame.Text(json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "historyRequest", deviceId = deviceId, deviceName = deviceName))))

                        coroutineScope {
                            val sendJob = launch {
                                for (message in outgoing) {
                                    try {
                                        send(Frame.Text(message))
                                    } catch (e: Exception) {
                                        break
                                    }
                                }
                            }
                            val receiveJob = launch {
                                for (frame in incoming) {
                                    if (frame is Frame.Text) {
                                        handleMessage(frame.data.toString(Charsets.UTF_8), peer)
                                    }
                                }
                            }
                            sendJob.join()
                            receiveJob.cancel()
                        }
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    delay(backoff)
                    backoff = (backoff * 2).coerceAtMost(30_000L)
                }
            }
            clientOutgoing.remove(key)
            outgoing.close()
        }
        manualJobs[key] = job
        return true
    }

    /** Отключить MANUAL-пир по "host:port". */
    fun disconnectFrom(address: String) {
        val key = address.trim().removePrefix("ws://")
        manualJobs.remove(key)?.cancel()
        clientOutgoing.remove(key)?.close()
    }

    private fun connectToPeer(peer: PeerInfo) {
        if (peer.deviceId == deviceId) return
        clientJobs[peer.deviceId]?.let { if (it.isActive) return }

        val outgoing = Channel<String>(Channel.UNLIMITED)
        clientOutgoing[peer.deviceId] = outgoing

        val job = scope.launch {
            var backoff = 1000L
            while (running && isActive) {
                try {
                    httpClient.webSocket("ws://${peer.host}:${peer.port}/sync") {
                        backoff = 1000L
                        // Зарегистрировать канал отправки для этой сессии
                        clientOutgoing[peer.deviceId] = outgoing
                        // Представиться и запросить историю
                        send(Frame.Text(json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "hello", deviceId = deviceId, deviceName = deviceName))))
                        send(Frame.Text(json.encodeToString(SyncMessage.serializer(), SyncMessage(type = "historyRequest", deviceId = deviceId, deviceName = deviceName))))

                        // Параллельно: отправка исходящих + чтение входящих
                        coroutineScope {
                            val sendJob = launch {
                                for (message in outgoing) {
                                    try {
                                        send(Frame.Text(message))
                                    } catch (e: Exception) {
                                        break // сессия закрыта
                                    }
                                }
                            }
                            val receiveJob = launch {
                                for (frame in incoming) {
                                    if (frame is Frame.Text) {
                                        handleMessage(frame.data.toString(Charsets.UTF_8), peer)
                                    }
                                }
                            }
                            sendJob.join()
                            receiveJob.cancel()
                        }
                    }
                    // Сессия закрылась — попробуем переподключиться с задержкой
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    delay(backoff)
                    backoff = (backoff * 2).coerceAtMost(30_000L)
                }
            }
            clientOutgoing.remove(peer.deviceId)
            outgoing.close()
            clientJobs.remove(peer.deviceId)
        }
        clientJobs[peer.deviceId] = job
    }

    private suspend fun DefaultClientWebSocketSession.handleMessage(raw: String, peer: PeerInfo) {
        val msg = runCatching {
            json.decodeFromString(SyncMessage.serializer(), raw)
        }.getOrNull() ?: return

        when (msg.type) {
            "hello" -> {
                if (msg.deviceId != deviceId) {
                    addPeer(PeerInfo(msg.deviceId, msg.deviceName, peer.host, peer.port))
                }
            }
            "entry" -> msg.entry?.let { emitIncoming(it) }
            "historyRequest" -> {
                // Пир запросил историю — пока отвечаем пустой заготовкой.
                // Полноценная история будет подключаться через провайдер в Main.kt.
                val response = SyncMessage(type = "historyResponse", deviceId = deviceId, deviceName = deviceName)
                runCatching { send(Frame.Text(json.encodeToString(SyncMessage.serializer(), response))) }
            }
            "historyResponse" -> msg.entries.forEach { emitIncoming(it) }
        }
    }

    private fun sendToPeer(peerId: String, message: String) {
        clientOutgoing[peerId]?.trySend(message)
    }

    //endregion

    //region mDNS

    private fun startMdnsAdvertising(port: Int) {
        scope.launch {
            try {
                // Используем default-биндинг (тот же, что у discovery),
                // чтобы multicast не уходил на другой интерфейс
                val instance = JmDNS.create()
                jmdns = instance

                val props = mapOf(
                    "deviceId" to deviceId,
                    "deviceName" to deviceName,
                    "port" to port.toString(),
                )
                val info = ServiceInfo.create(
                    SERVICE_TYPE,
                    "ClipShare-$deviceId",
                    port,   // port
                    0,      // priority
                    0,      // weight
                    props,
                )
                instance.registerService(info)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun startMdnsDiscovery() {
        scope.launch {
            try {
                val instance = JmDNS.create()
                discoveryJmdns = instance

                instance.addServiceListener(SERVICE_TYPE, object : ServiceListener {
                    override fun serviceAdded(event: ServiceEvent) {
                        // Запросить полную информацию о сервисе
                        instance.requestServiceInfo(event.type, event.name)
                    }

                    override fun serviceRemoved(event: ServiceEvent) {
                        val info = event.info
                        val id = info?.getPropertyString("deviceId")
                        if (id != null) removePeer(id)
                    }

                    override fun serviceResolved(event: ServiceEvent) {
                        val info = event.info ?: return
                        val id = info.getPropertyString("deviceId") ?: return
                        val name = info.getPropertyString("deviceName") ?: id
                        val port = info.port
                        val host = info.hostAddresses.firstOrNull() ?: return
                        if (id != deviceId) {
                            addPeer(PeerInfo(id, name, host, port))
                            connectToPeer(PeerInfo(id, name, host, port))
                        }
                    }
                })
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    //endregion

    //region Пирах и входящим

    private fun addPeer(peer: PeerInfo) {
        if (peer.deviceId == deviceId) return
        val current = _peers.value.toMutableList()
        val idx = current.indexOfFirst { it.deviceId == peer.deviceId }
        if (idx >= 0) current[idx] = peer else current.add(peer)
        _peers.value = current
    }

    private fun removePeer(deviceIdToRemove: String) {
        val current = _peers.value.toMutableList()
        if (current.removeAll { it.deviceId == deviceIdToRemove }) {
            _peers.value = current
        }
        clientJobs.remove(deviceIdToRemove)?.cancel()
        clientOutgoing.remove(deviceIdToRemove)?.close()
    }

    private fun emitIncoming(entry: ClipEntry) {
        if (entry.sourceDeviceId == deviceId) return // игнорируем собственные записи
        _incoming.tryEmit(entry)
    }

    //endregion

    private companion object {
        const val SERVICE_TYPE = "_clipshare._tcp.local."
    }
}

/** Служебное сообщение протокола синхронизации. */
@Serializable
internal data class SyncMessage(
    val type: String,
    val deviceId: String = "",
    val deviceName: String = "",
    val entry: ClipEntry? = null,
    val entries: List<ClipEntry> = emptyList(),
)