using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Epure.Ui;

namespace Epure.Rendus;

/// <summary>Se sert de l'app comme une personne, sur de faux fichiers : clique, vérifie sur le disque, photographie chaque écran.</summary>
internal static class Program
{
    internal static readonly bool OnGitHub = Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true";
    private static int failures, count;
    private static string output = "";
    private static App app = null!;
    private static MainWindow window = null!;

    [STAThread]
    private static int Main(string[] args)
    {
        Console.OutputEncoding = Encoding.UTF8;
        if (args is ["essai", var exe, var images])
        {
            output = Path.GetFullPath(images); Directory.CreateDirectory(output);
            var t = new Thread(() => { try { Essai.Run(exe, output); } catch (Exception e) { Check(false, $"arrêt inattendu : {e.GetType().Name} : {e.Message} {Where(e)}"); Essai.Photo("essai-arret"); } finally { Essai.Kill(); } });
            t.SetApartmentState(ApartmentState.MTA); t.Start(); t.Join();
            return Finish("Fichier unique");
        }
        output = Path.GetFullPath(args.Length > 0 ? args[0] : "rendus"); Directory.CreateDirectory(output);
        App.Driven = true; App.UseFrench();
        app = new App(); app.InitializeComponent(); app.ShutdownMode = ShutdownMode.OnExplicitShutdown;
        SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
        app.DispatcherUnhandledException += (_, e) => { e.Handled = true; Check(false, $"erreur dans l'app : {e.Exception.GetType().Name} : {e.Exception.Message} {Where(e.Exception)}"); };
        var tmp = Path.Combine(Disk.Real(Path.GetTempPath())!, "epure-rendus-" + Guid.NewGuid().ToString("N"));
        try { Tour(tmp); }
        catch (Exception e) { Check(false, $"arrêt inattendu : {e.GetType().Name} : {e.Message} {Where(e)}"); Photo("arret"); }
        finally { try { Directory.Delete(tmp, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
        return Finish("Interface");
    }

    private static int Finish(string title)
    {
        Console.WriteLine(failures == 0 ? $"TOUT PASSE ({count} vérifications)" : $"{failures} échec(s) sur {count}");
        if (OnGitHub) Console.WriteLine($"::notice title={title}::{count - failures} réussies, {failures} échouées");
        return failures == 0 ? 0 : 1;
    }

    private static string Where(Exception e) => string.Join(" < ", (e.ToString().Split('\n')).Where(l => l.Contains(" at Epure")).Take(4).Select(l => l.Trim()));

    internal static void Check(bool ok, string what)
    {
        count++; Console.WriteLine((ok ? "ok    " : "ÉCHEC ") + what);
        if (ok) return;
        failures++;
        if (OnGitHub) Console.WriteLine("::error title=Interface::" + what.Replace("%", "%25").Replace("\r", "").Replace("\n", "%0A"));
    }

    // Gestes

    private static void Wait(double seconds)
    {
        var f = new DispatcherFrame(); var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
        t.Tick += (_, _) => { t.Stop(); f.Continue = false; }; t.Start(); Dispatcher.PushFrame(f);
    }
    private static bool Until(Func<bool> done, double max = 8)
    {
        for (var end = DateTime.Now.AddSeconds(max); DateTime.Now < end; Wait(0.05)) if (done()) return true;
        return done();
    }
    private static IEnumerable<DependencyObject> All(DependencyObject o)
    {
        yield return o;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) foreach (var c in All(VisualTreeHelper.GetChild(o, i))) yield return c;
    }
    private static IEnumerable<T> Seen<T>() where T : UIElement => All(window).OfType<T>().Where(e => e.IsVisible);
    private static string Text(DependencyObject o) => string.Join(" ", All(o).OfType<TextBlock>().Select(t => t.Text));
    private static bool Shows(string s) => Seen<TextBlock>().Any(t => t.Text.Contains(s));
    private static T Named<T>(string name) where T : FrameworkElement => Seen<T>().First(e => e.Name == name);

    /// <summary>Clic par l'accessibilité, comme un lecteur d'écran : le bouton doit exister, être visible et actif.</summary>
    private static void Click(string text)
    {
        // Une question ouverte masque la page : seuls ses boutons comptent.
        var here = (SheetOpen ? All((DependencyObject)window.FindName("Sheet")) : All(window)).OfType<Button>().Where(x => x.IsVisible).ToList();
        var b = here.Find(x => Text(x).Trim('\uE76B', ' ') == text) ?? here.Find(x => Text(x).Contains(text));
        if (b is not { IsEnabled: true }) { Check(false, $"bouton « {text} » {(b == null ? "introuvable" : "inactif")}"); return; }
        ((IInvokeProvider)new ButtonAutomationPeer(b).GetPattern(PatternInterface.Invoke)).Invoke(); Wait(0.25);
    }
    private static bool SheetOpen => ((UIElement)window.FindName("Sheet")).IsVisible;
    private static void Answer(string title, string button)
    {
        if (!Until(() => SheetOpen && Shows(title))) { Check(false, $"question « {title} » absente"); return; }
        Click(button);
    }
    private static void Choose(string combo, string item)
    {
        var c = Named<ComboBox>(combo); var i = c.Items.Cast<object>().FirstOrDefault(x => x.ToString()!.StartsWith(item));
        if (i == null) { Check(false, $"« {item} » absent de la liste {combo}"); return; }
        c.SelectedItem = i; Wait(0.3);
    }
    private static void Photo(string name)
    {
        window.UpdateLayout(); Wait(0.15);
        var root = (FrameworkElement)window.Content; const double k = 1.25;
        var b = new RenderTargetBitmap((int)(root.ActualWidth * k), (int)(root.ActualHeight * k), 96 * k, 96 * k, PixelFormats.Pbgra32); b.Render(root);
        var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(b));
        using var f = File.Create(Path.Combine(output, $"{name}-{(app.Dark ? "sombre" : "clair")}.png")); e.Save(f);
    }

    private sealed class FakeBin : IBin
    {
        public long Held = 1_500_000_000; public readonly List<string> Sent = [];
        public (long Size, long Count) Measure() => (Held, Held > 0 ? 24 : 0);
        public void Empty() => Held = 0;
        public bool Send(string p) { Sent.Add(Path.GetFileName(p)); if (Directory.Exists(p)) Directory.Delete(p, true); else File.Delete(p); return true; }
    }
    private static List<Row> Lines() => [.. Named<ListBox>("List").Items.Cast<Row>()];
    private static void Tick(string title)
    {
        var box = Seen<CheckBox>().FirstOrDefault(c => c.DataContext is Row { IsHeader: false } r && r.Title == title);
        if (box == null) { Named<ListBox>("List").ScrollIntoView(Lines().Find(r => r.Title == title)); Wait(0.3); box = Seen<CheckBox>().FirstOrDefault(c => c.DataContext is Row { IsHeader: false } r && r.Title == title); }
        if (box == null) { Check(false, $"case « {title} » introuvable"); return; }
        ((IToggleProvider)new CheckBoxAutomationPeer(box).GetPattern(PatternInterface.Toggle)).Toggle(); Wait(0.2);
    }

    // Décor

    internal static void Put(string dir, string rel, int size, byte value = 7, string? date = null)
    {
        var p = Path.Combine(dir, rel.Replace('/', '\\')); Directory.CreateDirectory(Path.GetDirectoryName(p)!);
        var d = new byte[size]; Array.Fill(d, value); File.WriteAllBytes(p, d);
        if (date != null) File.SetLastWriteTime(p, DateTime.Parse(date));
    }
    internal static List<string> Tree(string dir) => [.. Directory.EnumerateFileSystemEntries(dir, "*", SearchOption.AllDirectories).Select(p => p[(dir.Length + 1)..].Replace('\\', '/')).Order(StringComparer.Ordinal)];

    private static void Tour(string tmp)
    {
        string downloads = Path.Combine(tmp, "Téléchargements"), disk = Path.Combine(tmp, "Mon disque"), other = Path.Combine(tmp, "Archives");
        foreach (var (f, s) in new[] { ("Facture internet 2026-03-14.pdf", 184_000), ("Rapport de stage.docx", 412_000), ("cours histoire.pdf", 2_300_000), ("photo de vacances.jpg", 3_800_000), ("police Bodoni.otf", 96_000), ("affiche théâtre.psd", 41_000_000),
                                       ("film.mkv", 72_000_000), ("drôle meme.jpg", 240_000), ("données.zip", 5_100_000), ("notes.txt", 2_000), ("budget 2025.xlsx", 58_000), ("Capture d’écran 2026-01-05.png", 910_000), ("Setup.exe", 6_400_000) }) Put(downloads, f, s);
        Put(downloads, "Typo Libre/a.otf", 80_000);
        foreach (var f in new[] { "01 École/Projets/Affiche/x.psd", "03 Documents/Factures/a.pdf", "05 Bibliothèque/Typographies/a.otf" }) Put(other, f, 3000);
        Put(disk, "Vidéos/vacances.mp4", 48_000_000, 1); Put(disk, "a supprimer/vacances.mp4", 48_000_000, 1); Put(disk, "Projet court-métrage/montage.prproj", 90_000, 2); Put(disk, "Projet court-métrage/rush 01.mov", 36_000_000, 3); Put(disk, "vrac/rush 01.mov", 36_000_000, 3);
        Put(disk, "Fournée 1/100NCD80/DSC_0001.nef", 9_000_000, 4); Put(disk, "Fournée 2/100NCD80/DSC_0001.nef", 9_000_000, 4); Put(disk, "Musique/album/01.mp3", 7_000_000, 5); Put(disk, "copie/01.mp3", 7_000_000, 5); Put(disk, "Mots de passe.csv", 400, 6); Put(disk, "Documents/rapport.pdf", 1_800_000, 8);

        var profile = Path.Combine(tmp, "Profil"); var bin = new FakeBin(); var opened = false; const string chrome = "Local/Google/Chrome/User Data/Default/";
        Put(profile, chrome + "Cache/Cache_Data/f_1", 22_000_000); Put(profile, chrome + "Code Cache/js/1", 8_000_000); Put(profile, chrome + "Login Data", 400); Put(profile, "Roaming/discord/Cache/Cache_Data/1", 96_000_000); Put(profile, "Local/NVIDIA/DXCache/1.nvph", 64_000_000);
        Put(profile, "Local/Temp/vieux.tmp", 28_000_000, 7, "2026-01-05"); File.SetCreationTime(Path.Combine(profile, "Local", "Temp", "vieux.tmp"), new DateTime(2026, 1, 5)); Put(profile, "Local/Temp/neuf.tmp", 3_000_000); Put(profile, "Local/CrashDumps/jeu.dmp", 12_000_000); Put(profile, "Windows/Temp/x.log", 40_000_000);
        string? revealed = null; string[] pick = [];
        var store = false; string? refusal = null; var started = new List<string>();
        var programs = new List<Listed> { new("1", "Causette", "Causette Inc.", "", "x", "", 160_000_000), new("2", "Atelier Vidéo 2027", "Studio Exemple", "", "x", "", 7_900_000_000), new("3", "Hadès", "Studio Jeu", "", "steam://uninstall/1", "", 0), new("4", "Microsoft Visual C++ 2013 Redistributable (x64)", "Microsoft Corporation", "", "x", "", 21_000_000) };
        var env = new Env
        {
            Downloads = downloads, JournalPath = Path.Combine(tmp, "données", "dernier-rangement.json"), Profiles = new ProfileStore(Path.Combine(tmp, "données", "profils.json")), Settings = new Settings(Path.Combine(tmp, "données", "reglages.json")),
            Pick = (_, _) => pick, Drives = () => [new Drive(disk, "Mon disque (E:)", 200_000_000)], SystemDrive = () => (494L << 30, 117L << 30), Reveal = p => revealed = p,
            Cleaner = new Cleaner(Path.Combine(profile, "Local"), Path.Combine(profile, "Roaming"), Path.Combine(profile, "Local", "Temp"), Path.Combine(profile, "Windows"), bin), OpenStorage = () => opened = true,
            Installed = () => [.. programs], StartUninstaller = e => { if (refusal == null) started.Add(e.Name); return refusal; }, OpenApps = () => store = true,
            Leftovers = new Leftovers(Path.Combine(profile, "Local"), Path.Combine(profile, "Roaming"), Path.Combine(profile, "Moi"), Path.Combine(profile, "Moi", "Documents"), [], bin, () => [.. programs]),
        };
        app.UseTheme(false); window = new MainWindow(env); window.Show(); Wait(0.6);

        // Accueil
        Check(Shows("Que voulez-vous faire") && Shows("117 Go") && Shows("libres sur 494 Go"), "accueil et place libre"); Photo("accueil");
        app.UseTheme(true); Photo("accueil"); app.UseTheme(false);

        // Rangement
        Click("Ranger Téléchargements"); Check(Until(() => Shows("14 éléments à ranger")), "aperçu : 14 éléments"); Photo("ranger");
        Check(Seen<Button>().Any(b => Text(b) == "Ranger 14 éléments"), "le bouton annonce le nombre");
        var box = Seen<CheckBox>().First(c => c.DataContext is Row { IsHeader: false }); var row = (Row)box.DataContext;
        ((IToggleProvider)new CheckBoxAutomationPeer(box).GetPattern(PatternInterface.Toggle)).Toggle(); Wait(0.2);
        Check(row.Checked == false && Seen<Button>().Any(b => Text(b) == "Ranger 13 éléments"), $"décocher « {row.Title} » le garde en place");
        row.Reveal!.Execute(null); Check(revealed == row.Path, "afficher dans l'Explorateur");
        var kept = row.Title;
        Choose("Profiles", "Études et création"); Check(Until(() => Shows("05 Bibliothèque › Films")) && Shows("faute de dossier"), "autre profil, autre aperçu"); Photo("ranger-etudes");
        app.UseTheme(true); Photo("ranger-etudes"); app.UseTheme(false);
        Choose("Dates", "Par mois"); Check(Shows($"05 Bibliothèque › Films › {DateTime.Now:yyyy} › {DateTime.Now:yyyy-MM}"), "sous-dossiers par mois"); Choose("Dates", "Sans date");
        Choose("Profiles", "Bureautique : année, mois, semaine"); Check(Until(() => Shows("2026 › 03 Mars › Du 09 au 15 (semaine 11)")) && Shows("daté du"), "archive de bureau par semaine"); Photo("ranger-bureau");
        Choose("Profiles", "Épure"); Until(() => Shows("14 éléments") || Shows("13 éléments"));

        // Modifier le profil
        Click("Modifier ce profil"); Photo("ranger-edition"); Click("Ajouter");
        Named<TextBox>("FolderName").Text = "Projets/Essai"; Named<TextBox>("Types").Text = ".ZIP, docx"; Named<ListBox>("Tree").Focus(); Keyboard.Focus(Named<ListBox>("Tree")); Wait(0.3);
        var added = env.Profiles.Current(true).Shelves[^1];
        if (added.Path != "Projets/Essai")          // la perte de focus ne passe pas toujours sans écran : on valide avec Entrée
        {
            Named<TextBox>("FolderName").RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!, 0, Key.Enter) { RoutedEvent = Keyboard.KeyDownEvent }); Wait(0.3);
            added = env.Profiles.Current(true).Shelves[^1];
        }
        Check(added.Path == "Projets/Essai" && added.Exts.SequenceEqual(["zip", "docx"]), $"dossier ajouté au profil : {added.Path}, {string.Join(" ", added.Exts)}");
        Click("Dupliquer"); Answer("Dupliquer « Épure »", "Enregistrer"); Check(Until(() => env.Profiles.Current(true).Name == "Épure copie"), "profil dupliqué");
        Click("Supprimer"); Answer("Supprimer le profil", "Supprimer"); Check(Until(() => env.Profiles.Current(true).Id == "epure"), "copie supprimée, retour au profil Épure");
        Click("Rétablir"); Answer("Rétablir le profil", "Rétablir"); Check(Until(() => env.Profiles.Current(true).Same(Profile.Builtin("epure"))), "profil d'origine rétabli"); Click("Terminer");

