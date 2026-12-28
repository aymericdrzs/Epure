using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace Epure.Ui;

/// <summary>Caches, fichiers temporaires et corbeille. L'ouverture de l'écran ne fait que lire.</summary>
public partial class CleanPage : UserControl, IScreen
{
    private static readonly Dictionary<CleanKind, (string Title, string Glyph)> Kinds = new()
    {
        [CleanKind.Bin] = ("Corbeille", "\uE74D"), [CleanKind.Temp] = ("Fichiers temporaires", "\uE823"), [CleanKind.Browsers] = ("Navigateurs", "\uE774"), [CleanKind.Apps] = ("Applications", "\uE71D"),
        [CleanKind.Graphics] = ("Carte graphique", "\uE7F4"), [CleanKind.Reports] = ("Rapports d’erreur", "\uE7BA"), [CleanKind.System] = ("Géré par Windows", "\uE72E"),
    };

    private readonly MainWindow host;
    private readonly Env env;
    private readonly RowList rows = [];
    private readonly CancellationTokenSource stop = new();
    private List<Junk>? found;
    private bool reading;

    public bool Busy { get; private set; }
    public void Leave() => stop.Cancel();

    public CleanPage(MainWindow host, Env env)
    {
        this.host = host; this.env = env;
        InitializeComponent();
        List.ItemsSource = rows; rows.Changed = Refresh;
        Read();
    }

    private List<Junk> Chosen => (found ?? []).FindAll(j => j.Selected);

    private async void Read()
    {
        reading = true; found = null; rows.Clear(); Refresh();
        try { found = await Task.Run(() => env.Cleaner.Scan(stop.Token)); }
        catch (OperationCanceledException) { return; }
        reading = false;
        if (stop.IsCancellationRequested) return;
        rows.Fill(found.GroupBy(j => j.Kind).Select(g => new Section(Kinds[g.Key].Title, Kinds[g.Key].Glyph, Say.Size(g.Sum(j => j.Size)), [.. g.Select(Line)])));
        Refresh();
    }

    private Row Line(Junk j)
    {
        // Un seul dossier : on le montre ; plusieurs : celui qui les contient.
        var place = j.Units.Count == 0 ? null : j.Units.Count == 1 ? j.Units[0] : Path.GetDirectoryName(j.Units[0]);
        return new Row
        {
            Title = j.Name, Detail = j.Detail, Size = Say.Size(j.Size), Path = place, Checkable = j.Removable, State = false, Picked = on => j.Selected = on,
            Reveal = place == null ? null : new Act(() => env.Reveal(place)),
        };
    }

    private void Refresh()
    {
        var chosen = Chosen; var idle = !reading && !Busy; var can = (found ?? []).Where(j => j.Removable).Sum(j => j.Size);
        if (!Busy)
        {
            Headline.Text = reading ? "Recherche en cours" : "Nettoyer";
            Note.Text = reading ? "Épure mesure les caches et les fichiers temporaires." : can > 0 ? $"{Say.Size(can)} peuvent être libérés. Cochez ce que vous voulez retirer." : "Rien à nettoyer.";
        }
        Advice.Text = reading ? "La recherche ne modifie rien." : "Votre PC est déjà propre.";
        Visibility On(bool b) => b ? Visibility.Visible : Visibility.Collapsed;
        Empty.Visibility = On(rows.Count == 0); Go.Visibility = On(can > 0); Again.Visibility = On(!reading); Storage.Visibility = On((found ?? []).Exists(j => !j.Removable));
        Go.Content = chosen.Count == 0 ? "Nettoyer" : $"Nettoyer {Say.Size(chosen.Sum(j => j.Size))}";
        Go.IsEnabled = idle && chosen.Count > 0; Again.IsEnabled = Storage.IsEnabled = List.IsEnabled = idle; Back.IsEnabled = !Busy;
    }

    private void OnHome(object sender, RoutedEventArgs e) => host.GoHome();
    private void OnAgain(object sender, RoutedEventArgs e) => Read();
    private void OnStorage(object sender, RoutedEventArgs e) => env.OpenStorage();

    private async void OnClean(object sender, RoutedEventArgs e)
    {
        var items = Chosen; if (items.Count == 0 || Busy) return;
        var size = Say.Size(items.Sum(j => j.Size)); var bin = items.Exists(j => j.Kind == CleanKind.Bin); bool forever;
        if (bin && items.Count == 1)
        {
            if (await host.Ask("Vider la corbeille ?", $"{size} seront supprimés définitivement.", "Vider", "Annuler") != 0) return;
            forever = true;
        }
        else
        {
            var text = "La corbeille permet de revenir en arrière, mais l’espace n’est libéré qu’une fois vidée. La suppression définitive le libère tout de suite."
                + (bin ? "\n\nLe contenu actuel de la corbeille sera supprimé définitivement dans les deux cas." : "") + "\n\nFermez d’abord les apps concernées : ce qui est ouvert reste en place.";
            var n = await host.Ask($"Nettoyer {size} ?", text, "Corbeille", "Définitivement", "Annuler");
            if (n is not (0 or 1)) return;
            forever = n == 1;
        }
        Busy = true; Refresh(); Headline.Text = "Nettoyage en cours"; Note.Text = "Quelques instants…";
        var r = await Work(() => env.Cleaner.Clean(items, forever));
        Busy = false; Refresh();
        if (host.Finished()) return;
        var title = r.Freed == 0 ? "Rien n’a été retiré" : forever ? $"{Say.Size(r.Freed)} libérés" : $"{Say.Size(r.Freed)} retirés";
        await host.Tell(title, string.Join("\n\n", new[] { r.Freed > 0 && !forever ? "Videz la corbeille quand vous voudrez récupérer l’espace." : "", r.Left.Count > 0 ? Say.Left(r.Left) : "" }.Where(t => t.Length > 0)));
        if (!stop.IsCancellationRequested) Read();
    }

    /// <summary>La corbeille de Windows veut un fil à elle, d'un type que Task.Run ne fournit pas.</summary>
    internal static Task<CleanResult> Work(Func<CleanResult> work)
    {
        var done = new TaskCompletionSource<CleanResult>(TaskCreationOptions.RunContinuationsAsynchronously);
        var t = new Thread(() => { try { done.SetResult(work()); } catch (Exception e) { done.SetException(e); } }) { IsBackground = true };
        t.SetApartmentState(ApartmentState.STA); t.Start();
        return done.Task;
    }
}
