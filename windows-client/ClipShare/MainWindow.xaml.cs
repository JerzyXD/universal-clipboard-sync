using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using ClipShare.Models;

namespace ClipShare;

/// <summary>
/// Главное окно приложения.
/// </summary>
public partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
    }

    private void SettingsButton_Click(object sender, RoutedEventArgs e)
    {
        var settingsWindow = new SettingsWindow();
        settingsWindow.Owner = this;
        settingsWindow.LoadSettingsAfterOwnerSet();
        settingsWindow.ShowDialog();
    }

    private void ClearSearchButton_Click(object sender, RoutedEventArgs e)
    {
        if (DataContext is AppState appState)
        {
            appState.SearchText = string.Empty;
        }
    }

    private void CopyButton_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button button && button.Tag is ClipEntry entry)
        {
            if (DataContext is AppState appState)
            {
                appState.CopyToClipboard(entry);
            }
        }
    }

    private void PinButton_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button button && button.Tag is ClipEntry entry)
        {
            if (DataContext is AppState appState)
            {
                appState.TogglePin(entry);
            }
        }
    }

    private void DeleteButton_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button button && button.Tag is ClipEntry entry)
        {
            var result = MessageBox.Show(
                "Удалить эту запись из истории?",
                "Подтверждение удаления",
                MessageBoxButton.YesNo,
                MessageBoxImage.Question);

            if (result == MessageBoxResult.Yes)
            {
                if (DataContext is AppState appState)
                {
                    appState.DeleteEntry(entry);
                }
            }
        }
    }

    private void PeerItem_Click(object sender, MouseButtonEventArgs e)
    {
        if (sender is FrameworkElement element && element.Tag is PeerInfo peer)
        {
            // При клике на устройство можно показать детали или подключиться
            // Пока просто выводим информацию в статус
            if (DataContext is AppState appState)
            {
                appState.StatusMessage = $"Устройство: {peer.DisplayName} ({peer.Host}:{peer.Port})";
            }
        }
    }
}
