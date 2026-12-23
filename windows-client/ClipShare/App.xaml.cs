using System.Windows;

namespace ClipShare;

/// <summary>
/// Точка входа WPF-приложения.
/// </summary>
public partial class App : Application
{
    private AppState? _appState;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _appState = new AppState();

        // Создать главное окно и привязать состояние ДО его показа
        var mainWin = new MainWindow();
        mainWin.DataContext = _appState;
        MainWindow = mainWin;
        mainWin.Show();

        // Запускаем подсистемы после инициализации UI
        _appState.Start();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _appState?.Stop();
        base.OnExit(e);
    }
}
