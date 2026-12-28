using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;

namespace Epure.Ui;

/// <summary>Un écran. `Busy` : des fichiers sont en train de bouger, la fenêtre attend la fin pour se fermer.</summary>
public interface IScreen
{
    bool Busy { get; }
    /// <summary>Appelé quand on quitte l'écran : arrête une lecture en cours.</summary>
    void Leave();
}

public partial class MainWindow : Window
{
    private readonly Env env;
    private bool closing;
    private TaskCompletionSource<int>? asking;

    public MainWindow(Env env)
    {
        this.env = env;
        InitializeComponent();
        Fit(SystemParameters.WorkArea.Size);
        SourceInitialized += (_, _) => TintTitleBar();
        GoHome();
    }

    /// <summary>Sur un petit écran, ou agrandi à 150 %, la fenêtre se réduit pour garder sa barre de titre visible.</summary>
    internal void Fit(Size screen)
    {
        MinWidth = Math.Min(MinWidth, screen.Width); MinHeight = Math.Min(MinHeight, screen.Height);
        Width = Math.Min(Width, screen.Width); Height = Math.Min(Height, screen.Height);
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    /// <summary>Barre de titre sombre en mode sombre. Sans effet sur les Windows qui ne la connaissent pas.</summary>
    internal void TintTitleBar()
    {
        var h = new WindowInteropHelper(this).Handle; var dark = Application.Current is App { Dark: true } ? 1 : 0;
        if (h != IntPtr.Zero) _ = DwmSetWindowAttribute(h, 20, ref dark, sizeof(int));
    }

    // Écrans

    private void Open(UserControl page)
    {
        (Page.Content as IScreen)?.Leave();
        Page.Content = page;
        page.Loaded += (_, _) => page.MoveFocus(new TraversalRequest(FocusNavigationDirection.First));
    }
    public void GoHome() => Open(new HomePage(this, env));
    public void OpenSort(string folder) => Open(new SortPage(this, env, folder));
    public void OpenDisk() => Open(new DiskPage(this, env));
    public void OpenClean() => Open(new CleanPage(this, env));
    public void OpenRemove() => Open(new RemovePage(this, env));

    /// <summary>Choisit un dossier à ranger, en refusant ceux dont Windows dépend.</summary>
    public async void PickAndSort()
    {
        if (env.Pick("Quel dossier voulez-vous ranger ?", false) is not [var folder]) return;
        if (Sorter.CanSort(folder)) OpenSort(folder);
        else await Tell("Ce dossier ne peut pas être rangé", "Il est utilisé par Windows, par une application ou par Google Drive.");
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        if (Page.Content is IScreen { Busy: true }) { closing = true; e.Cancel = true; return; }     // finir, puis fermer
        (Page.Content as IScreen)?.Leave();
    }
    /// <summary>À appeler par l'écran quand son travail est fini. Vrai si la fenêtre se ferme.</summary>
    internal bool Finished() { if (!closing) return false; closing = false; Close(); return true; }

    // Questions

    /// <summary>Pose une question ; renvoie le numéro du bouton choisi. Le premier est l'action, le dernier annule.</summary>
    public async Task<int> Ask(string title, string text, params string[] buttons)
    {
        var (n, _) = await Show(title, text, null, buttons);
        return n;
    }
    public Task Tell(string title, string text) => Ask(title, text, "OK");
    public async Task<string?> AskName(string title, string value)
    {
        var (n, name) = await Show(title, "", value, "Enregistrer", "Annuler");
        return n == 0 && name.Trim().Length > 0 ? name.Trim() : null;
    }

    private async Task<(int, string)> Show(string title, string text, string? value, params string[] buttons)
    {
        asking?.TrySetResult(-1);
        var answer = asking = new TaskCompletionSource<int>();
        SheetTitle.Text = title; SheetText.Text = text; SheetText.Visibility = text.Length == 0 ? Visibility.Collapsed : Visibility.Visible; SheetField.Text = value ?? ""; SheetField.Visibility = value == null ? Visibility.Collapsed : Visibility.Visible;
        SheetButtons.Children.Clear();
        for (var i = 0; i < buttons.Length; i++)
        {
            var n = i; var b = new Button { Content = buttons[i], IsDefault = i == 0, IsCancel = i == buttons.Length - 1 };
            if (i == 0) b.SetResourceReference(StyleProperty, "Primary");
            b.Click += (_, _) => answer.TrySetResult(n);
            SheetButtons.Children.Add(b);
        }
        var before = Keyboard.FocusedElement; Sheet.Visibility = Visibility.Visible; Page.IsEnabled = false; UpdateLayout();
        if (value != null) { SheetField.Focus(); SheetField.SelectAll(); } else SheetButtons.Children[0].Focus();
        var result = await answer.Task;
        if (asking == answer) { asking = null; Sheet.Visibility = Visibility.Collapsed; Page.IsEnabled = true; (before as UIElement)?.Focus(); }
        return (result, SheetField.Text);
    }
}
