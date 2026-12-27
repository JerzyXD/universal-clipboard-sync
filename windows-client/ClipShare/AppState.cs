using System.IO;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using ClipShare.Models;
using ClipShare.Services;
using WpfApplication = System.Windows.Application;

namespace ClipShare;

/// <summary>
/// Глобальное состояние приложения: история, пиры, поиск.
/// </summary>
public class AppState : INotifyPropertyChanged
{
    private readonly ClipHistoryStore _store;
    private readonly ClipboardMonitor _clipboard;
    private readonly SyncEngine _sync;
    private readonly SettingsStore _settings;

    private ObservableCollection<ClipEntry> _history = new();
    private ObservableCollection<PeerInfo> _peers = new();
    private string _searchText = string.Empty;
    private string _statusMessage = string.Empty;

    public event PropertyChangedEventHandler? PropertyChanged;

    public ObservableCollection<ClipEntry> History
    {
        get => _history;
        set
        {
            _history = value;
            OnPropertyChanged();
        }
    }

    public ObservableCollection<PeerInfo> Peers
    {
        get => _peers;
        set
        {
            _peers = value;
            OnPropertyChanged();
        }
    }

    public string SearchText
    {
        get => _searchText;
        set
        {
            _searchText = value;
            OnPropertyChanged();
            ReloadHistory();
        }
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set
        {
            _statusMessage = value;
            OnPropertyChanged();
        }
    }

    public SettingsStore Settings => _settings;

    /// <summary>Локальный адрес этого устройства (host:port) для ручного подключения.</summary>
    public string LocalAddress => _sync.LocalAddress;

    public AppState()
    {
        _settings = SettingsStore.Shared;

        // База данных: %APPDATA%\ClipShare\history.db
        var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        var dbDir = Path.Combine(appData, "ClipShare");
        Directory.CreateDirectory(dbDir);

        var dbPath = Path.Combine(dbDir, "history.db");
        _store = new ClipHistoryStore(dbPath);
        _clipboard = new ClipboardMonitor();
        _sync = new SyncEngine(_settings);

        // Монитор буфера: новая запись -> БД + broadcast пирам
        _clipboard.OnNewText += entry =>
        {
            entry.SourceDeviceId = _settings.DeviceId;
            entry.SourceDeviceName = _settings.DeviceName;

            var id = _store.AddEntry(entry);
            if (id.HasValue)
            {
                _ = _sync.BroadcastAsync(entry);
                // Обновить UI через Dispatcher (на всякий случай)
                WpfApplication.Current?.Dispatcher.BeginInvoke(new Action(ReloadHistory));
            }
            else
            {
                // Дубликат — не добавили, но можно показать в статусе
                WpfApplication.Current?.Dispatcher.BeginInvoke(new Action(() => StatusMessage = "Дубликат пропущен"));
            }
        };

        // Входящие записи с других устройств
        _sync.OnIncomingEntry += entry =>
        {
            var id = _store.AddEntry(entry);
            if (id.HasValue)
            {
                WpfApplication.Current?.Dispatcher.Invoke(ReloadHistory);
            }
        };

        // Обнаруженные пиры
        _sync.OnPeersChanged += peers =>
        {
            WpfApplication.Current?.Dispatcher.Invoke(() =>
            {
                Peers.Clear();
                foreach (var peer in peers)
                {
                    Peers.Add(peer);
                }
            });
        };

        // Ошибки синхронизации
        _sync.OnError += message =>
        {
            WpfApplication.Current?.Dispatcher.Invoke(() => StatusMessage = message);
        };

        // Провайдер истории для ответа на historyRequest от пиров
        _sync.HistoryProvider = () =>
        {
            var limit = _settings.MaxHistoryEntries > 0 ? _settings.MaxHistoryEntries : 200;
            return _store.Search(string.Empty, limit);
        };
    }

    public void Start()
    {
        ReloadHistory();
        
        if (_settings.SyncEnabled)
        {
            _sync.Start();
        }

        _clipboard.Start();
    }

    public void Stop()
    {
        _clipboard.Stop();
        _sync.Stop();
    }

    public void ReloadHistory()
    {
        var limit = _settings.MaxHistoryEntries > 0 ? _settings.MaxHistoryEntries : 200;
        var entries = _store.Search(SearchText, limit);

        WpfApplication.Current?.Dispatcher.BeginInvoke(new Action(() =>
        {
            History.Clear();
            foreach (var entry in entries)
            {
                History.Add(entry);
            }
            
            // Обновить заголовок окна с количеством записей
            if (WpfApplication.Current?.MainWindow is MainWindow mw)
            {
                var count = _store.Count();
                mw.Title = $"Universal Clipboard Sync ({count} записей)";
            }
        }));
    }

    public void DeleteEntry(ClipEntry entry)
    {
        _store.Delete(entry.Id);
        ReloadHistory();
    }

    public void TogglePin(ClipEntry entry)
    {
        _store.SetPinned(entry.Id, !entry.Pinned);
        ReloadHistory();
    }

    public void CopyToClipboard(ClipEntry entry)
    {
        if (!string.IsNullOrEmpty(entry.Text))
        {
            _clipboard.CopyToClipboard(entry.Text);
        }
    }

    public void ApplyDeviceNameChange()
    {
        var trimmed = _settings.DeviceName?.Trim() ?? string.Empty;
        if (!string.IsNullOrEmpty(trimmed))
        {
            _store.RenameDevice(_settings.DeviceId, trimmed);
            ReloadHistory();
        }
    }

    /// <summary>
    /// Применить изменение настройки «Синхронизация включена»
    /// (вызывается из окна настроек после сохранения).
    /// </summary>
    public void ApplySyncEnabledChange()
    {
        if (_settings.SyncEnabled && _sync.ListenPort == 0)
        {
            _sync.Start();
            StatusMessage = $"Синхронизация включена, порт {_sync.ListenPort}";
        }
        else if (!_settings.SyncEnabled && _sync.ListenPort > 0)
        {
            _sync.Stop();
            StatusMessage = "Синхронизация выключена";
        }
    }

    /// <summary>
    /// Перезапустить синхронизацию (например, после смены порта).
    /// </summary>
    public void RestartSync()
    {
        _sync.Stop();
        if (_settings.SyncEnabled)
        {
            _sync.Start();
            StatusMessage = $"Синхронизация перезапущена, порт {_sync.ListenPort}";
        }
    }

    /// <summary>
    /// Ручное подключение к пиру по host:port.
    /// </summary>
    public async Task ConnectToPeerManuallyAsync(string host, int port)
    {
        await _sync.ConnectToPeerManuallyAsync(host, port);
    }

    protected void OnPropertyChanged([CallerMemberName] string? propertyName = null)
    {
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
    }
}
