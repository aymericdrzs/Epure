namespace Epure.Tests;

/// <summary>Nettoyage, sur un faux profil d'utilisateur et une fausse corbeille.</summary>
internal static class Cleaning
{
    private sealed class FakeBin(string dir) : IBin
    {
        public List<string> Log = []; public long Held = 5000;
        public (long, long) Measure() => (Held, Held > 0 ? 1 : 0);
        public void Empty() { Held = 0; Log.Add("vidée"); }
        public bool Send(string p)
        {
            Directory.CreateDirectory(dir); var to = Path.Combine(dir, Guid.NewGuid().ToString("N")); Log.Add(Path.GetFileName(p));
            if (Directory.Exists(p)) Directory.Move(p, to); else File.Move(p, to);
            return true;
        }
    }

    private static void Age(string path, int days)
    {
        var t = DateTime.Now.AddDays(-days);
        foreach (var f in Directory.Exists(path) ? Directory.GetFiles(path, "*", SearchOption.AllDirectories) : [path]) { File.SetCreationTime(f, t); File.SetLastWriteTime(f, t); }
        if (!Directory.Exists(path)) return;
        foreach (var d in Directory.GetDirectories(path, "*", SearchOption.AllDirectories).Append(path)) { Directory.SetCreationTime(d, t); Directory.SetLastWriteTime(d, t); }
    }

