using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace Epure.Ui;

/// <summary>Liste des logiciels, attente du désinstalleur, puis restes.</summary>
public partial class RemovePage : UserControl, IScreen
{
    private enum Step { Reading, Choosing, Waiting, Searching, Leftovers, Moving }

    private static readonly Dictionary<ProgramKind, (string Title, string Glyph)> Kinds = new()
    {
        [ProgramKind.App] = ("Applications", "\uE71D"), [ProgramKind.Game] = ("Jeux", "\uE7FC"), [ProgramKind.Shared] = ("Composants partagés et pilotes", "\uE72E"),
    };

    private readonly MainWindow host;
    private readonly Env env;
    private readonly RowList rows = [];
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly CancellationTokenSource stop = new();
    private readonly HashSet<string> chosen = [];
    private Step step;
    private Listed? target;
    private List<Leftover> left = [];
    private int count;
    private bool looking;

    public bool Busy => step == Step.Moving;
    public void Leave() { stop.Cancel(); clock.Stop(); }

    public RemovePage(MainWindow host, Env env)
    {
        this.host = host; this.env = env;
        InitializeComponent();
        List.ItemsSource = rows; rows.Changed = Refresh; clock.Tick += (_, _) => Watch();
        Read();
    }

    private void Enter(Step s) { step = s; Refresh(); }

    // Liste

    private async void Read()
    {
        target = null; left = []; chosen.Clear(); rows.Clear(); Enter(Step.Reading); List<Software> all;
        try { all = await Task.Run(() => Programs.List(env.Installed(), stop.Token)); }
        catch (OperationCanceledException) { return; }
        if (stop.IsCancellationRequested) return;
        count = all.Count(p => p.Kind != ProgramKind.Shared);
        rows.Fill(all.GroupBy(p => p.Kind).Select(g => new Section(Kinds[g.Key].Title, Kinds[g.Key].Glyph, g.Sum(p => p.Size) is > 0 and var sum ? Say.Size(sum) : "", [.. g.Select(Line)], g.Key != ProgramKind.Shared)));
        Enter(Step.Choosing);
    }

    private Row Line(Software p) => new()
    {
        Title = p.Listed.Name, Detail = p.Kind == ProgramKind.Shared ? "D’autres logiciels peuvent en avoir besoin" : p.Listed.Publisher, Size = p.Size > 0 ? Say.Size(p.Size) : "", Path = p.Folder,
        Reveal = p.Folder is { } f ? new Act(() => env.Reveal(f)) : null, Do = p.Kind == ProgramKind.Shared ? null : new Act(() => Uninstall(p.Listed)), DoText = "Désinstaller",
    };

    // Désinstallation

    private async void Uninstall(Listed e)
    {
        if (step != Step.Choosing) return;
        if (await host.Ask($"Désinstaller {e.Name} ?", "Son désinstalleur va s’ouvrir : suivez ses instructions. Épure cherchera ensuite ce qu’il a laissé.\n\nEnregistrez votre travail et fermez d’abord ce logiciel.", "Désinstaller", "Annuler") != 0) return;
        if (env.StartUninstaller(e) is { } trouble) { await host.Tell("La désinstallation n’a pas commencé", trouble); return; }
        target = e; rows.Clear(); Enter(Step.Waiting); clock.Start();
    }

    /// <summary>Un désinstalleur se relance souvent sous un autre nom : seule la liste de Windows dit s'il a fini.</summary>
    private async void Watch()
    {
        if (looking || step != Step.Waiting || target is not { } e) return;
        looking = true; var gone = await Task.Run(() => env.Leftovers.IsGone(e)); looking = false;
        if (!gone || step != Step.Waiting || stop.IsCancellationRequested) return;
        clock.Stop(); await Search(e);
    }

