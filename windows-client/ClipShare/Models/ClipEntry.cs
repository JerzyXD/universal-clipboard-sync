using System.Text.Json.Serialization;

namespace ClipShare.Models;

/// <summary>
/// Единая модель записи буфера обмена.
/// Совместима с macOS-клиентом (Swift): те же поля и JSON-ключи.
/// </summary>
public class ClipEntry
{
    [JsonPropertyName("id")]
    public long Id { get; set; }

    [JsonPropertyName("contentType")]
    public string ContentType { get; set; } = "TEXT";

    [JsonPropertyName("text")]
    public string? Text { get; set; }

    [JsonPropertyName("imagePath")]
    public string? ImagePath { get; set; }

    [JsonPropertyName("sourceDeviceId")]
    public string SourceDeviceId { get; set; } = string.Empty;

    [JsonPropertyName("sourceDeviceName")]
    public string SourceDeviceName { get; set; } = string.Empty;

    /// <summary>Epoch milliseconds</summary>
    [JsonPropertyName("createdAt")]
    public long CreatedAt { get; set; }

    [JsonPropertyName("contentHash")]
    public string ContentHash { get; set; } = string.Empty;

    [JsonPropertyName("pinned")]
    public bool Pinned { get; set; }

    [JsonPropertyName("tags")]
    public List<string> Tags { get; set; } = new();
}

/// <summary>
/// Информация об обнаруженном пире в локальной сети.
/// </summary>
public class PeerInfo
{
    public string DeviceId { get; set; } = string.Empty;
    public string DisplayName { get; set; } = string.Empty;
    public string Host { get; set; } = string.Empty;
    public int Port { get; set; }

    public string Id => DeviceId;
}

/// <summary>
/// Служебное сообщение протокола синхронизации (совместимо с macOS-клиентом).
/// </summary>
public class SyncMessage
{
    [JsonPropertyName("type")]
    public string Type { get; set; } = string.Empty;

    [JsonPropertyName("deviceId")]
    public string DeviceId { get; set; } = string.Empty;

    [JsonPropertyName("deviceName")]
    public string DeviceName { get; set; } = string.Empty;

    [JsonPropertyName("entry")]
    public ClipEntry? Entry { get; set; }

    [JsonPropertyName("entries")]
    public List<ClipEntry> Entries { get; set; } = new();

    /// <summary>TCP-порт, на котором слушает отправитель (0 если неизвестен).</summary>
    [JsonPropertyName("port")]
    public int Port { get; set; }
}