    public static void Run(string dir)
    {
        string local = Path.Combine(dir, "Local"), roaming = Path.Combine(dir, "Roaming"), temp = Path.Combine(local, "Temp"), windows = Path.Combine(dir, "Windows");
        T.Put(temp, "vieux/a.tmp", 3000); File.SetAttributes(T.Put(temp, "vieux/b.tmp"), FileAttributes.ReadOnly); T.Put(temp, "seul.log", 200); T.Put(temp, "mixte/ancien.tmp"); T.Put(temp, "lié/x.tmp"); T.Put(temp, "ouvert/x.tmp"); T.Put(temp, "ouvert/y.tmp");
        File.SetAttributes(Path.Combine(temp, "vieux", "b.tmp"), FileAttributes.Normal);
        T.Put(dir, "Documents/roman.docx"); T.Command("cmd", "/c", "mklink", "/J", Path.Combine(temp, "lié", "jonction"), Path.Combine(dir, "Documents")); T.Command("cmd", "/c", "mklink", "/J", Path.Combine(temp, "jonction"), Path.Combine(dir, "Documents"));
        foreach (var d in new[] { "vieux", "seul.log", "mixte", "ouvert" }) Age(Path.Combine(temp, d), 30);
        File.SetAttributes(Path.Combine(temp, "vieux", "b.tmp"), FileAttributes.ReadOnly);
        T.Put(temp, "mixte/récent.tmp"); T.Put(temp, "extrait/vieille date.txt", date: "2020-01-01"); T.Put(temp, "neuf.tmp");

        const string chrome = "Google/Chrome/User Data/Default/";
        T.Put(local, chrome + "Cache/Cache_Data/f_1", 4000); T.Put(local, chrome + "Code Cache/js/1", 1000); T.Put(local, chrome + "Network/Cookies"); T.Put(local, chrome + "Login Data"); T.Put(local, chrome + "History"); T.Put(local, chrome + "Bookmarks"); T.Put(local, chrome + "Service Worker/CacheStorage/x");
        T.Put(local, "Mozilla/Firefox/Profiles/ab.default/cache2/entries/1", 900); T.Put(roaming, "Mozilla/Firefox/Profiles/ab.default/places.sqlite");
        T.Put(roaming, "discord/Cache/Cache_Data/1", 700); T.Put(roaming, "discord/GPUCache/1", 300); T.Put(roaming, "discord/Local Storage/1"); T.Put(roaming, "MonApp/Cache/projet.dat"); T.Put(roaming, "Piège/GPUCache/Login Data");
        T.Put(local, "Packages/MSTeams_8wek/LocalCache/EBWebView/Default/Code Cache/1", 250); T.Put(local, "Programs/Outil/GPUCache/1"); T.Put(local, "Packages/MicrosoftWindows.Client.CBS_cw5/LocalState/EBWebView/GPUCache/1");
        T.Put(local, "NVIDIA/DXCache/1.nvph", 800); T.Put(local, "NVIDIA/DXCache/2.nvph", 800); T.Put(dir, "LocalLow/NVIDIA/PerDriverVersion/DXCache/3.nvph", 800); T.Put(local, "D3DSCache/app/1", 150);
        T.Put(local, "CrashDumps/jeu.dmp", 600); T.Put(windows, "Temp/x.log", 500);
        T.Command("cmd", "/c", "mklink", "/J", Path.Combine(roaming, "Lien"), Path.Combine(dir, "Documents"));

        var bin = new FakeBin(Path.Combine(dir, "corbeille")); var c = new Cleaner(local, roaming, temp, windows, bin, 1);
        var before = T.Tree(dir); var all = c.Scan(); Junk Get(string n) => all.Find(j => j.Name == n) ?? throw new InvalidOperationException("absent : " + n);
        T.Check(T.Tree(dir).SequenceEqual(before) && bin.Log.Count == 0, "la recherche ne modifie rien");
        T.Same(all.Select(j => $"{j.Kind} {j.Name} {j.Size}"), ["Bin Contenu de la corbeille 5000", "Temp Fichiers temporaires 3500", "Browsers Google Chrome 5000", "Browsers Firefox 900", "Apps discord 1000", "Apps MSTeams 250", "Apps Piège 100",
            "Graphics NVIDIA 2400", "Graphics DirectX 150", "Reports Rapports d’erreur 600", "System Fichiers temporaires de Windows 500"], "éléments trouvés, par catégorie et taille");
        T.Check(all.TrueForAll(j => !j.Selected), "rien n'est coché d'avance");
        T.Same(Get("Fichiers temporaires").Units.Select(p => Path.GetFileName(p)!).Order(), ["ouvert", "seul.log", "vieux"], "temporaires : récents, extraits aujourd'hui et liens laissés");
        T.Check(new Cleaner(local, roaming, temp, windows, bin).Scan().TrueForAll(j => j.Kind == CleanKind.Bin), "les miettes ne sont pas montrées");

        // Garde-fou
        foreach (var (k, p) in new[] { (CleanKind.Temp, temp), (CleanKind.Temp, Path.Combine(dir, "Documents")), (CleanKind.Temp, temp + @"\..\Google"), (CleanKind.Temp, Path.Combine(temp, "vieux", "a.tmp")), (CleanKind.Apps, local), (CleanKind.Apps, Path.Combine(roaming, "discord")),
                                       (CleanKind.Apps, Path.Combine(roaming, "discord", "Local Storage")), (CleanKind.Apps, Path.Combine(roaming, "MonApp", "Cache")), (CleanKind.Apps, Path.Combine(local, "Programs", "Outil", "GPUCache")), (CleanKind.Graphics, Path.Combine(local, "NVIDIA", "DXCache")),
                                       (CleanKind.Browsers, Path.Combine(local, chrome.Replace('/', '\\') + "Network")), (CleanKind.System, Path.Combine(windows, "Temp")), (CleanKind.Temp, Path.Combine(temp, "jonction", "roman.docx")) })
            T.Check(!c.Allowed(k, p), $"suppression refusée : {k} {p.Replace(dir, "")}");
        T.Check(!new Cleaner(local, roaming, Path.Combine(dir, "Documents"), windows, bin, 1).Allowed(CleanKind.Temp, Path.Combine(dir, "Documents", "roman.docx")), "un dossier TEMP mal réglé n'est jamais vidé");
        var forged = c.Clean([new Junk(CleanKind.Apps, "Faux", "", [Path.Combine(dir, "Documents")], 1), new Junk(CleanKind.System, "Windows", "", [Path.Combine(windows, "Temp")], 1)], true);
        T.Check(forged.Freed == 0 && forged.Left.Count == 2 && T.Tree(dir).SequenceEqual(before), "une ligne falsifiée ne supprime rien");

        // App ouverte : son cache reste entier
        using (new FileStream(Path.Combine(roaming, "discord", "Cache", "Cache_Data", "1"), FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite | FileShare.Delete))
        using (new FileStream(Path.Combine(temp, "ouvert", "y.tmp"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (new FileStream(Path.Combine(local, "NVIDIA", "DXCache", "1.nvph"), FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            var r = c.Clean([Get("discord"), Get("Fichiers temporaires"), Get("NVIDIA"), Get("Piège")], true);
            T.Check(File.Exists(Path.Combine(roaming, "discord", "Cache", "Cache_Data", "1")) && !Directory.Exists(Path.Combine(roaming, "discord", "GPUCache")), "app ouverte : dossier de cache laissé entier");
            T.Check(File.Exists(Path.Combine(temp, "ouvert", "x.tmp")) && !Directory.Exists(Path.Combine(temp, "vieux")) && !File.Exists(Path.Combine(temp, "seul.log")), "temporaires : un dossier ouvert reste entier, les autres partent, lecture seule comprise");
            T.Check(File.Exists(Path.Combine(local, "NVIDIA", "DXCache", "1.nvph")) && !File.Exists(Path.Combine(local, "NVIDIA", "DXCache", "2.nvph")), "cache graphique : fichier par fichier");
            T.Check(File.Exists(Path.Combine(roaming, "Piège", "GPUCache", "Login Data")), "un cache qui contient des mots de passe est refusé");
            T.Check(r.Freed == 300 + 3300 + 1600 && r.Left.Count == 4 && r.Left[0].StartsWith("Fichiers temporaires : 1") && r.Left[1].Contains("fermez l’app"), $"place libérée et restes annoncés : {r.Freed}, {string.Join(" ; ", r.Left)}");
        }

        // Un fichier temporaire redevenu récent entre la recherche et le nettoyage
        File.WriteAllText(Path.Combine(temp, "ouvert", "x.tmp"), "repris"); c.Clean([Get("Fichiers temporaires")], true);
        T.Check(File.Exists(Path.Combine(temp, "ouvert", "y.tmp")), "élément modifié depuis la recherche laissé en place");

        // Corbeille : vidée d'abord, puis remplie
        var sent = c.Clean([Get("Google Chrome"), Get("Contenu de la corbeille")], false);
        T.Check(bin.Log is ["vidée", _, _] && bin.Log.Contains("Code Cache") && sent is { Freed: 10_000, Left.Count: 0 }, $"corbeille vidée avant d'y envoyer le reste ({string.Join(", ", bin.Log)})");
        T.Check(new[] { "Network/Cookies", "Login Data", "History", "Bookmarks", "Service Worker/CacheStorage/x" }.All(f => File.Exists(Path.Combine(local, chrome + f))), "mots de passe, cookies, historique, favoris et données hors ligne conservés");
        T.Check(File.Exists(Path.Combine(dir, "Documents", "roman.docx")) && File.Exists(Path.Combine(windows, "Temp", "x.log")), "documents et Windows intacts");

        // La vraie corbeille : seulement sur les machines jetables
        if (!T.OnGitHub) return;
        var real = T.Put(dir, "vers la corbeille/a.txt"); var windowsBin = new WindowsBin(); var had = windowsBin.Measure().Count;
        T.Check(windowsBin.Send(Path.GetDirectoryName(real)!) && !File.Exists(real) && windowsBin.Measure().Count > had, "envoi à la corbeille de Windows");
        windowsBin.Empty(); T.Check(windowsBin.Measure().Count == 0, "corbeille de Windows vidée");
    }
}
