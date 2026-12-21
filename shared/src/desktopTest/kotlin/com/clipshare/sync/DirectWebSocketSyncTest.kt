package com.clipshare.sync

import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import kotlinx.coroutines.*
import kotlin.test.*

/**
 * Тест прямой WebSocket-синхронизации между двумя экземплярами
 * [JvmLocalNetworkSync] в одном процессе (mDNS может быть заблокирован
 * VPN/фаерволом, поэтому проверяем транспорт напрямую через connectTo).
 */
class DirectWebSocketSyncTest {

    @Test
    fun twoInstancesExchangeEntriesOverWebSocket() = runBlocking {
        val scopeA = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val scopeB = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        val a = JvmLocalNetworkSync("device-a", "Device A", scopeA)
        val b = JvmLocalNetworkSync("device-b", "Device B", scopeB)

        try {
            a.start()
            b.start()
            // Ждём запуска серверов
            delay(2000)

            val portA = a.serverPort
            val portB = b.serverPort
            assertTrue(portA > 0, "Сервер A должен запуститься на случайном порту, но порт=$portA")
            assertTrue(portB > 0, "Сервер B должен запуститься на случайном порту, но порт=$portB")
            assertNotEquals(portA, portB, "Порты должны различаться")

            val receivedByB = CompletableDeferred<ClipEntry>()
            val collectJob = scopeB.launch {
                b.incomingEntries().collect { entry ->
                    if (!receivedByB.isCompleted) receivedByB.complete(entry)
                }
            }

            val connected = b.connectTo("127.0.0.1:$portA")
            assertTrue(connected, "Ручное подключение B -> A должно запуститься")

            val entry = ClipEntry(
                contentType = ContentType.TEXT,
                text = "secret message",
                sourceDeviceId = "device-a",
                sourceDeviceName = "Device A",
                createdAt = System.currentTimeMillis(),
                contentHash = "hash-direct-1",
            )

            // Ждём соединения и отправляем запись с A на B
            val deadline = System.currentTimeMillis() + 20_000
            while (System.currentTimeMillis() < deadline && !receivedByB.isCompleted) {
                a.broadcast(entry)
                delay(500)
            }

            val result = withTimeoutOrNull(5_000) { receivedByB.await() }
            assertNotNull(result, "B должен получить запись от A через WebSocket")
            assertEquals("secret message", result.text)
            assertEquals("device-a", result.sourceDeviceId)

            collectJob.cancel()
        } finally {
            a.stop()
            b.stop()
            scopeA.cancel()
            scopeB.cancel()
        }
    }
}