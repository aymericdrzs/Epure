using System.Diagnostics;
using System.Globalization;
using System.Reflection;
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
        DispatcherUnhandledException += (_, a) => { a.Handled = true; Stop(a.Exception); };
        AppDomain.CurrentDomain.UnhandledException += (_, a) => Stop(a.ExceptionObject as Exception);
        UseFrench();
        UseTheme(SystemIsDark());
        // Windows prévient quand on change de mode clair ou sombre.
        SystemEvents.UserPreferenceChanged += (_, a) => { if (a.Category == UserPreferenceCategory.General) Dispatcher.BeginInvoke(() => UseTheme(SystemIsDark())); };
        MainWindow = new MainWindow(Env.Real());
        MainWindow.Show();
    }

    private static int stopping;
    /// <summary>Erreur imprévue : un message à photographier, plutôt qu'une fenêtre qui disparaît.</summary>
    private static void Stop(Exception? e)
    {
        if (Interlocked.Exchange(ref stopping, 1) != 0) return;
        MessageBox.Show(Explain(e), "Épure", MessageBoxButton.OK, MessageBoxImage.Error);
        Environment.Exit(1);
    }

    private static string Explain(Exception? e)
    {
        var version = typeof(App).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? ""; var plus = version.IndexOf('+');
        if (plus > 0 && version.Length > plus + 8) version = version[..(plus + 8)];
        var where = e == null ? [] : new StackTrace(e, true).GetFrames()
            .Select(f => (Type: f.GetMethod()?.DeclaringType?.FullName ?? "", Line: f.GetFileLineNumber())).Where(f => f.Type.StartsWith("Epure.", StringComparison.Ordinal)).Take(4)
            .Select(f => f.Type["Epure.".Length..] + (f.Line > 0 ? $", ligne {f.Line}" : ""));
        return "Épure a rencontré un problème et doit se fermer.\n\nÉpure ne retire que ce que vous avez coché. Si un rangement était en cours, rouvrez Épure : « Annuler le dernier rangement » remet tout en place.\n\n"
            + $"Pour signaler le problème, photographiez ce message :\n{e?.GetType().Name} : {e?.Message}\n{string.Join("\n", where)}\nÉpure {version}, {Environment.OSVersion.VersionString}";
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
