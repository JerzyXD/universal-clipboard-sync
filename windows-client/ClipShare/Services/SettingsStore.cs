using Microsoft.Win32;

namespace ClipShare.Services;

/// <summary>
/// Настройки приложения. Хранятся в Windows Registry (аналог UserDefaults на macOS).
/// </summary>
public class SettingsStore
{
    private const string RegistryPath = @"Software\ClipShare";

    private static readonly Lazy<SettingsStore> _shared = new(() => new SettingsStore());
    public static SettingsStore Shared => _shared.Value;

    private string _deviceId;
    private string _deviceName;
    private int _maxHistoryEntries;
    private bool _syncEnabled;
    private bool _autoStart;

    /// <summary>Стабильный идентификатор этого устройства.</summary>
    public string DeviceId
    {
        get => _deviceId;
        private set
        {
            _deviceId = value;
            SaveToRegistry("DeviceId", value);
        }
    }

    /// <summary>Имя устройства, показывается другим устройствам.</summary>
    public string DeviceName
    {
        get => _deviceName;
        set
        {
            _deviceName = value;
            SaveToRegistry("DeviceName", value);
        }
    }

    /// <summary>Максимум записей в истории. 0 = безлимит.</summary>
    public int MaxHistoryEntries
    {
        get => _maxHistoryEntries;
        set
        {
            _maxHistoryEntries = value;
            SaveToRegistry("MaxHistoryEntries", value);
        }
    }

    /// <summary>Синхронизация включена.</summary>
    public bool SyncEnabled
    {
        get => _syncEnabled;
        set
        {
            _syncEnabled = value;
            SaveToRegistry("SyncEnabled", value);
        }
    }

    /// <summary>Автозапуск при входе в систему.</summary>
    public bool AutoStart
    {
        get => _autoStart;
        set
        {
            _autoStart = value;
            SaveToRegistry("AutoStart", value);
            UpdateAutoStartRegistry();
        }
    }

    private SettingsStore()
    {
        using var key = Registry.CurrentUser.OpenSubKey(RegistryPath, true) 
            ?? Registry.CurrentUser.CreateSubKey(RegistryPath);

        // DeviceId: генерируем при первом запуске
        var deviceId = key.GetValue("DeviceId") as string;
        if (string.IsNullOrEmpty(deviceId))
        {
            deviceId = Guid.NewGuid().ToString();
            key.SetValue("DeviceId", deviceId);
        }
        _deviceId = deviceId;

        // DeviceName
        _deviceName = key.GetValue("DeviceName") as string ?? DefaultDeviceName();
        if (string.IsNullOrEmpty(_deviceName))
        {
            _deviceName = DefaultDeviceName();
            key.SetValue("DeviceName", _deviceName);
        }

        // MaxHistoryEntries
        _maxHistoryEntries = Convert.ToInt32(key.GetValue("MaxHistoryEntries") ?? 500);

        // SyncEnabled
        _syncEnabled = Convert.ToInt32(key.GetValue("SyncEnabled") ?? 1) == 1;

        // AutoStart
        _autoStart = Convert.ToInt32(key.GetValue("AutoStart") ?? 0) == 1;
    }

    private void SaveToRegistry(string name, object value)
    {
        try
        {
            using var key = Registry.CurrentUser.CreateSubKey(RegistryPath);
            key?.SetValue(name, value);
        }
        catch
        {
            // Ошибка записи в реестр — проигнорируем
        }
    }

    private void UpdateAutoStartRegistry()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true);
            if (key != null)
            {
                if (_autoStart)
                {
                    var exePath = Environment.ProcessPath;
                    if (!string.IsNullOrEmpty(exePath))
                    {
                        key.SetValue("ClipShare", $"\"{exePath}\"");
                    }
                }
                else
                {
                    key.DeleteValue("ClipShare", false);
                }
            }
        }
        catch
        {
            // Ошибка записи в реестр — проигнорируем
        }
    }

    private static string DefaultDeviceName()
    {
        return $"PC · {Environment.MachineName}";
    }
}
