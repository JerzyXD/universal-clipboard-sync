using System.Windows;
using ClipShare.Services;

namespace ClipShare;

/// <summary>
/// Окно настроек приложения.
/// </summary>
public partial class SettingsWindow : Window
{
    private readonly SettingsStore _settings;

    public SettingsWindow()
    {
        InitializeComponent();
        _settings = SettingsStore.Shared;
        LoadSettings();
    }

    private void LoadSettings()
    {
        DeviceNameTextBox.Text = _settings.DeviceName;
        MaxHistoryTextBox.Text = _settings.MaxHistoryEntries > 0 ? _settings.MaxHistoryEntries.ToString() : string.Empty;
        UnlimitedCheckBox.IsChecked = _settings.MaxHistoryEntries == 0;
        SyncEnabledCheckBox.IsChecked = _settings.SyncEnabled;
        AutoStartCheckBox.IsChecked = _settings.AutoStart;
    }

    private void UnlimitedCheckBox_Checked(object sender, RoutedEventArgs e)
    {
        MaxHistoryTextBox.IsEnabled = false;
        MaxHistoryTextBox.Text = string.Empty;
    }

    private void UnlimitedCheckBox_Unchecked(object sender, RoutedEventArgs e)
    {
        MaxHistoryTextBox.IsEnabled = true;
        if (string.IsNullOrEmpty(MaxHistoryTextBox.Text))
        {
            MaxHistoryTextBox.Text = "500";
        }
    }

    private void ConnectButton_Click(object sender, RoutedEventArgs e)
    {
        var address = ManualAddressTextBox.Text?.Trim() ?? string.Empty;
        if (string.IsNullOrEmpty(address))
        {
            MessageBox.Show("Введите адрес в формате host:port", "Ошибка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var parts = address.Split(':', 2);
        if (parts.Length != 2 || !int.TryParse(parts[1], out var port) || port <= 0 || port > 65535)
        {
            MessageBox.Show("Неверный формат адреса. Ожидается host:port", "Ошибка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        // Подключение к пиру
        if (Window.GetWindow(this) is MainWindow mainWindow && mainWindow.DataContext is AppState appState)
        {
            // В реальном приложении здесь должен быть вызов SyncEngine.ConnectToPeerManuallyAsync
            // Но SyncEngine приватен в AppState, поэтому добавим публичный метод
            MessageBox.Show($"Подключение к {parts[0]}:{port}...\n\n(Функция в разработке)", "Подключение", MessageBoxButton.OK, MessageBoxImage.Information);
        }
    }

    private void DoneButton_Click(object sender, RoutedEventArgs e)
    {
        // Сохранить настройки
        _settings.DeviceName = DeviceNameTextBox.Text?.Trim() ?? string.Empty;

        if (UnlimitedCheckBox.IsChecked == true)
        {
            _settings.MaxHistoryEntries = 0;
        }
        else
        {
            if (int.TryParse(MaxHistoryTextBox.Text, out var maxEntries) && maxEntries >= 0)
            {
                _settings.MaxHistoryEntries = maxEntries;
            }
        }

        _settings.SyncEnabled = SyncEnabledCheckBox.IsChecked == true;
        _settings.AutoStart = AutoStartCheckBox.IsChecked == true;

        // Применить переименование устройства
        if (Window.GetWindow(this) is MainWindow mainWindow && mainWindow.DataContext is AppState appState)
        {
            appState.ApplyDeviceNameChange();
            appState.ReloadHistory();
        }

        DialogResult = true;
        Close();
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}
