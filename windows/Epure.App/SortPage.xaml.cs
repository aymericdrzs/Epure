using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace Epure.Ui;

/// <summary>Rangement d'un dossier : profil à gauche, aperçu à droite, rien ne bouge avant l'accord.</summary>
public partial class SortPage : UserControl, IScreen
{
    private sealed record Choice(string Text, string? Id = null, DateMode Mode = DateMode.None) { public override string ToString() => Text; }
    private sealed record Line(string Text, Thickness Indent);

    private readonly MainWindow host;
    private readonly Env env;
    private readonly string source;
    private readonly RowList rows = [];
    private string? destination;
    private Profile profile;
    private List<Entry> entries = [];
    private List<Move> moves = [];
    private bool filling, loaded;

    public bool Busy { get; private set; }
    public void Leave() { }

    public SortPage(MainWindow host, Env env, string folder)
    {
        this.host = host; this.env = env; source = folder;
        profile = env.Profiles.Current(env.IsDownloads(folder));
        InitializeComponent();
        List.ItemsSource = rows; rows.Changed = Refresh;
        FillProfile(); Load();
    }

    private bool IsDownloads => env.IsDownloads(source);
    private string Title => IsDownloads ? "Téléchargements" : Say.Name(source);
    private List<Move> Chosen => moves.FindAll(m => m.Selected);

    // Aperçu

