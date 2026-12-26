using System.Globalization;
using System.Windows;
using Microsoft.Win32;

namespace Epure.Ui;

public partial class App : Application
{
    /// <summary>Le programme de contrôle ouvre lui-même les fenêtres.</summary>
    public static bool Driven { get; set; }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        if (Driven) return;
        UseFrench();
        UseTheme(SystemIsDark());
        // Windows prévient quand on change de mode clair ou sombre.
        SystemEvents.UserPreferenceChanged += (_, a) => { if (a.Category == UserPreferenceCategory.General) Dispatcher.BeginInvoke(() => UseTheme(SystemIsDark())); };
        MainWindow = new MainWindow(Env.Real());
        MainWindow.Show();
    }

    public static void UseFrench()
    {
        var fr = CultureInfo.GetCultureInfo("fr-FR");
        CultureInfo.DefaultThreadCurrentCulture = CultureInfo.DefaultThreadCurrentUICulture = CultureInfo.CurrentCulture = CultureInfo.CurrentUICulture = fr;
    }

    private static bool SystemIsDark()
        => Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0;

    public bool Dark { get; private set; }

    public void UseTheme(bool dark)
    {
        Dark = dark;
        Resources.MergedDictionaries[0] = new ResourceDictionary { Source = new Uri($"/Epure;component/Themes/{(dark ? "Dark" : "Light")}.xaml", UriKind.Relative) };
        foreach (Window w in Windows) (w as MainWindow)?.TintTitleBar();
    }
}
