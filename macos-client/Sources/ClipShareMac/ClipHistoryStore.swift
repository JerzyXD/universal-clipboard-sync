import Foundation
import SQLite3

/// Хранилище истории буфера обмена поверх системного SQLite3.
///
/// Аналог SQLDelight-версии: дедупликация по contentHash,
/// полнотекстовый поиск (FTS5, с фолбэком на LIKE), закреплённые записи,
/// теги, лимит истории.
final class ClipHistoryStore {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.clipshare.db", qos: .userInitiated)
    private let lock = NSLock()

    enum StoreError: Error { case open(String), prepare(String) }

    init(path: String) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw StoreError.open(message)
        }
        db = handle
        try migrate()
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: - Schema

    private func migrate() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS clip_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content_type TEXT NOT NULL,
            text TEXT,
            image_path TEXT,
            source_device_id TEXT NOT NULL,
            source_device_name TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            content_hash TEXT NOT NULL,
            pinned INTEGER NOT NULL DEFAULT 0,
            tags TEXT NOT NULL DEFAULT ''
        );
        CREATE UNIQUE INDEX IF NOT EXISTS idx_clip_hash ON clip_entries(content_hash);
        CREATE INDEX IF NOT EXISTS idx_clip_created ON clip_entries(created_at DESC);
        """)

        // FTS5 для полнотекстового поиска (как в JVM-версии).
        // Если FTS5 недоступен в системном SQLite — молча используем LIKE.
        if hasFTS5 {
            try? exec("""
            CREATE VIRTUAL TABLE IF NOT EXISTS clip_entries_fts USING fts5(
                text, content='clip_entries', content_rowid='id'
            );
            CREATE TRIGGER IF NOT EXISTS clip_ai AFTER INSERT ON clip_entries BEGIN
                INSERT INTO clip_entries_fts(rowid, text) VALUES (new.id, COALESCE(new.text, ''));
            END;
            CREATE TRIGGER IF NOT EXISTS clip_ad AFTER DELETE ON clip_entries BEGIN
                INSERT INTO clip_entries_fts(clip_entries_fts, rowid, text) VALUES ('delete', old.id, COALESCE(old.text, ''));
            END;
            """)
        }
    }

    private var hasFTS5: Bool = false

    // MARK: - Low-level

    private func exec(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard let db else { throw StoreError.open("closed") }
        var errorMessage: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorMessage) != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(errorMessage)
            throw StoreError.prepare(message)
        }
    }

    /// Выполняет запрос с привязкой параметров и возвращает строки.
    /// Каждая строка — массив колонок (TEXT как String?, INTEGER как Int64).
    private func query(_ sql: String, _ bind: (OpaquePointer) -> Void) -> [[SQLValue]] {
        lock.lock(); defer { lock.unlock() }
        guard let db else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        guard let statement else { return [] }
        bind(statement)

        var rows: [[SQLValue]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let count = sqlite3_column_count(statement)
            var row: [SQLValue] = []
            row.reserveCapacity(Int(count))
            for i in 0..<count {
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER:
                    row.append(.integer(sqlite3_column_int64(statement, i)))
                case SQLITE_TEXT:
                    row.append(.text(String(cString: sqlite3_column_text(statement, i))))
                case SQLITE_NULL:
                    row.append(.null)
                default:
                    row.append(.null)
                }
            }
            rows.append(row)
        }
        return rows
    }

    enum SQLValue {
        case integer(Int64)
        case text(String)
        case null

        var asInt: Int64 { if case .integer(let v) = self { return v }; return 0 }
        var asText: String? { if case .text(let v) = self { return v }; return nil }
    }

    private func bindText(_ statement: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    // MARK: - Public API

    /// Добавить запись. Возвращает id или nil, если дубликат (по хешу).
    /// Атомарно: проверка + вставка в одной транзакции, чтобы избежать гонки
    /// при одновременных вставках из разных очередей.
    @discardableResult
    func addEntry(_ entry: ClipEntry) -> Int64? {
        let sql = """
        INSERT OR IGNORE INTO clip_entries
            (content_type, text, image_path, source_device_id, source_device_name,
             created_at, content_hash, pinned, tags)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }
        bindText(statement, 1, entry.contentType.rawValue)
        bindText(statement, 2, entry.text)
        bindText(statement, 3, entry.imagePath)
        bindText(statement, 4, entry.sourceDeviceId)
        bindText(statement, 5, entry.sourceDeviceName)
        sqlite3_bind_int64(statement, 6, entry.createdAt)
        bindText(statement, 7, entry.contentHash)
        sqlite3_bind_int64(statement, 8, entry.pinned ? 1 : 0)
        bindText(statement, 9, entry.tags.joined(separator: ","))
        if sqlite3_step(statement) == SQLITE_DONE {
            // sqlite3_changes вернёт 1 если вставили, 0 если INSERT OR IGNORE пропускает дубликат
            let inserted = sqlite3_changes(db)
            return inserted > 0 ? sqlite3_last_insert_rowid(db) : nil
        }
        return nil
    }

    func existsByHash(_ hash: String) -> Bool {
        let rows = query("SELECT 1 FROM clip_entries WHERE content_hash = ? LIMIT 1") { stmt in
            bindText(stmt, 1, hash)
        }
        return !rows.isEmpty
    }

    /// История: закреплённые сверху, затем по времени (новые первыми).
    func history(limit: Int? = nil, offset: Int = 0) -> [ClipEntry] {
        let sql: String
        if limit != nil {
            sql = "SELECT * FROM clip_entries ORDER BY pinned DESC, created_at DESC LIMIT ? OFFSET ?"
        } else {
            sql = "SELECT * FROM clip_entries ORDER BY pinned DESC, created_at DESC"
        }
        return query(sql) { stmt in
            if let limit {
                sqlite3_bind_int64(stmt, 1, Int64(limit))
                sqlite3_bind_int64(stmt, 2, Int64(offset))
            }
        }.map(rowToEntry)
    }

    /// Полнотекстовый поиск (FTS5, фолбэк — LIKE). Пустой запрос = вся история.
    func search(_ text: String, limit: Int = 50) -> [ClipEntry] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return history(limit: limit) }

        if hasFTS5 {
            // Экранируем кавычки и оборачиваем каждый токен, как sanitizeFtsQuery в JVM-версии.
            let tokens = trimmed.split(separator: " ").map { token -> String in
                "\"" + token.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            let ftsQuery = tokens.joined(separator: " ")
            let sql = """
            SELECT e.* FROM clip_entries e
            JOIN clip_entries_fts f ON f.rowid = e.id
            WHERE clip_entries_fts MATCH ?
            ORDER BY e.pinned DESC, e.created_at DESC LIMIT ?
            """
            let rows = query(sql) { stmt in
                bindText(stmt, 1, ftsQuery)
                sqlite3_bind_int64(stmt, 2, Int64(limit))
            }
            if !rows.isEmpty { return rows.map(rowToEntry) }
        }

        // Фолбэк: регистронезависимый LIKE.
        let pattern = "%\(trimmed.replacingOccurrences(of: "%", with: "\\%"))%"
        let sql = """
        SELECT * FROM clip_entries
        WHERE text LIKE ? ESCAPE '\\'
        ORDER BY pinned DESC, created_at DESC LIMIT ?
        """
        return query(sql) { stmt in
            bindText(stmt, 1, pattern)
            sqlite3_bind_int64(stmt, 2, Int64(limit))
        }.map(rowToEntry)
    }

    func delete(id: Int64) {
        _ = query("DELETE FROM clip_entries WHERE id = ?") { stmt in
            sqlite3_bind_int64(stmt, 1, id)
        }
    }

    func setPinned(id: Int64, pinned: Bool) {
        _ = query("UPDATE clip_entries SET pinned = ? WHERE id = ?") { stmt in
            sqlite3_bind_int64(stmt, 1, pinned ? 1 : 0)
            sqlite3_bind_int64(stmt, 2, id)
        }
    }

    /// Переименовать все записи, созданные этим устройством (при смене имени в настройках).
    func renameDevice(deviceId: String, to newName: String) {
        _ = query("UPDATE clip_entries SET source_device_name = ? WHERE source_device_id = ?") { stmt in
            bindText(stmt, 1, newName)
            bindText(stmt, 2, deviceId)
        }
    }

    /// Обрезать историю до maxEntries (0 = безлимит), оставляя закреплённые и свежие.
    func trimToLimit(_ maxEntries: Int) {
        guard maxEntries > 0 else { return }
        _ = query("""
        DELETE FROM clip_entries WHERE id NOT IN (
            SELECT id FROM clip_entries ORDER BY pinned DESC, created_at DESC LIMIT ?
        )
        """) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(maxEntries))
        }
    }

    func count() -> Int {
        Int(query("SELECT COUNT(*) FROM clip_entries") { _ in }.first?.first?.asInt ?? 0)
    }

    private func rowToEntry(_ row: [SQLValue]) -> ClipEntry {
        ClipEntry(
            id: row.count > 0 ? row[0].asInt : 0,
            contentType: ContentType(rawValue: row.count > 1 ? (row[1].asText ?? "TEXT") : "TEXT") ?? .text,
            text: row.count > 2 ? row[2].asText : nil,
            imagePath: row.count > 3 ? row[3].asText : nil,
            sourceDeviceId: row.count > 4 ? (row[4].asText ?? "") : "",
            sourceDeviceName: row.count > 5 ? (row[5].asText ?? "") : "",
            createdAt: row.count > 6 ? row[6].asInt : 0,
            contentHash: row.count > 7 ? (row[7].asText ?? "") : "",
            pinned: row.count > 8 ? row[8].asInt == 1 : false,
            tags: (row.count > 9 ? (row[9].asText ?? "") : "")
                .split(separator: ",").map(String.init).filter { !$0.isEmpty }
        )
    }
}
