package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import javax.jmdns.JmDNS
import kotlin.test.*

/**
 * Интеграционный тест mDNS-обнаружения.
 *
 * ВНИМАНИЕ: требует рабочего mDNS-мультикаста в сети. В окружениях
 * с VPN (utun-интерфейс перехватывает multicast-маршрут к 224.0.0.251)
 * тест не срабатывает — помечен @Ignore, включается на реальном LAN/CI.
 * Транспорт WebSocket проверяется в [DirectWebSocketSyncTest].
 */
class JvmLocalNetworkSyncTest {

    @Ignore("Требует mDNS-мультикаста; не работает при VPN, перехватывающем 224.0.0.251")
    @Test
    fun twoInstancesDiscoverEachOtherAndExchangeEntries() = runBlocking {
        val multicast = isMulticastAvailable()
        println("TEST: multicast available = $multicast")
        if (!multicast) return@runBlocking // окружение без рабочего мультикаста (VPN)

        val scopeA = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val scopeB = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        val a = JvmLocalNetworkSync("device-a", "Device A", scopeA)
        val b = JvmLocalNetworkSync("device-b", "Device B", scopeB)

        try {
            val receivedB = CompletableDeferred<ClipEntry>()
            val collectJobB = scopeB.launch {
                b.incomingEntries().collect { entry ->
                    if (!receivedB.isCompleted) receivedB.complete(entry)
                }
            }

            a.start()
            b.start()

            val entry = ClipEntry(
                contentType = ContentType.TEXT,
                text = "привет из устройства A",
                sourceDeviceId = "device-a",
                sourceDeviceName = "Device A",
                createdAt = System.currentTimeMillis(),
                contentHash = "test-hash-1",
            )

            // Повторяем broadcast, пока не появится соединение (до 30 секунд)
            val deadline = System.currentTimeMillis() + 30_000
            while (System.currentTimeMillis() < deadline && !receivedB.isCompleted) {
                a.broadcast(entry)
                delay(1000)
            }

            val result = withTimeoutOrNull(5_000) { receivedB.await() }
            assertNotNull(result, "Устройство B должно получить запись от устройства A")
            assertEquals("привет из устройства A", result.text)
            assertEquals("device-a", result.sourceDeviceId)

            collectJobB.cancel()
        } finally {
            a.stop()
            b.stop()
            scopeA.cancel()
            scopeB.cancel()
        }
    }

    @Ignore("Требует mDNS-мультикаста; не работает при VPN, перехватывающем 224.0.0.251")
    @Test
    fun discoveredPeersFlowUpdates() = runBlocking {
        if (!isMulticastAvailable()) return@runBlocking // окружение без рабочего мультикаста (VPN)
        if (!isMulticastAvailable()) {
            println("SKIP: mDNS multicast недоступен в этом окружении (VPN?)")
            return@runBlocking
        }

        val scopeA = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val scopeB = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        val a = JvmLocalNetworkSync("device-a", "Device A", scopeA)
        val b = JvmLocalNetworkSync("device-b", "Device B", scopeB)

        try {
            a.start()
            b.start()

            // Ждём появления пиров (mDNS может занять несколько секунд)
            val deadline = System.currentTimeMillis() + 30_000
            var peersB: List<com.clipshare.model.PeerInfo> = emptyList()
            val flow = a.discoveredPeers()
            while (System.currentTimeMillis() < deadline && peersB.isEmpty()) {
                peersB = withTimeoutOrNull(2_000) {
                    flow.first { it.isNotEmpty() }
                } ?: emptyList()
            }

            assertTrue(peersB.isNotEmpty(), "A должен обнаружить B через mDNS")
            assertTrue(peersB.any { it.deviceId == "device-b" })
        } finally {
            a.stop()
            b.stop()
            scopeA.cancel()
            scopeB.cancel()
        }
    }

    /**
     * Проверка доступности mDNS-мультикаста: регистрируем сервис и
     * ждём, пока второй инстанс его не обнаружит (с повторами).
     */
    private suspend fun isMulticastAvailable(): Boolean {
        repeat(3) { attempt ->
            if (probeMulticastOnce()) return true
            delay(1000)
        }
        return false
    }

    private suspend fun probeMulticastOnce(): Boolean {
        return try {
            val j1 = withContext(Dispatchers.IO) { JmDNS.create() }
            val serviceInfo = javax.jmdns.ServiceInfo.create(
                "_clipshare._tcp.local.", "probe-${System.nanoTime()}", 0, 0, 0, emptyMap<String, String>()
            )
            j1.registerService(serviceInfo)

            val j2 = withContext(Dispatchers.IO) { JmDNS.create() }
            val found = CompletableDeferred<Boolean>()
            j2.addServiceListener("_clipshare._tcp.local.", object : javax.jmdns.ServiceListener {
                override fun serviceAdded(event: javax.jmdns.ServiceEvent) {
                    j2.requestServiceInfo(event.type, event.name)
                }
                override fun serviceRemoved(event: javax.jmdns.ServiceEvent) {}
                override fun serviceResolved(event: javax.jmdns.ServiceEvent) {
                    if (!found.isCompleted) found.complete(true)
                }
            })

            val result = withTimeoutOrNull(8_000) { found.await() } ?: false
            j2.close()
            j1.close()
            result
        } catch (e: Exception) {
            false
        }
    }
}