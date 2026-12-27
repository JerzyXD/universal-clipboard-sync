using System.Windows;
using ClipShare.Services;

namespace ClipShare;

/// <summary>
/// Окно настроек приложения.
/// </summary>
public partial class SettingsWindow : Window
{
    private readonly SettingsStore _settings;

    /// <summary>
    /// AppState главного окна. SettingsWindow открывается с Owner = MainWindow,
    /// поэтому берём состояние через Owner, а не через Window.GetWindow(this)
    /// (тот возвращает само это окно).
    /// </summary>
    private AppState? MainAppState => (Owner as MainWindow)?.DataContext as AppState;

    public SettingsWindow()
    {
        InitializeComponent();
        _settings = SettingsStore.Shared;
    }

    /// <summary>
    /// Загрузить настройки после того, как Owner установлен (вызывается из MainWindow).
    /// </summary>
    public void LoadSettingsAfterOwnerSet()
    {
        LoadSettings();
    }

    private void LoadSettings()
    {
        DeviceNameTextBox.Text = _settings.DeviceName;
        MaxHistoryTextBox.Text = _settings.MaxHistoryEntries > 0 ? _settings.MaxHistoryEntries.ToString() : string.Empty;
        UnlimitedCheckBox.IsChecked = _settings.MaxHistoryEntries == 0;
        SyncEnabledCheckBox.IsChecked = _settings.SyncEnabled;
        AutoStartCheckBox.IsChecked = _settings.AutoStart;
        ListenPortTextBox.Text = _settings.ListenPort.ToString();

        // Локальный адрес этого устройства
        LocalAddressTextBox.Text = MainAppState?.LocalAddress ?? "недоступно";
    }

    private void CopyLocalAddressButton_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            Clipboard.SetText(LocalAddressTextBox.Text);
            MessageBox.Show("Адрес скопирован в буфер обмена", "Готово", MessageBoxButton.OK, MessageBoxImage.Information);
        }
        catch
        {
            MessageBox.Show("Не удалось скопировать адрес", "Ошибка", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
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

    private async void ConnectButton_Click(object sender, RoutedEventArgs e)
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
        if (MainAppState is AppState appState)
        {
            try
            {
                ConnectButton.IsEnabled = false;
                await appState.ConnectToPeerManuallyAsync(parts[0], port);
                MessageBox.Show($"Подключение к {parts[0]}:{port} выполнено", "Успех", MessageBoxButton.OK, MessageBoxImage.Information);
            }
            catch (Exception ex)
            {
                MessageBox.Show($"Не удалось подключиться: {ex.Message}", "Ошибка", MessageBoxButton.OK, MessageBoxImage.Error);
            }
            finally
            {
                ConnectButton.IsEnabled = true;
            }
        }
    }

    private void DoneButton_Click(object sender, RoutedEventArgs e)
    {
        // Сохранить настройки
        _settings.DeviceName = DeviceNameTextBox.Text?.Trim() ?? string.Empty;

        var oldPort = _settings.ListenPort;
        var syncChangedPort = false;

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

        // Порт прослушивания (валидация: 1..65535, иначе — старое значение)
        if (int.TryParse(ListenPortTextBox.Text?.Trim(), out var port) && port is > 0 and <= 65535)
        {
            _settings.ListenPort = port;
            syncChangedPort = port != oldPort;
        }
        else
        {
            ListenPortTextBox.Text = _settings.ListenPort.ToString();
            MessageBox.Show("Неверный порт — оставлено предыдущее значение.", "Предупреждение", MessageBoxButton.OK, MessageBoxImage.Warning);
        }

        // Применить переименование устройства
        if (MainAppState is AppState appState)
        {
            appState.ApplyDeviceNameChange();
            appState.ReloadHistory();
            appState.ApplySyncEnabledChange();

            // Если порт изменился — перезапустить синхронизацию на новом порту
            if (syncChangedPort)
            {
                appState.RestartSync();
            }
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
