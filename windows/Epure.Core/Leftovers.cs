using System.Text.RegularExpressions;

namespace Epure;

/// <summary>Un reste. `Note` dit pourquoi il est seulement signalé ; null si Épure peut le retirer.</summary>
public sealed record Leftover(string Path, long Size, string? Note)
{
    public const string Admin = "Demande les droits administrateur, à retirer vous-même", Saves = "Peut contenir vos sauvegardes ou vos fichiers, à vérifier vous-même", Unsure = "Contient un lien ou une zone illisible, à vérifier vous-même";
}

/// <summary>Cherche ce qu'un logiciel désinstallé a laissé. Au moindre doute, le dossier est considéré comme celui d'un autre.</summary>
public sealed partial class Leftovers
{
    private static readonly StringComparer Any = StringComparer.OrdinalIgnoreCase;
    /// <summary>Dossiers de Windows ou d'éditeurs aux nombreux logiciels : jamais proposés en entier.</summary>
    private static readonly HashSet<string> Reserved =
    [
        "microsoft", "windows", "packages", "temp", "programs", "apple", "google", "nvidia", "nvidiacorporation", "amd", "intel", "adobe", "mozilla", "commonfiles", "epure", "users", "public", "documents", "desktop", "downloads",
        "applicationdata", "cache", "caches", "logs", "data", "local", "locallow", "roaming", "virtualstore", "publishers", "packagecache", "connecteddevicesplatform", "comms", "crashdumps", "d3dscache", "squirreltemp", "mygames", "savedgames",
    ];
    /// <summary>Trop répandus pour désigner un logiciel.</summary>
    private static readonly HashSet<string> Vague =
    [
        "app", "application", "applications", "bin", "live", "current", "client", "desktop", "game", "games", "helper", "installer", "launcher", "main", "player", "setup", "uninstall", "uninstaller", "update", "updater", "x64", "x86", "win64", "win32",
        "studio", "editor", "browser", "server", "service", "tools", "common", "shared", "system", "user", "icon", "electron", "java", "python", "node", "photos", "music", "video", "videos", "pictures",
    ];

    private readonly string local, low, roaming, home, documents; private readonly string[] admin; private readonly IBin bin; private readonly Func<List<Listed>> installed;

    public Leftovers(string local, string roaming, string home, string documents, string[] admin, IBin bin, Func<List<Listed>> installed)
    {
        static string True(string p) => Disk.Real(p) ?? Path.GetFullPath(p).TrimEnd('\\');
        this.local = True(local); this.roaming = True(roaming); this.home = True(home); this.documents = True(documents); this.admin = [.. admin.Where(a => a.Length > 0).Select(True).Distinct(Any)]; this.bin = bin; this.installed = installed;
        low = True(Path.Combine(Path.GetDirectoryName(this.local) ?? this.local, "LocalLow"));
    }

    public static Leftovers Real()
    {
        static string F(Environment.SpecialFolder f) => Environment.GetFolderPath(f);
        return new(F(Environment.SpecialFolder.LocalApplicationData), F(Environment.SpecialFolder.ApplicationData), F(Environment.SpecialFolder.UserProfile), F(Environment.SpecialFolder.MyDocuments),
            [F(Environment.SpecialFolder.ProgramFiles), F(Environment.SpecialFolder.ProgramFilesX86), F(Environment.SpecialFolder.CommonApplicationData)], new WindowsBin(), Programs.Installed);
    }

    public bool IsGone(Listed e) => !installed().Exists(o => o.Id == e.Id);

    // Noms

    private static string Norm(string s) => string.Concat(Names.Plain(s).Where(char.IsLetterOrDigit));
    [GeneratedRegex(@"\([^)]*\)|[®™©]")] private static partial Regex Aside();
    [GeneratedRegex(@"([\s._-]*\b(v?\d+(\.\d+)*|x64|x86|64-bit|32-bit)|\d+)[\s._-]*$", RegexOptions.IgnoreCase)] private static partial Regex Version();
    [GeneratedRegex(@"[,.]?\s*\b(inc|llc|ltd|limited|gmbh|corp|corporation|company|co|s\.?r\.?o|s\.?a\.?s?|ab|bv)\b\.?\s*$", RegexOptions.IgnoreCase)] private static partial Regex Legal();

    private static string Bare(string s)
    {
        s = Aside().Replace(s, " ").Trim();
        for (string t; (t = Version().Replace(s, "").Trim()) != s && t.Length > 0; s = t) { }
        return s;
    }
    private static string Vendor(Listed e) => Norm(Legal().Replace(e.Publisher.Trim(), ""));

    /// <summary>Noms sous lesquels un logiciel range ses fichiers.</summary>
    private static HashSet<string> Keys(Listed e)
    {
        var keys = new HashSet<string>(); var vendor = Vendor(e);
        void Add(string s) { var k = Norm(s); if (k.Length >= 3 && !k.All(char.IsDigit) && !Vague.Contains(k) && !Reserved.Contains(k)) keys.Add(k); }
        foreach (var n in new[] { Aside().Replace(e.Name, " "), Bare(e.Name) })
        {
            Add(n); var k = Norm(n);
            if (vendor.Length >= 3 && k.StartsWith(vendor, StringComparison.Ordinal)) Add(k[vendor.Length..]);       // « Adobe Photoshop » rangé dans « Adobe\Photoshop »
        }
        if (e.Folder.Length > 0) Add(Path.GetFileName(e.Folder));
        var icon = e.Icon.Trim('"').Split(',')[0].Trim('"');
        if (icon.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && Path.GetFileNameWithoutExtension(icon) is var exe && !Regex.IsMatch(exe, "unins|setup|install|update", RegexOptions.IgnoreCase)) Add(exe);
        return keys;
    }

