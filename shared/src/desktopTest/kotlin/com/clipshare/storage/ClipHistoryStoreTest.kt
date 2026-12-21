package com.clipshare.storage

import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import com.clipshare.db.ClipHistoryDatabase
import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import kotlin.test.*

/** Тесты хранилища истории: дедупликация, поиск FTS, лимиты. */
class ClipHistoryStoreTest {

    private fun createStore(): ClipHistoryStore {
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        ClipHistoryDatabase.Schema.create(driver)
        return ClipHistoryStore(ClipHistoryDatabase(driver))
    }

    private fun entry(text: String, hash: String = text.hashCode().toString()): ClipEntry = ClipEntry(
        contentType = ContentType.TEXT,
        text = text,
        sourceDeviceId = "device-1",
        sourceDeviceName = "Device 1",
        createdAt = System.currentTimeMillis(),
        contentHash = hash,
    )

    @Test
    fun addEntryAndReadBack() {
        val store = createStore()
        val id = store.addEntry(entry("hello world", "hash-1"))
        assertTrue(id > 0, "addEntry должен вернуть id > 0")

        val history = store.getHistory()
        assertEquals(1, history.size)
        assertEquals("hello world", history[0].text)
    }

    @Test
    fun duplicateEntriesAreRejected() {
        val store = createStore()
        val id1 = store.addEntry(entry("same content", "hash-dup"))
        val id2 = store.addEntry(entry("same content", "hash-dup"))
        assertEquals(-1L, id2, "Дубликат с тем же хешем не должен сохраняться")
        assertEquals(1, store.getHistory().size)
    }

    @Test
    fun ftsSearchFindsEntries() {
        val store = createStore()
        store.addEntry(entry("kotlin multiplatform", "h-1"))
        store.addEntry(entry("compose desktop ui", "h-2"))
        store.addEntry(entry("ktor websocket sync", "h-3"))

        val results = store.search("kotlin")
        assertEquals(1, results.size)
        assertEquals("kotlin multiplatform", results[0].text)
    }

    @Test
    fun ftsSearchWithSpecialCharactersDoesNotCrash() {
        val store = createStore()
        store.addEntry(entry("test entry", "h-1"))
        // Не должен бросать исключение даже на мусорном запросе
        val results = store.search("\" OR 1=1 --")
        assertNotNull(results)
    }

    @Test
    fun trimToLimitKeepsNewest() {
        val store = createStore()
        repeat(10) { i ->
            store.addEntry(entry("entry $i", "hash-$i"))
        }
        assertEquals(10, store.getHistory().size)

        store.trimToLimit(5)
        val trimmed = store.getHistory()
        assertEquals(5, trimmed.size)
        // Должны остаться самые свежие
        assertTrue(trimmed.any { it.text == "entry 9" })
    }

    @Test
    fun deleteAndPin() {
        val store = createStore()
        val id = store.addEntry(entry("to delete", "h-del"))
        assertEquals(1, store.getHistory().size)

        store.delete(id)
        assertEquals(0, store.getHistory().size)

        val id2 = store.addEntry(entry("to pin", "h-pin"))
        store.pin(id2, true)
        assertTrue(store.getHistory()[0].pinned)
    }
}