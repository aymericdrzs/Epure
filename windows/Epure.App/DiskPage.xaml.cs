using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace Epure.Ui;

/// <summary>Contenu d'un disque et doublons. L'analyse ne fait que lire.</summary>
public partial class DiskPage : UserControl, IScreen
{
    private sealed record Choice(string Text, string? Path, long Used = 0) { public override string ToString() => Text; }

    private readonly MainWindow host;
    private readonly Env env;
    private readonly RowList rows = [];
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromMilliseconds(400) };
    private List<Choice> choices = [];
    private Choice? place;
    private DiskScan? scan;
    private DiskReport? report;
    private List<Duplicate>? copies;
    private bool filling, reading, restorable, gone;
    private Func<long>? goal;

    public bool Busy { get; private set; }
    public void Leave() { gone = true; clock.Stop(); if (scan != null) scan.Progress.Cancel = true; }        // rien ne continue écran fermé

    public DiskPage(MainWindow host, Env env)
    {
        this.host = host; this.env = env;
        InitializeComponent();
        Shares.IsChecked = env.Settings.Proportions;
        List.ItemsSource = rows; rows.Changed = Refresh; clock.Tick += (_, _) => Advance();
        Refresh(); FindDrives();
    }

    /// <summary>Un disque lent ou endormi ne doit pas figer la fenêtre : on le cherche à côté.</summary>
    private async void FindDrives()
    {
        List<Drive> found;
        try { found = await Task.Run(env.Drives); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { found = []; }
        choices = found.ConvertAll(d => new Choice(d.Label, d.Path, d.Used));
        Choose(choices.FirstOrDefault());
    }

    private void Choose(Choice? c)
    {
        filling = true; place = c; scan = null; report = null; copies = null; rows.Clear();
        if (c != null && !choices.Contains(c)) choices.Add(c);
        Picker.ItemsSource = new List<Choice>([.. choices.Count == 0 ? [new Choice("Aucun disque branché", null)] : choices, new Choice("Choisir un dossier…", "")]);
        Picker.SelectedItem = c ?? Picker.Items[0];
        filling = false; Refresh(); CheckRestorable();
    }

    private async void CheckRestorable()
    {
        restorable = false; Refresh();
        if (place?.Path is not { } p) return;
        var r = await Task.Run(() => DiskScan.CanUndo(p));
        if (place?.Path == p) { restorable = r; Refresh(); }
    }

    private async void OnPick(object sender, SelectionChangedEventArgs e)
    {
        if (filling || Picker.SelectedItem is not Choice c || c == place) return;
        if (c.Path != "") { if (c.Path != null) Choose(c); return; }
        filling = true; Picker.SelectedItem = place ?? Picker.Items[0]; filling = false;
        if (env.Pick("Quel dossier analyser ?", false) is not [var folder]) return;
        if (Sorter.CanSort(folder)) Choose(new Choice(Say.Name(folder), folder));
        else await host.Tell("Ce dossier ne peut pas être analysé", "Il est utilisé par Windows, par une application ou par Google Drive.");
    }

    // Lecture

    private void Advance()
    {
        if (scan == null) return;
        long done = scan.Progress.Bytes, total = goal?.Invoke() ?? 0;
        Meter.Value = total > 0 ? Math.Min(0.99, (double)done / total) : 0;
        Note.Text = total > 0 ? $"{Say.Size(done)} sur {Say.Size(total)}" : $"{scan.Progress.Files:N0} fichiers, {Say.Size(done)}";
    }

    /// <summary>Lance une lecture qu'on peut arrêter. Faux si elle a été arrêtée ou si l'écran a été quitté.</summary>
    private async Task<(bool Ended, T? Result)> Follow<T>(string title, Func<long> total, Func<T?> work) where T : class
    {
        reading = true; goal = total; Headline.Text = title; Note.Text = "Préparation…"; Meter.Value = 0; clock.Start(); Refresh();
        T? r = null; string? trouble = null;
        try { r = await Task.Run(work); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { trouble = Sorter.Reason(e); }
        clock.Stop(); reading = false;
        if (gone) return (false, null);
        Refresh();
        if (trouble != null) await host.Tell("Lecture impossible", trouble);
        return (r != null, r);
    }

    private async void OnAnalyse(object sender, RoutedEventArgs e)
    {
        if (place?.Path is not { Length: > 0 } p || reading) return;
        if (!Directory.Exists(p)) { await host.Tell("Disque introuvable", "Vérifiez qu’il est bien branché."); FindDrives(); return; }
        report = null; copies = null; rows.Clear(); var used = place.Used;
        var s = scan = new DiskScan(p);
        var (ended, r) = await Follow("Analyse en cours", () => used, s.Scan);
        if (!ended) return;
        report = r; Fill();
        if (r!.Files == 0) await host.Tell("Rien à analyser", r.Denied > 0 ? "Windows a refusé la lecture de ce dossier." : "Ce dossier est vide.");
    }

    private async void OnSearch(object sender, RoutedEventArgs e)
    {
        if (scan is not { } s || report == null || reading) return;
        var (ended, found) = await Follow("Recherche des doublons", () => s.ToRead, s.Duplicates);
        if (!ended) return;
        copies = found; Fill();
        if (found!.Count == 0) await host.Tell("Aucun doublon", "Seuls les fichiers de plus de 1 Mo sont comparés. Les projets, applications et cartes photo ne sont jamais touchés.");
    }

    private void OnStop(object sender, RoutedEventArgs e) { if (scan != null) scan.Progress.Cancel = true; }

    private List<Duplicate> Chosen => (copies ?? []).FindAll(d => d.Selected);

    private void Fill()
    {
        var root = place!.Path!.TrimEnd('\\') + "\\"; string Rel(string p) => p.StartsWith(root, StringComparison.OrdinalIgnoreCase) ? p[root.Length..].Replace("\\", " › ") : p;
        Act Show(string p) => new(() => env.Reveal(p));
        var all = new List<Section>();
        if (copies is { Count: > 0 } c)
            all.Add(new Section("Doublons", "\uE8C8", Say.Size(c.Sum(d => d.Size)), c.ConvertAll(d => new Row
                { Title = Rel(d.Path), Detail = "Identique à : " + Rel(d.Twin), Size = Say.Size(d.Size), Path = d.Path, Checkable = true, State = d.Selected, Picked = on => d.Selected = on, Reveal = Show(d.Path) })));
        if (report is { } r)
        {
            if (r.Sensitive.Count > 0) all.Add(new Section("Fichiers peut-être sensibles", "\uE7BA", "", r.Sensitive.ConvertAll(p => new Row { Title = Rel(p), Detail = "Mots de passe ou codes, d’après son nom", Path = p, Reveal = Show(p) })));
            all.Add(new Section("Par type", "\uE80A", Say.Size(r.Total), r.Kinds.ConvertAll(k => new Row { Title = k.Name, Detail = Say.Count(k.Count, "fichier"), Size = Say.Size(k.Size), Share = !env.Settings.Proportions ? null : r.Total > 0 ? (double)k.Size / r.Total : 0, Leads = k == r.Kinds[0] })));
            all.Add(new Section("Dossiers principaux", "\uE8B7", "", r.Folders.ConvertAll(f => new Row { Title = Rel(f.Path), Size = Say.Size(f.Size), Path = f.Path, Reveal = Show(f.Path) }), copies is not { Count: > 0 }));
            all.Add(new Section("Plus gros fichiers", "\uE7C3", "", r.Biggest.ConvertAll(f => new Row { Title = Path.GetFileName(f.Path), Detail = Rel(Path.GetDirectoryName(f.Path)!), Size = Say.Size(f.Size), Path = f.Path, Reveal = Show(f.Path) }), false));
        }
        rows.Fill(all); if (rows.Count > 0) List.ScrollIntoView(rows[0]);
        Refresh();
    }

    private void Refresh()
    {
        bool idle = !reading && !Busy, ready = place?.Path is { Length: > 0 }, found = copies is { Count: > 0 }; var chosen = Chosen;
        if (idle)
        {
            Headline.Text = place?.Text ?? "Disque dur";
            Note.Text = found ? $"{Say.Count(chosen.Count, "doublon coché")}, {Say.Size(chosen.Sum(d => d.Size))}. Un exemplaire de chacun reste en place."
                : report != null ? $"{Say.Count(report.Files, "fichier")}, {Say.Size(report.Total)}" + (report.Denied > 0 ? $", {Say.Count(report.Denied, "dossier illisible")}" : "")
                : ready ? "Prêt à analyser." : "Aucun disque branché.";
        }
        Advice.Text = ready ? "Épure vous montrera ce qu’il contient, ses plus gros dossiers et ses doublons. L’analyse ne modifie rien." : "Branchez un disque externe, ou choisissez un dossier dans la liste ci-dessus.";
        Visibility On(bool b) => b ? Visibility.Visible : Visibility.Collapsed;
        Empty.Visibility = On(idle && report == null); Meter.Visibility = reading ? Visibility.Visible : Visibility.Hidden;
        // Une seule action principale : analyser, puis chercher les doublons, puis les mettre de côté.
        Analyse.Visibility = On(!reading); Stop.Visibility = On(reading); Analyse.IsEnabled = idle && ready;
        Analyse.SetResourceReference(StyleProperty, report == null ? "Primary" : typeof(Button)); Analyse.Content = report == null ? "Analyser" : "Analyser de nouveau";
        Shares.Visibility = On(idle && report != null);
        Search.Visibility = On(report != null && !found); Aside.Visibility = On(found); Sort.Visibility = On(ready); Restore.Visibility = On(restorable);
        Aside.Content = $"Mettre {Say.Count(chosen.Count, "doublon")} de côté";
        Search.IsEnabled = Sort.IsEnabled = Restore.IsEnabled = Picker.IsEnabled = List.IsEnabled = idle; Aside.IsEnabled = idle && chosen.Count > 0; Back.IsEnabled = !Busy;
    }

    // Actions

    private void OnHome(object sender, RoutedEventArgs e) => host.GoHome();
    private void OnShares(object sender, RoutedEventArgs e) { env.Settings.Proportions = Shares.IsChecked == true; if (report != null) Fill(); }
    private void OnSort(object sender, RoutedEventArgs e) { if (place?.Path is { Length: > 0 } p) host.OpenSort(p); }

    private async Task Run(string title, Func<(string Title, List<string> Errors)> work)
    {
        Busy = true; Refresh(); Headline.Text = title; Note.Text = "Ne débranchez pas le disque.";
        var (t, errors) = await Task.Run(work);
        Busy = false; scan = null; report = null; copies = null; rows.Clear(); CheckRestorable();
        if (host.Finished()) return;
        await host.Tell(t, errors.Count == 0 ? "Relancez l’analyse pour voir le nouvel état du disque." : Say.Left(errors));
    }

    private async void OnAside(object sender, RoutedEventArgs e)
    {
        var items = Chosen;
        if (scan is not { } s || items.Count == 0) return;
        if (await host.Ask($"Mettre {Say.Count(items.Count, "doublon")} de côté ?", $"Ils iront dans « {DiskScan.Quarantine} \\ Doublons » sur le même disque. Rien n’est supprimé : l’espace ne sera libéré que si vous supprimez ce dossier vous-même.", "Mettre de côté", "Annuler") != 0) return;
        await Run("Déplacement en cours", () => { var (n, errors) = s.SetAside(items); return (Say.Count(n, "doublon") + " mis de côté", errors); });
    }

    private async void OnRestore(object sender, RoutedEventArgs e)
    {
        if (place?.Path is not { } p) return;
        if (await host.Ask("Remettre les doublons à leur place ?", "Ceux que vous avez déjà supprimés ne peuvent pas revenir.", "Remettre en place", "Annuler") != 0) return;
        await Run("Remise en place", () => ("Doublons remis en place", DiskScan.Undo(p)));
    }
}