    private async void Load()
    {
        SetBusy(true, $"Lecture de {Title}");
        string? trouble = null; var p = profile;
        try { entries = await Task.Run(() => Sorter.Read(source, p)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { entries = []; trouble = Sorter.Reason(e); }
        loaded = true; SetBusy(false); Replan();
        if (trouble != null) await host.Tell("Impossible de lire ce dossier", trouble);
    }

    private void Replan()
    {
        if (!loaded) return;
        var off = moves.Where(m => !m.Selected).Select(m => m.Entry.Path).ToHashSet();
        moves = Sorter.Plan(entries, profile);
        foreach (var m in moves) if (off.Contains(m.Entry.Path)) m.Selected = false;
        var dated = profile.Kind == Kind.calendar;
        rows.Fill(moves.GroupBy(m => m.Folder).Select(g => new Section(Say.Path(g.Key), "\uE8B7", Say.Size(g.Sum(m => m.Entry.Size)),
            [.. g.Select(m => new Row
            {
                Title = m.Entry.Name, Path = m.Entry.Path, Size = Say.Size(m.Entry.Size), Checkable = true, State = m.Selected, Picked = on => m.Selected = on, Reveal = new Act(() => env.Reveal(m.Entry.Path)),
                Detail = (m.Entry.IsFolder ? "Dossier, " : "") + (dated ? $"daté du {m.Entry.Written:d MMM yyyy}" : $"ajouté le {m.Entry.Date:d MMM yyyy}"),
            })], moves.Count <= 400)));
        Refresh();
    }

    private void Refresh()
    {
        var c = Chosen; var aside = entries.Count - moves.Count;
        if (!Busy)
        {
            Headline.Text = "Ranger " + Title;
            Note.Text = entries.Count == 0 ? "Tout est déjà rangé ici."
                : $"{Say.Count(c.Count, "élément")} à ranger, {Say.Size(c.Sum(m => m.Entry.Size))}. " + (aside > 0 ? $"{aside:N0} {(aside > 1 ? "resteront" : "restera")} en place, faute de dossier dans ce profil." : "Décochez ce qui ne doit pas bouger.");
            Nothing.Text = entries.Count == 0 ? "Rien à ranger pour l’instant." : "Aucun de ces fichiers n’a sa place dans ce profil. Essayez-en un autre.";
        }
        Nothing.Visibility = !Busy && moves.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        Go.Content = c.Count == 0 ? "Ranger" : "Ranger " + Say.Count(c.Count, "élément");
        Go.IsEnabled = !Busy && c.Count > 0;
        Undo.Visibility = File.Exists(env.JournalPath) ? Visibility.Visible : Visibility.Collapsed;
        Target.Content = destination == null ? "Dans ce dossier" : "Vers : " + Say.Name(destination);
        foreach (var x in new Control[] { Undo, Target, Dates, Profiles, Edit, Back, List }) x.IsEnabled = !Busy;
        Editor.IsEnabled = !Busy; Make.IsEnabled = !Busy && profile.Kind != Kind.calendar;
        var original = Profile.Builtins.Exists(b => b.Id == profile.Id);
        Rename.Visibility = Delete.Visibility = original ? Visibility.Collapsed : Visibility.Visible; Reset.Visibility = original ? Visibility.Visible : Visibility.Collapsed;
    }

    private void SetBusy(bool on, string text = "") { Busy = on; if (on) { Headline.Text = text; Note.Text = " "; } Refresh(); }

    // Profil

    private void FillProfile()
    {
        filling = true;
        var all = env.Profiles.All.ConvertAll(p => new Choice(p.Name, p.Id));
        Profiles.ItemsSource = new List<Choice>([.. all, new Choice("Copier l’arborescence d’un disque…")]);
        Profiles.SelectedItem = all.Find(c => c.Id == profile.Id);
        About.Text = (profile.Id, profile.Kind) switch
        {
            ("epure", _) => "Des dossiers par type et par sujet. Le reste va dans « Autres ».",
            ("etudes", _) => "Un disque complet : école, portfolio, papiers, photos, ressources. Ce qui n’a pas sa place ne bouge pas.",
            (_, Kind.calendar) => "Vos documents de bureau, classés par date. Les autres fichiers ne bougent pas.",
            (_, Kind.mirror) => "L’arborescence de votre disque : tri par nom de projet, puis par type.",
            _ => "Votre propre façon de ranger.",
        };
        // Une archive par date a toujours une date.
        List<Choice> dates = [new("Sans date", Mode: DateMode.None), new("Par année", Mode: DateMode.Year), new("Par mois", Mode: DateMode.Month), new("Par semaine", Mode: DateMode.Week)];
        if (profile.Kind == Kind.calendar) dates.RemoveAt(0);
        Dates.ItemsSource = dates; Dates.SelectedItem = dates.Find(d => d.Mode == profile.Dates) ?? dates[^1];
        filling = false;
        FillTree(0);
    }

    private void FillTree(int select)
    {
        filling = true;
        var lines = new List<Line>();
        for (var i = 0; i < profile.Shelves.Count; i++)
        {
            var path = profile.Shelves[i].Path; var parts = path.Split('/'); var parent = string.Join("/", parts[..^1]);
            // Un sous-dossier s'affiche en retrait s'il suit son parent, sinon avec son chemin complet.
            var near = parts.Length > 1 && i > 0 && (profile.Shelves[i - 1].Path == parent || profile.Shelves[i - 1].Path.StartsWith(parent + "/", StringComparison.Ordinal));
            lines.Add(path.Length == 0 ? new Line("Dossier de la période", default) : near ? new Line(parts[^1], new Thickness((parts.Length - 1) * 16, 0, 0, 0)) : new Line(Say.Path(path), default));
        }
        Tree.ItemsSource = lines; Tree.SelectedIndex = Math.Min(select, lines.Count - 1);
        if (Tree.SelectedItem != null) Tree.ScrollIntoView(Tree.SelectedItem);
        filling = false; FillFields();
    }

    private Shelf? Current => Tree.SelectedIndex >= 0 && Tree.SelectedIndex < profile.Shelves.Count ? profile.Shelves[Tree.SelectedIndex] : null;

    private void FillFields()
    {
        filling = true; var s = Current;
        FolderName.Text = s?.Path ?? ""; Types.Text = string.Join(", ", s?.Exts ?? []); Words.Text = string.Join(", ", s?.Words ?? []); Wall.IsChecked = s?.Wallpaper == true;
        FolderName.IsEnabled = s != null && s.Path.Length > 0; FolderName.Tag = s?.Path.Length == 0 ? "Directement dans le dossier de la période" : "Ex. Images/Affiches";
        filling = false;
    }

    private void OnShelf(object sender, SelectionChangedEventArgs e) { if (!filling) FillFields(); }

    private void Use(Profile p, bool save)
    {
        if (save) env.Profiles.Save(p);
        env.Profiles.Select(p.Id, IsDownloads);
        profile = env.Profiles.Current(IsDownloads);
        FillProfile(); Load();
    }

    private async void OnProfile(object sender, SelectionChangedEventArgs e)
    {
        if (filling || Profiles.SelectedItem is not Choice c || c.Id == profile.Id) return;
        if (c.Id != null) { if (env.Profiles.All.Find(p => p.Id == c.Id) is { } p) Use(p, false); return; }
        FillProfile();                              // la liste reste sur le profil en cours pendant le choix
        var roots = env.Pick("Choisissez un ou plusieurs disques ou dossiers : seuls les noms des dossiers sont retenus", true);
        if (roots.Length == 0) return;
        SetBusy(true, "Lecture de l’arborescence");
        var made = await Task.Run(() => Profile.CopyOf(roots, string.Join(" + ", roots.Select(Say.Name))));
        SetBusy(false); Replan();
        if (host.Finished()) return;
        if (made.Shelves.Count == 0) { await host.Tell("Aucun dossier trouvé", "Ce disque est vide, ou Windows en a refusé la lecture."); return; }
        if (await host.AskName($"Nouveau profil : {Say.Count(made.Shelves.Count, "dossier")}", made.Name) is { } name) { made.Name = name; Use(made, true); }
    }

    private void OnDates(object sender, SelectionChangedEventArgs e)
    {
        if (filling || Dates.SelectedItem is not Choice c) return;
        profile.Dates = c.Mode; env.Profiles.Save(profile); Replan();
    }

    private void OnEdit(object sender, RoutedEventArgs e)
    {
        var open = Editor.Visibility != Visibility.Visible;
        Editor.Visibility = open ? Visibility.Visible : Visibility.Collapsed; Edit.Content = open ? "Terminer" : "Modifier ce profil";
        // Fenêtre basse : les réglages défilent, la liste des dossiers reste visible.
        EditorRow.Height = open ? new GridLength(3, GridUnitType.Star) : GridLength.Auto; EditorRow.MaxHeight = open ? 300 : double.PositiveInfinity;
        About.Visibility = Make.Visibility = open ? Visibility.Collapsed : Visibility.Visible;            // laisse la place aux dossiers
        UpdateLayout(); if (Tree.SelectedItem != null) Tree.ScrollIntoView(Tree.SelectedItem);
    }

    private void OnFieldKey(object sender, KeyEventArgs e) { if (e.Key == Key.Enter) { Keep(); e.Handled = true; } }
    private void OnEdited(object sender, KeyboardFocusChangedEventArgs e) => Keep();
    private void OnWall(object sender, RoutedEventArgs e) => Keep();

    private static List<string> Split(string s) => [.. s.Split(',').Select(x => x.Trim().ToLowerInvariant()).Where(x => x.Length > 0)];

    /// <summary>Enregistre les champs du dossier choisi ; un nom refusé ou déjà pris reprend l'ancien.</summary>
    private void Keep()
    {
        if (filling || Busy || Current is not { } s) return;
        var at = Tree.SelectedIndex; var old = s.Path; var path = old.Length == 0 ? "" : Shelf.Clean(FolderName.Text);
        if (path == null || profile.Shelves.Where((_, i) => i != at).Any(x => x.Path.Equals(path, StringComparison.OrdinalIgnoreCase))) { FillFields(); return; }
        var exts = Split(Types.Text).ConvertAll(x => x.TrimStart('.')); var words = Split(Words.Text); var wall = Wall.IsChecked == true;
        if (path == old && exts.SequenceEqual(s.Exts) && words.SequenceEqual(s.Words) && wall == s.Wallpaper) return;
        s.Path = path; s.Exts = exts; s.Words = words; s.Wallpaper = wall;
        if (old.Length > 0 && path != old) foreach (var x in profile.Shelves) if (x.Path.StartsWith(old + "/", StringComparison.Ordinal)) x.Path = path + x.Path[old.Length..];
        env.Profiles.Save(profile); FillTree(at); Replan();
    }

    private void Insert(string name, int at)
    {
        var path = name;
        for (var n = 2; profile.Shelves.Exists(s => s.Path.Equals(path, StringComparison.OrdinalIgnoreCase)); n++) path = $"{name} {n}";
        profile.Shelves.Insert(at, new Shelf { Path = path });
        env.Profiles.Save(profile); FillTree(at); Replan(); FolderName.Focus(); FolderName.SelectAll();
    }
    private void OnAdd(object sender, RoutedEventArgs e) => Insert("Nouveau dossier", profile.Shelves.Count);
    private void OnAddSub(object sender, RoutedEventArgs e) { if (Current is { } s) Insert((s.Path.Length == 0 ? "" : s.Path + "/") + "Nouveau dossier", Tree.SelectedIndex + 1); }
    private void OnRemove(object sender, RoutedEventArgs e)
    {
        if (Current == null || profile.Shelves.Count < 2) return;
        var at = Tree.SelectedIndex; profile.Shelves.RemoveAt(at); env.Profiles.Save(profile); FillTree(at); Replan();
    }

    private async void OnDuplicate(object sender, RoutedEventArgs e)
    {
        if (await host.AskName($"Dupliquer « {profile.Name} »", profile.Name + " copie") is not { } name) return;
        var p = profile.Clone(); p.Id = Guid.NewGuid().ToString().ToUpperInvariant(); p.Name = name; Use(p, true);
    }
    private async void OnRename(object sender, RoutedEventArgs e)
    {
        if (await host.AskName("Renommer ce profil", profile.Name) is not { } name) return;
        var p = profile.Clone(); p.Name = name; Use(p, true);
    }
    private async void OnDelete(object sender, RoutedEventArgs e)
    {
        if (await host.Ask($"Supprimer le profil « {profile.Name} » ?", "Seule la façon de ranger est oubliée. Aucun dossier ni fichier n’est touché.", "Supprimer", "Annuler") != 0) return;
        env.Profiles.Delete(profile.Id); profile = env.Profiles.Current(IsDownloads); FillProfile(); Load();
    }
    private async void OnReset(object sender, RoutedEventArgs e)
    {
        if (Profile.Builtins.Find(b => b.Id == profile.Id) is { } b && await host.Ask($"Rétablir le profil « {b.Name} » d’origine ?", "Vos changements seront oubliés. Aucun fichier n’est touché.", "Rétablir", "Annuler") == 0) Use(b, true);
    }

    // Actions

    private void OnHome(object sender, RoutedEventArgs e) => host.GoHome();

    private async void OnTarget(object sender, RoutedEventArgs e)
    {
        if (env.Pick("Où ranger ?", false) is not [var folder]) return;
        if (!Sorter.CanSort(folder)) { await host.Tell("Destination refusée", "Ce dossier est utilisé par Windows, par une application ou par Google Drive."); return; }
        destination = Path.GetFullPath(folder).TrimEnd('\\').Equals(Path.GetFullPath(source).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase) ? null : folder;
        Refresh();
    }

    private async void OnMake(object sender, RoutedEventArgs e)
    {
        var root = destination ?? source; var p = profile;
        if (await host.Ask($"Créer l’arborescence « {p.Name} » ?", $"Les {p.Shelves.Count} dossiers du profil seront créés, vides, dans {root}. Ceux qui existent déjà ne changent pas.", "Créer", "Annuler") != 0) return;
        SetBusy(true, "Création des dossiers");
        var (n, errors) = await Task.Run(() => Sorter.CreateTree(p, root));
        await Done(n == 0 && errors.Count == 0 ? "Tous les dossiers existent déjà" : Say.Count(n, "dossier créé"), errors);
    }

    private async void OnSort(object sender, RoutedEventArgs e)
    {
        var chosen = Chosen; var root = destination ?? source;
        if (Busy || chosen.Count == 0) return;
        if (await host.Ask($"Ranger {Say.Count(chosen.Count, "élément")} ?", $"Ils seront déplacés dans {root}. Rien n’est supprimé ni remplacé, et vous pourrez annuler.", "Ranger", "Annuler") != 0) return;
        SetBusy(true, "Rangement en cours");
        try
        {
            var (j, errors) = await Task.Run(() => Sorter.Run(chosen, root, env.SaveJournal));
            await Done(Say.Count(j.Steps.Count, "élément rangé"), errors);
        }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { await Done("Rangement interrompu", [Sorter.Reason(x)]); }
    }

    private async void OnUndo(object sender, RoutedEventArgs e)
    {
        if (env.LastJournal() is not { } j) { await host.Tell("Annulation impossible", "Le journal du dernier rangement est illisible."); return; }
        if (await host.Ask("Annuler le dernier rangement ?", $"{Say.Count(j.Steps.Count, "élément")} {(j.Steps.Count > 1 ? "retourneront" : "retournera")} à {(j.Steps.Count > 1 ? "leur" : "son")} emplacement d’origine.", "Remettre en place", "Garder le rangement") != 0) return;
        SetBusy(true, "Remise en place");
        var errors = await Task.Run(() =>
        {
            var left = Sorter.Undo(j);
            if (left.Count == 0) File.Delete(env.JournalPath);
            return left;
        });
        await Done("Rangement annulé", errors);
    }

    private async Task Done(string title, List<string> errors)
    {
        SetBusy(false);
        if (host.Finished()) return;
        moves = []; Load();
        await host.Tell(title, errors.Count == 0 ? "Tout s’est bien passé." : Say.Left(errors));
    }
}
