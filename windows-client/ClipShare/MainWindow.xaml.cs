using System.Windows;
using System.Windows.Controls;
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
        var settingsWindow = new SettingsWindow
        {
            Owner = this
        };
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
}
