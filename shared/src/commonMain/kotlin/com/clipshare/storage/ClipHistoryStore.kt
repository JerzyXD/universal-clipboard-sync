package com.clipshare.storage

import com.clipshare.db.ClipHistoryDatabase
import com.clipshare.db.ClipHistoryQueries
import com.clipshare.model.ClipEntry
import com.clipshare.model.ContentType
import app.cash.sqldelight.db.SqlDriver
import com.clipshare.db.ClipEntry as DbClipEntry

/**
 * Хранилище истории буфера обмена.
 * Реализация через SQLDelight (SQLite).
 */
class ClipHistoryStore(private val database: ClipHistoryDatabase) {

    private val queries: ClipHistoryQueries by lazy { database.clipHistoryQueries }

    fun addEntry(entry: ClipEntry): Long {
        // Дедупликация: не сохраняем записи с тем же хешем
        if (existsByHash(entry.contentHash)) return -1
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

    /** Проверить, есть ли уже запись с таким хешем (для дедупликации). */
    fun existsByHash(hash: String): Boolean =
        queries.existsByHash(hash).executeAsOne()

    fun getHistory(limit: Int? = null, offset: Long = 0): List<ClipEntry> {
        val query = if (limit != null) {
            queries.selectAll(limit.toLong(), offset)
        } else {
            queries.selectAll(Long.MAX_VALUE, offset)
        }
        return query.executeAsList().map { row -> row.toModel() }
    }

    /** Полнотекстовый поиск через FTS5. Пустой запрос = вся история. */
    fun search(query: String, limit: Int = 50): List<ClipEntry> {
        val sanitized = sanitizeFtsQuery(query)
        if (sanitized.isNullOrBlank()) return getHistory(limit)
        return runCatching {
            queries.search(sanitized, limit.toLong()).executeAsList().map { row -> row.toModel() }
        }.getOrDefault(emptyList())
    }

    /** Приводит пользовательский запрос к безопасному FTS5-синтаксису. */
    private fun sanitizeFtsQuery(query: String): String? {
        val tokens = query.split(Regex("\\s+")).filter { it.isNotBlank() }
        if (tokens.isEmpty()) return null
        return tokens.joinToString(" ") { token -> "\"" + token.replace("\"", "\"\"") + "\"" }
    }

    private fun DbClipEntry.toModel(): ClipEntry = ClipEntry(
        id = id,
        contentType = ContentType.valueOf(contentType),
        text = text,
        imagePath = imagePath,
        sourceDeviceId = sourceDeviceId,
        sourceDeviceName = sourceDeviceName,
        createdAt = createdAt,
        contentHash = contentHash,
        pinned = pinned == 1L,
        tags = tags.split(",").filter { it.isNotBlank() }
    )

    fun delete(id: Long) {
        database.transaction {
            queries.delete(id)
        }
    }

    fun pin(id: Long, pinned: Boolean) {
        database.transaction {
            queries.updatePinned(if (pinned) 1L else 0L, id)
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