        // Copier l'arborescence d'un disque
        pick = [other]; Choose("Profiles", "Copier l’arborescence"); Until(() => SheetOpen); Photo("copier-disque"); Answer("Nouveau profil : 7 dossiers", "Enregistrer");
        Check(Until(() => env.Profiles.Current(true) is { Kind: Kind.mirror, Name: "Archives" }) && Until(() => Shows("L’arborescence de votre disque")), "profil copié d'un disque");
        Choose("Profiles", "Épure"); Until(() => Shows("14 éléments à ranger"));

        // Ranger pour de bon, puis annuler
        var before = Tree(downloads); Click("Ranger 14 éléments"); Until(() => SheetOpen); Photo("ranger-question"); Answer("Ranger 14 éléments ?", "Annuler"); Wait(0.3);
        Check(!SheetOpen && Tree(downloads).SequenceEqual(before), "« Annuler » ne déplace rien");
        Click("Ranger 14 éléments"); Answer("Ranger 14 éléments ?", "Ranger"); Until(() => Shows("14 éléments rangés")); Photo("ranger-fini");
        Check(File.Exists(Path.Combine(downloads, "Important", "Facture internet 2026-03-14.pdf")) && File.Exists(Path.Combine(downloads, "Typographies", "Typo Libre", "a.otf")), "fichiers rangés sur le disque"); Answer("14 éléments rangés", "OK");
        Check(Until(() => Shows("Tout est déjà rangé ici")), "plus rien à ranger"); Photo("ranger-vide");
        Click("Annuler le dernier rangement"); Answer("Annuler le dernier rangement ?", "Remettre en place"); Answer("Rangement annulé", "OK");
        Check(Tree(downloads).SequenceEqual(before) && !File.Exists(env.JournalPath), "annulation : tout est revenu, à l'identique");
        Click("Accueil"); Check(Shows("Que voulez-vous faire"), "retour à l'accueil");

