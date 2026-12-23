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
        
        // Передаём состояние в главное окно
        if (MainWindow is MainWindow mainWin)
        {
            mainWin.DataContext = _appState;
        }

        // Запускаем подсистемы после инициализации UI
        _appState.Start();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _appState?.Stop();
        base.OnExit(e);
    }
}
