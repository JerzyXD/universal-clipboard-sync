using System.Security.Cryptography;
using System.Text;
using System.Windows;
using ClipShare.Models;

namespace ClipShare.Services;

/// <summary>
/// Монитор системного буфера обмена (Windows Clipboard).
/// Опрос через Clipboard.GetText() с интервалом 500 мс.
/// </summary>
public class ClipboardMonitor : IDisposable
{
    /// <summary>
    /// Вызывается при обнаружении новой записи. Работает на фоне.
    /// </summary>
    public event Action<ClipEntry>? OnNewText;

    private System.Windows.Threading.DispatcherTimer? _timer;
    private string _lastHash = string.Empty;
    private readonly object _lock = new();
    private bool _disposed;

    public void Start(TimeSpan? pollInterval = null)
    {
        Stop();
        
        // Захватить текущее состояние, чтобы не импортировать старое при старте
        _lastHash = GetCurrentTextHash();

        _timer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = pollInterval ?? TimeSpan.FromMilliseconds(500)
        };
        _timer.Tick += (s, e) => CheckClipboard();
        _timer.Start();
    }

    public void Stop()
    {
        if (_timer != null)
        {
            _timer.Stop();
            _timer = null;
        }
    }

    /// <summary>
    /// Скопировать текст в системный буфер (с подавлением эха в мониторинг).
    /// </summary>
    public void CopyToClipboard(string text)
    {
        lock (_lock)
        {
            _lastHash = Sha256Hex(text); // подавить эхо своей же записи
        }

        try
        {
            Clipboard.SetText(text);
        }
        catch
        {
            // Clipboard может быть занят другим приложением — проигнорируем
        }
    }

    private string GetCurrentTextHash()
    {
        try
        {
            if (Clipboard.ContainsText())
            {
                var text = Clipboard.GetText();
                if (!string.IsNullOrEmpty(text))
                    return Sha256Hex(text);
            }
        }
        catch
        {
            // Clipboard может быть занят — вернём пустую строку
        }
        return string.Empty;
    }

    private void CheckClipboard()
    {
        if (_disposed) return;

        string? text = null;
        try
        {
            if (Clipboard.ContainsText())
            {
                text = Clipboard.GetText();
            }
        }
        catch
        {
            // Clipboard может быть занят другим приложением
            return;
        }

        if (string.IsNullOrEmpty(text)) return;

        var hash = Sha256Hex(text);
        
        bool changed;
        lock (_lock)
        {
            changed = hash != _lastHash;
            if (changed) _lastHash = hash;
        }

        if (!changed) return;

        var entry = new ClipEntry
        {
            ContentType = "TEXT",
            Text = text,
            SourceDeviceId = string.Empty, // заполнится в AppContext
            SourceDeviceName = string.Empty,
            CreatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
            ContentHash = hash
        };

        OnNewText?.Invoke(entry);
    }

    private static string Sha256Hex(string input)
    {
        var bytes = Encoding.UTF8.GetBytes(input);
        var hash = SHA256.HashData(bytes);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    public void Dispose()
    {
        if (!_disposed)
        {
            _disposed = true;
            Stop();
        }
    }
}