        // Dossiers refusés ou choisis
        pick = [Environment.GetFolderPath(Environment.SpecialFolder.Windows)]; Click("Ranger un autre dossier"); Answer("Ce dossier ne peut pas être rangé", "OK"); Check(Shows("Que voulez-vous faire"), "dossier de Windows refusé");

        // Disque
        Click("Disque dur"); Check(Until(() => Shows("Mon disque (E:)") && Shows("Prêt à analyser")), "disque proposé"); Photo("disque");
        app.UseTheme(true); Photo("disque"); app.UseTheme(false);
        var full = Tree(disk); Click("Analyser"); Check(Until(() => Shows("Par type") && Shows("Fichiers peut-être sensibles")), "contenu du disque"); Photo("disque-contenu"); app.UseTheme(true); Photo("disque-contenu"); app.UseTheme(false);
        bool Barred() => Lines().Any(r => r.Share != null); var shares = Named<CheckBox>("Shares"); void Flip() { ((IToggleProvider)new CheckBoxAutomationPeer(shares).GetPattern(PatternInterface.Toggle)).Toggle(); shares.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent)); Wait(0.3); }
        Check(Barred() && shares.IsChecked == true, "proportions montrées au départ"); Flip(); Check(!Barred() && !new Settings(Path.Combine(tmp, "données", "reglages.json")).Proportions, "option décochée : barres cachées, choix retenu"); Photo("disque-sans-proportions"); Flip(); Check(Barred(), "option recochée");
        Click("Chercher les doublons"); Check(Until(() => Shows("3 doublons cochés")) && Shows("Identique à : Projet court-métrage › rush 01.mov"), "doublons trouvés, projet et Fournées épargnés"); Photo("doublons");
        app.UseTheme(true); Photo("doublons"); app.UseTheme(false);
        Click("Mettre 3 doublons de côté"); Until(() => SheetOpen); Photo("doublons-question"); Answer("Mettre 3 doublons de côté ?", "Mettre de côté"); Until(() => Shows("3 doublons mis de côté"));
        Check(File.Exists(Path.Combine(disk, "_À vérifier", "Doublons", "vrac", "rush 01.mov")) && File.Exists(Path.Combine(disk, "Projet court-métrage", "rush 01.mov")), "doublons déplacés, exemplaires gardés"); Answer("3 doublons mis de côté", "OK");
        Check(Until(() => Seen<Button>().Any(b => Text(b) == "Remettre les doublons")), "remise en place proposée");
        Click("Remettre les doublons"); Answer("Remettre les doublons à leur place ?", "Remettre en place"); Answer("Doublons remis en place", "OK"); Check(Tree(disk).SequenceEqual(full), "disque revenu à l'identique");
        Click("Ranger…"); Check(Until(() => Shows("Ranger Mon disque")), "ranger le disque analysé"); Click("Accueil");

        // Nettoyage
        Click("Nettoyer"); Check(Until(() => Shows("peuvent être libérés")) && Shows("Google Chrome") && Shows("Géré par Windows"), "éléments à nettoyer"); Photo("nettoyer");
        app.UseTheme(true); Photo("nettoyer"); app.UseTheme(false);
        Check(!Named<Button>("Go").IsEnabled && Lines().TrueForAll(r => r.State != true), "rien n'est coché d'avance");
        Check(!Lines().Find(r => r.Title == "Fichiers temporaires de Windows")!.Checkable, "fichiers de Windows sans case à cocher");
        Click("Réglages de stockage"); Check(opened, "réglages de stockage de Windows");
        var dirty = Tree(profile); Tick("Google Chrome"); Tick("Fichiers temporaires"); Click("Nettoyer 5"); Until(() => SheetOpen); Photo("nettoyer-question"); Answer("Nettoyer", "Annuler"); Wait(0.3);
        Check(Tree(profile).SequenceEqual(dirty), "« Annuler » ne retire rien");
        Click("Nettoyer 5"); Answer("Nettoyer", "Définitivement"); Until(() => Shows("libérés") && SheetOpen); Photo("nettoyer-fini"); Answer("libérés", "OK");
        Check(!Directory.Exists(Path.Combine(profile, "Local", "Google", "Chrome", "User Data", "Default", "Cache")) && File.Exists(Path.Combine(profile, "Local", "Google", "Chrome", "User Data", "Default", "Login Data")) && File.Exists(Path.Combine(profile, "Local", "Temp", "neuf.tmp")) && !File.Exists(Path.Combine(profile, "Local", "Temp", "vieux.tmp")), "cache retiré, mots de passe et fichier récent gardés");
        Check(Until(() => Shows("peuvent être libérés") && !Shows("Google Chrome")), "liste relue"); Tick("Contenu de la corbeille"); Click("Nettoyer 1"); Until(() => SheetOpen); Photo("nettoyer-corbeille"); Answer("Vider la corbeille ?", "Vider"); Answer("libérés", "OK");
        Check(bin.Held == 0 && bin.Sent.Count == 0, "corbeille vidée");
        Until(() => Shows("discord")); Tick("discord"); Click("Nettoyer 9"); Answer("Nettoyer", "Corbeille"); Answer("retirés", "OK"); Check(bin.Sent.SequenceEqual(["Cache"]), "envoi à la corbeille"); Until(() => Shows("peuvent être libérés")); Click("Accueil");

        // Désinstallation
        foreach (var f in new[] { "Local/Causette/cache.bin", "Roaming/Causette/réglages.json" }) Put(profile, f, 9_000_000); Put(profile, "Moi/Documents/Causette/lettre.docx", 20_000);
        Click("Désinstaller"); Check(Until(() => Shows("3 logiciels, du plus lourd")) && Shows("Causette") && Shows("Composants partagés"), "liste des logiciels"); Photo("desinstaller"); app.UseTheme(true); Photo("desinstaller"); app.UseTheme(false);
        Check(Lines().Where(r => !r.IsHeader).Select(r => r.Title).SequenceEqual(["Atelier Vidéo 2027", "Causette", "Hadès"]) && Lines().Where(r => !r.IsHeader).All(r => r.Do != null), "du plus lourd au plus léger, composants repliés");
        Click("Apps du Microsoft Store"); Check(store, "réglages des apps de Windows");
        void Uninstall(string n) { Lines().Find(r => r.Title == n)!.Do!.Execute(null); Until(() => SheetOpen); }
        Uninstall("Causette"); Photo("desinstaller-question"); Answer("Désinstaller Causette ?", "Annuler"); Check(started.Count == 0, "« Annuler » n'ouvre rien");
        refusal = "Vous avez refusé l’autorisation demandée par Windows."; Uninstall("Causette"); Answer("Désinstaller Causette ?", "Désinstaller"); Answer("La désinstallation n’a pas commencé", "OK"); Check(Shows("3 logiciels"), "refus expliqué, retour à la liste"); refusal = null;
        Uninstall("Causette"); Answer("Désinstaller Causette ?", "Désinstaller"); Check(started.SequenceEqual(["Causette"]) && Shows("Désinstallation en cours"), "désinstalleur ouvert"); Wait(1.5); Check(Shows("Désinstallation en cours"), "Épure attend la fin"); Photo("desinstaller-attente");
        Click("Ne plus attendre"); Check(Until(() => Shows("3 logiciels")), "désinstallation abandonnée : retour à la liste");
        Uninstall("Causette"); Answer("Désinstaller Causette ?", "Désinstaller"); programs.RemoveAll(p => p.Name == "Causette");
        Check(Until(() => Shows("Voici ce qui reste")) && Shows("À vérifier vous-même") && Lines().TrueForAll(r => r.State != true), "restes trouvés, rien de coché");
        var box2 = Seen<CheckBox>().First(c => c.DataContext is Row { IsHeader: true }); ((IToggleProvider)new CheckBoxAutomationPeer(box2).GetPattern(PatternInterface.Toggle)).Toggle(); Wait(0.2); Photo("desinstaller-restes");
        bin.Sent.Clear(); Click("Mettre 17,2 Mo"); Until(() => SheetOpen); Photo("desinstaller-corbeille"); Answer("Mettre 2 dossiers à la corbeille ?", "Corbeille"); Answer("17,2 Mo retirés", "OK");
        Check(bin.Sent.SequenceEqual(["Causette", "Causette"]) && File.Exists(Path.Combine(profile, "Moi", "Documents", "Causette", "lettre.docx")), "restes à la corbeille, documents gardés");
        Click("Revenir à la liste"); Check(Until(() => Shows("2 logiciels, du plus lourd")), "liste relue"); Click("Accueil");

        // Petite fenêtre, puis fermeture
        window.Width = window.MinWidth; window.Height = window.MinHeight; Wait(0.3); Photo("accueil-petit"); Click("Ranger Téléchargements"); Until(() => Shows("éléments à ranger")); Click("Modifier ce profil"); Photo("ranger-petit");
        // Portable 1366 × 768 agrandi à 125 % : il reste 1092 × 566
        window.Fit(new Size(1092, 566)); Wait(0.3); Check(window.ActualHeight < 567, $"la fenêtre tient sur un petit écran ({window.ActualHeight:0})"); Photo("ranger-ecran-bas"); Click("Terminer"); Click("Accueil"); Photo("accueil-ecran-bas");
        var closed = false; window.Closed += (_, _) => closed = true; window.Close(); Check(Until(() => closed, 5), "la fenêtre se ferme, rien ne reste en arrière-plan");
    }
}