    private async Task Search(Listed e)
    {
        chosen.Clear(); rows.Clear(); Enter(Step.Searching);
        try { left = await Task.Run(() => env.Leftovers.Find(e, stop.Token)); } catch (OperationCanceledException) { return; }
        if (stop.IsCancellationRequested) return;
        Section Of(string title, string glyph, List<Leftover> some) => new(title, glyph, Say.Size(some.Sum(f => f.Size)), some.ConvertAll(f => new Row
        {
            Title = Say.Name(f.Path), Detail = f.Note ?? f.Path, Size = Say.Size(f.Size), Path = f.Path, Checkable = f.Note == null, State = false,
            Picked = on => { if (on) chosen.Add(f.Path); else chosen.Remove(f.Path); }, Reveal = new Act(() => env.Reveal(f.Path)),
        }));
        var parts = new[] { Of("Réglages, caches et données", "\uE74D", left.FindAll(f => f.Note == null)), Of("À vérifier vous-même", "\uE7BA", left.FindAll(f => f.Note != null)) };
        rows.Fill(parts.Where(s => s.Items.Count > 0)); Enter(Step.Leftovers);
    }

    private async void OnClean(object sender, RoutedEventArgs a)
    {
        if (step != Step.Leftovers || target is not { } e || chosen.Count == 0) return;
        var paths = chosen.ToList();
        if (await host.Ask($"Mettre {Say.Count(paths.Count, "dossier")} à la corbeille ?", "Ils contiennent les réglages et les données de ce logiciel, comptes et historique compris. Vous pourrez les reprendre dans la corbeille tant qu’elle n’est pas vidée.", "Corbeille", "Annuler") != 0) return;
        Enter(Step.Moving);
        var r = await CleanPage.Work(() => env.Leftovers.Remove(e, paths));
        Enter(Step.Leftovers);
        if (host.Finished()) return;
        await host.Tell(r.Freed == 0 ? "Rien n’a été retiré" : $"{Say.Size(r.Freed)} retirés", r.Left.Count > 0 ? Say.Left(r.Left) : "Videz la corbeille quand vous voudrez récupérer l’espace.");
        if (!stop.IsCancellationRequested) await Search(e);
    }

    // Affichage

    private void Refresh()
    {
        var size = left.Where(f => chosen.Contains(f.Path)).Sum(f => f.Size); var name = target?.Name ?? "";
        (Headline.Text, Note.Text, Advice.Text) = step switch
        {
            Step.Reading => ("Désinstaller", "Lecture de la liste de Windows…", "Épure mesure les logiciels installés."),
            Step.Choosing => ("Désinstaller", $"{Say.Count(count, "logiciel")}, du plus lourd au plus léger.", "Aucun logiciel trouvé."),
            Step.Waiting => ("Désinstallation en cours", name, "Suivez les instructions du désinstalleur. Épure continuera toute seule dès qu’il aura fini."),
            Step.Searching => ("Recherche des restes", name, "Épure cherche ce que ce logiciel a laissé."),
            Step.Moving => ("Mise à la corbeille", "Quelques instants…", ""),
            _ => (left.Count > 0 ? "Voici ce qui reste" : "C’est désinstallé", left.Count > 0 ? $"{name} est désinstallé. Cochez ce que vous voulez retirer aussi." : name, "Épure n’a trouvé aucun reste."),
        };
        Visibility On(bool b) => b ? Visibility.Visible : Visibility.Collapsed;
        Empty.Visibility = On(rows.Count == 0); Store.Visibility = On(step == Step.Choosing); Go.Visibility = On(step is Step.Leftovers or Step.Moving && left.Exists(f => f.Note == null));
        Quit.Visibility = On(step is Step.Waiting or Step.Leftovers); Quit.Content = step == Step.Waiting ? "Ne plus attendre" : "Revenir à la liste";
        Go.Content = chosen.Count == 0 ? "Mettre à la corbeille" : $"Mettre {Say.Size(size)} à la corbeille"; Go.IsEnabled = step == Step.Leftovers && chosen.Count > 0;
        Back.IsEnabled = List.IsEnabled = !Busy;
    }

    private void OnHome(object sender, RoutedEventArgs e) => host.GoHome();
    private void OnStore(object sender, RoutedEventArgs e) => env.OpenApps();
    private void OnQuit(object sender, RoutedEventArgs e) { clock.Stop(); Read(); }
}
