package com.clipshare.storage

import com.clipshare.db.ClipHistoryDatabase
import com.clipshare.db.ClipHistoryQueries
import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import app.cash.sqldelight.db.SqlDriver

/**
 * Хранилище истории буфера обмена.
 * Реализация через SQLDelight (SQLite).
 */
class ClipHistoryStore(private val database: ClipHistoryDatabase) {

    private val queries: ClipHistoryQueries by lazy { database.clipHistoryQueries }

    fun addEntry(entry: ClipEntry): Long {
        database.transaction {
            queries.insert(
                contentType = entry.contentType.name,
                text = entry.text,
                imagePath = entry.imagePath,
                sourceDeviceId = entry.sourceDeviceId,
                sourceDeviceName = entry.sourceDeviceName,
                createdAt = entry.createdAt,
                contentHash = entry.contentHash,
                pinned = if (entry.pinned) 1L else 0L,
                tags = entry.tags.joinToString(",")
            )
        }
        return queries.lastInsertedRowId().executeAsOne()
    }

    fun getHistory(limit: Int? = null, offset: Long = 0): List<ClipEntry> {
        val query = if (limit != null) {
            queries.selectAll(limit.toLong(), offset)
        } else {
            // TODO: handle unlimited case
            queries.selectAll(1000L, 0L)
        }
        return query.executeAsList().map { row ->
            ClipEntry(
                id = row.id,
                contentType = ContentType.valueOf(row.contentType),
                text = row.text,
                imagePath = row.imagePath,
                sourceDeviceId = row.sourceDeviceId,
                sourceDeviceName = row.sourceDeviceName,
                createdAt = row.createdAt,
                contentHash = row.contentHash,
                pinned = row.pinned == 1L,
                tags = row.tags.split(",").filter { it.isNotBlank() }
            )
        }
    }

    fun search(query: String, limit: Int = 50): List<ClipEntry> {
        // TODO: Implement FTS search when available
        return emptyList()
    }

    fun delete(id: Long) {
        database.transaction {
            queries.delete(id)
        }
    }

    fun pin(id: Long, pinned: Boolean) {
        database.transaction {
            queries.updatePinned(id, if (pinned) 1L else 0L)
        }
    }

    fun trimToLimit(maxEntries: Int) {
        if (maxEntries <= 0) return // безлимит
        database.transaction {
            queries.trimToLimit(maxEntries.toLong())
        }
    }

    fun close() {
        // SQLDelight manages driver lifecycle
    }
}