    // Recherche

    /// <summary>Restes d'un logiciel, compte tenu de tous ceux encore installés. Ne fait que lire.</summary>
    public List<Leftover> Find(Listed gone, CancellationToken stop = default)
    {
        var others = installed().FindAll(o => o.Id != gone.Id);
        var taken = others.SelectMany(Keys).ToHashSet(); var makers = others.Select(Vendor).Where(v => v.Length > 0).ToHashSet();
        var mine = Keys(gone); mine.ExceptWith(taken);
        var maker = Vendor(gone); var game = Programs.KindOf(gone) == ProgramKind.Game; var found = new List<Leftover>();

        bool Mine(string name)
        {
            var full = Norm(name); if (Reserved.Contains(full) || makers.Contains(full)) return false;
            return mine.Contains(full) || !taken.Contains(full) && mine.Contains(Norm(Bare(name)));
        }
        void Add(string p, string? note)
        {
            if (found.Exists(f => Any.Equals(f.Path, p))) return;
            // Un autre logiciel s’y trouve, ou s’en sert pour se désinstaller : « GOG Galaxy\Games\The Witcher 3 ».
            if (others.Exists(o => $"{o.Folder}\\|{o.Icon}|{o.Command}".Replace('/', '\\').Contains(p + "\\", StringComparison.OrdinalIgnoreCase))) return;
            var u = Cleaner.Look(p, stop);
            note ??= game || HasSaves(u) ? Leftover.Saves : !u.Sound ? Leftover.Unsure : !Allowed(p) ? Leftover.Admin : null;
            found.Add(new Leftover(p, u.Size, note));
        }
        void Search(string root, string? note)
        {
            foreach (var d in Disk.Children(root).OfType<DirectoryInfo>())
            {
                if (Mine(d.Name)) { Add(d.FullName, note); continue; }
                // Rangé sous le nom de l'éditeur : « Derivative\TouchDesigner099 »
                if (maker.Length < 3 || Norm(d.Name) != maker) continue;
                var kids = Disk.Children(d.FullName); var own = kids.FindAll(k => k is DirectoryInfo && Mine(k.Name));
                if (own.Count > 0 && own.Count == kids.Count && !makers.Contains(maker) && !Reserved.Contains(maker) && new DirectoryInfo(d.FullName).EnumerateFileSystemInfos().Count() == kids.Count) Add(d.FullName, note);
                else own.ForEach(k => Add(k.FullName, note));
            }
        }
        foreach (var r in new[] { local, low, roaming, Path.Combine(local, "Programs") }) Search(r, null);
        foreach (var r in new[] { documents, Path.Combine(documents, "My Games"), Path.Combine(home, "Saved Games") }) Search(r, Leftover.Saves);
        foreach (var d in Disk.Children(home).OfType<DirectoryInfo>()) if (d.Name.StartsWith('.') && Mine(d.Name[1..])) Add(d.FullName, Leftover.Saves);
        foreach (var r in admin) Search(r, Leftover.Admin);
        return [.. found.OrderBy(f => f.Note != null).ThenByDescending(f => f.Size)];
    }

    private static bool HasSaves(Cleaner.Unit u)
        => u.Files.Exists(f => f.Extension.Equals(".sav", StringComparison.OrdinalIgnoreCase) || f.Extension.Equals(".save", StringComparison.OrdinalIgnoreCase)) || u.Folders.Exists(d => Norm(Path.GetFileName(d)) is "saves" or "savegames" or "savedgames" or "savegame" or "sauvegardes");

    // Retrait

    /// <summary>Dernier garde-fou : un dossier d'app du profil, à un ou deux niveaux, sans lien sur le chemin.</summary>
    internal bool Allowed(string path)
    {
        if (!Path.IsPathFullyQualified(path) || Path.GetFullPath(path) != path || Path.GetDirectoryName(path) is not { } parent || Disk.Real(parent) is not { } real || !Any.Equals(real, parent)) return false;
        var root = new[] { local, low, roaming }.FirstOrDefault(r => path.StartsWith(r + "\\", StringComparison.OrdinalIgnoreCase));
        return root != null && path[(root.Length + 1)..].Split('\\').Length <= 2 && Norm(Path.GetFileName(path)) is { Length: >= 3 } n && !Reserved.Contains(n) && Directory.Exists(path);
    }

    /// <summary>Met à la corbeille les restes choisis. La recherche est refaite : un logiciel réinstallé garde tout.</summary>
    public CleanResult Remove(Listed gone, IReadOnlyCollection<string> chosen)
    {
        if (!IsGone(gone)) return new CleanResult(0, [$"{gone.Name} : de nouveau installé, rien n’a été retiré"]);
        long freed = 0; var left = new List<string>(); var now = Find(gone);
        foreach (var p in chosen)
        {
            if (!Disk.Exists(p)) continue;
            var name = Path.GetFileName(p);
            if (now.Find(f => Any.Equals(f.Path, p)) is not { Note: null } f || !Allowed(f.Path)) { left.Add($"{name} : laissé par prudence"); continue; }
            if (Disk.IsRunning(p) || Cleaner.Look(p).Files.Exists(Cleaner.InUse)) { left.Add($"{name} : encore ouvert dans un programme"); continue; }
            if (bin.Send(p)) freed += f.Size; else left.Add($"{name} : refusé par Windows");
        }
        return new CleanResult(freed, left);
    }
}
