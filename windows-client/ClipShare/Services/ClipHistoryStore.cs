using System.IO;
using ClipShare.Models;
using Microsoft.Data.Sqlite;

namespace ClipShare.Services;

/// <summary>
/// Хранилище истории буфера обмена поверх SQLite.
/// Аналог Swift-версии (ClipHistoryStore): дедупликация по contentHash,
/// полнотекстовый поиск (FTS5 с фолбэком на LIKE), закреплённые записи.
/// </summary>
public class ClipHistoryStore : IDisposable
{
    private readonly SqliteConnection _connection;
    private readonly object _lock = new();
    private readonly bool _hasFts5;

    public ClipHistoryStore(string databasePath)
    {
        var connectionString = $"Data Source={databasePath}";
        _connection = new SqliteConnection(connectionString);
        _connection.Open();
        
        // Проверяем поддержку FTS5
        _hasFts5 = CheckFts5Support();
        
        Migrate();
    }

    private bool CheckFts5Support()
    {
        try
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "CREATE VIRTUAL TABLE IF NOT EXISTS test_fts USING fts5(content)";
            cmd.ExecuteNonQuery();
            using var drop = _connection.CreateCommand();
            drop.CommandText = "DROP TABLE IF EXISTS test_fts";
            drop.ExecuteNonQuery();
            return true;
        }
        catch
        {
            return false;
        }
    }

    private void Migrate()
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = @"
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
            ";
            cmd.ExecuteNonQuery();

            if (_hasFts5)
            {
                try
                {
                    cmd.CommandText = @"
                        CREATE VIRTUAL TABLE IF NOT EXISTS clip_entries_fts USING fts5(
                            text, content='clip_entries', content_rowid='id'
                        );
                        CREATE TRIGGER IF NOT EXISTS clip_ai AFTER INSERT ON clip_entries BEGIN
                            INSERT INTO clip_entries_fts(rowid, text) VALUES (new.id, COALESCE(new.text, ''));
                        END;
                        CREATE TRIGGER IF NOT EXISTS clip_ad AFTER DELETE ON clip_entries BEGIN
                            INSERT INTO clip_entries_fts(clip_entries_fts, rowid, text) 
                            VALUES ('delete', old.id, COALESCE(old.text, ''));
                        END;
                    ";
                    cmd.ExecuteNonQuery();
                }
                catch
                {
                    // FTS5 не критичен — будет фолбэк на LIKE
                }
            }
        }
    }

    /// <summary>
    /// Добавить запись. Возвращает id или null, если дубликат (по хешу).
    /// Атомарно: INSERT OR IGNORE предотвращает race condition.
    /// </summary>
    public long? AddEntry(ClipEntry entry)
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = @"
                INSERT OR IGNORE INTO clip_entries
                    (content_type, text, image_path, source_device_id, source_device_name,
                     created_at, content_hash, pinned, tags)
                VALUES ($contentType, $text, $imagePath, $sourceDeviceId, $sourceDeviceName,
                        $createdAt, $contentHash, $pinned, $tags);
            ";
            cmd.Parameters.AddWithValue("$contentType", entry.ContentType);
            cmd.Parameters.AddWithValue("$text", (object?)entry.Text ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$imagePath", (object?)entry.ImagePath ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$sourceDeviceId", entry.SourceDeviceId);
            cmd.Parameters.AddWithValue("$sourceDeviceName", entry.SourceDeviceName);
            cmd.Parameters.AddWithValue("$createdAt", entry.CreatedAt);
            cmd.Parameters.AddWithValue("$contentHash", entry.ContentHash);
            cmd.Parameters.AddWithValue("$pinned", entry.Pinned ? 1 : 0);
            cmd.Parameters.AddWithValue("$tags", string.Join(",", entry.Tags));

            var changes = cmd.ExecuteNonQuery();
            if (changes > 0)
            {
                // Получить last_insert_rowid через отдельный запрос
                using var idCmd = _connection.CreateCommand();
                idCmd.CommandText = "SELECT last_insert_rowid()";
                var result = idCmd.ExecuteScalar();
                return result != null ? Convert.ToInt64(result) : null;
            }
            return null;
        }
    }

    /// <summary>
    /// История: закреплённые сверху, затем по времени (новые первыми).
    /// </summary>
    public List<ClipEntry> GetHistory(int? limit = null, int offset = 0)
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = limit.HasValue
                ? "SELECT * FROM clip_entries ORDER BY pinned DESC, created_at DESC LIMIT $limit OFFSET $offset"
                : "SELECT * FROM clip_entries ORDER BY pinned DESC, created_at DESC";

            if (limit.HasValue)
            {
                cmd.Parameters.AddWithValue("$limit", limit.Value);
                cmd.Parameters.AddWithValue("$offset", offset);
            }

            return ReadEntries(cmd);
        }
    }

    /// <summary>
    /// Полнотекстовый поиск (FTS5, фолбэк — LIKE). Пустой запрос = вся история.
    /// </summary>
    public List<ClipEntry> Search(string query, int limit = 50)
    {
        var trimmed = query?.Trim() ?? string.Empty;
        if (string.IsNullOrEmpty(trimmed))
            return GetHistory(limit);

        if (_hasFts5)
        {
            try
            {
                // Экранируем кавычки и оборачиваем каждый токен
                var tokens = trimmed.Split(' ', StringSplitOptions.RemoveEmptyEntries)
                    .Select(token => $"\"{token.Replace("\"", "\"\"")}\"");
                var ftsQuery = string.Join(" ", tokens);

                lock (_lock)
                {
                    using var cmd = _connection.CreateCommand();
                    cmd.CommandText = @"
                        SELECT e.* FROM clip_entries e
                        JOIN clip_entries_fts f ON f.rowid = e.id
                        WHERE clip_entries_fts MATCH $query
                        ORDER BY e.pinned DESC, e.created_at DESC LIMIT $limit
                    ";
                    cmd.Parameters.AddWithValue("$query", ftsQuery);
                    cmd.Parameters.AddWithValue("$limit", limit);

                    var results = ReadEntries(cmd);
                    if (results.Count > 0)
                        return results;
                }
            }
            catch
            {
                // FTS5 ошибка — фолбэк на LIKE
            }
        }

        // Фолбэк: регистронезависимый LIKE
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = @"
                SELECT * FROM clip_entries
                WHERE text LIKE $pattern ESCAPE '\'
                ORDER BY pinned DESC, created_at DESC LIMIT $limit
            ";
            var escaped = trimmed.Replace("%", "\\%").Replace("_", "\\_");
            cmd.Parameters.AddWithValue("$pattern", $"%{escaped}%");
            cmd.Parameters.AddWithValue("$limit", limit);

            return ReadEntries(cmd);
        }
    }

    public void Delete(long id)
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "DELETE FROM clip_entries WHERE id = $id";
            cmd.Parameters.AddWithValue("$id", id);
            cmd.ExecuteNonQuery();
        }
    }

    public void SetPinned(long id, bool pinned)
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "UPDATE clip_entries SET pinned = $pinned WHERE id = $id";
            cmd.Parameters.AddWithValue("$pinned", pinned ? 1 : 0);
            cmd.Parameters.AddWithValue("$id", id);
            cmd.ExecuteNonQuery();
        }
    }

    public void RenameDevice(string deviceId, string newName)
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "UPDATE clip_entries SET source_device_name = $name WHERE source_device_id = $deviceId";
            cmd.Parameters.AddWithValue("$name", newName);
            cmd.Parameters.AddWithValue("$deviceId", deviceId);
            cmd.ExecuteNonQuery();
        }
    }

    public void TrimToLimit(int maxEntries)
    {
        if (maxEntries <= 0) return;

        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = @"
                DELETE FROM clip_entries WHERE id NOT IN (
                    SELECT id FROM clip_entries 
                    ORDER BY pinned DESC, created_at DESC LIMIT $limit
                )
            ";
            cmd.Parameters.AddWithValue("$limit", maxEntries);
            cmd.ExecuteNonQuery();
        }
    }

    public int Count()
    {
        lock (_lock)
        {
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "SELECT COUNT(*) FROM clip_entries";
            var result = cmd.ExecuteScalar();
            return result != null ? Convert.ToInt32(result) : 0;
        }
    }

    private List<ClipEntry> ReadEntries(SqliteCommand cmd)
    {
        var entries = new List<ClipEntry>();
        using var reader = cmd.ExecuteReader();
        
        while (reader.Read())
        {
            entries.Add(new ClipEntry
            {
                Id = reader.GetInt64(0),
                ContentType = reader.IsDBNull(1) ? "TEXT" : reader.GetString(1),
                Text = reader.IsDBNull(2) ? null : reader.GetString(2),
                ImagePath = reader.IsDBNull(3) ? null : reader.GetString(3),
                SourceDeviceId = reader.IsDBNull(4) ? string.Empty : reader.GetString(4),
                SourceDeviceName = reader.IsDBNull(5) ? string.Empty : reader.GetString(5),
                CreatedAt = reader.GetInt64(6),
                ContentHash = reader.IsDBNull(7) ? string.Empty : reader.GetString(7),
                Pinned = !reader.IsDBNull(8) && reader.GetInt32(8) == 1,
                Tags = (reader.IsDBNull(9) ? string.Empty : reader.GetString(9))
                    .Split(',', StringSplitOptions.RemoveEmptyEntries)
                    .ToList()
            });
        }
        
        return entries;
    }

    public void Dispose()
    {
        _connection?.Dispose();
    }
}
