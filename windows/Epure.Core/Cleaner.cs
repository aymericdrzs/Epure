namespace Epure;

public enum CleanKind { Bin, Temp, Browsers, Apps, Graphics, Reports, System }

/// <summary>Une ligne à nettoyer. Chaque élément de `Units` part en entier ou reste en entier.</summary>
public sealed class Junk(CleanKind kind, string name, string detail, List<string> units, long size)
{
    public CleanKind Kind { get; } = kind;
    public string Name { get; } = name;
    public string Detail { get; } = detail;
    public List<string> Units { get; } = units;
    public long Size { get; } = size;
    public bool Selected { get; set; }
    /// <summary>Géré par Windows : montré, jamais supprimé ici.</summary>
    public bool Removable => Kind != CleanKind.System;
}

public sealed record CleanResult(long Freed, List<string> Left);

/// <summary>Trouve et retire caches et fichiers temporaires, dans des emplacements connus seulement.</summary>
public sealed class Cleaner
{
    /// <summary>Un fichier temporaire plus récent peut encore servir.</summary>
    public static readonly TimeSpan Age = TimeSpan.FromDays(7);

    private static readonly StringComparer Any = StringComparer.OrdinalIgnoreCase;
    private static readonly HashSet<string> CacheNames = new(Any)
    {
        "Code Cache", "GPUCache", "DawnCache", "GraphiteDawnCache", "DawnWebGPUCache", "DawnGraphiteCache", "component_crx_cache", "extensions_crx_cache",
        "ShaderCache", "GrShaderCache", "CachedData", "CachedExtensionVSIXs", "Media Cache Files", "Media Cache", "Peak Files",
    };
    /// <summary>Une « cache » qui contiendrait l'un d'eux n'en est pas une.</summary>
    private static readonly HashSet<string> Personal = new(Any)
    {
        "Cookies", "Login Data", "Login Data For Account", "History", "Bookmarks", "Web Data", "Local State", "Preferences", "key4.db", "logins.json", "places.sqlite", "cookies.sqlite",
    };
    private static readonly (string Folder, string Name)[] BrowserFolders =
    [
        (@"Google\Chrome", "Google Chrome"), (@"Microsoft\Edge", "Microsoft Edge"), (@"BraveSoftware\Brave-Browser", "Brave"), (@"Mozilla\Firefox", "Firefox"),
        ("Opera Software", "Opera"), ("Vivaldi", "Vivaldi"), ("Chromium", "Chromium"),
    ];
    private static readonly string[] GraphicsFolders =
    [
        @"NVIDIA\DXCache", @"NVIDIA\GLCache", @"NVIDIA\PerDriverVersion\DXCache", "D3DSCache",
        @"AMD\DxCache", @"AMD\DxcCache", @"AMD\GLCache", @"AMD\VkCache", @"Intel\ShaderCache",
    ];
    private static readonly string[] ReportFolders = ["CrashDumps", @"Microsoft\Windows\WER\ReportArchive", @"Microsoft\Windows\WER\ReportQueue"];
    /// <summary>Éditeurs qui rangent plusieurs apps sous leur nom : l'app est le dossier suivant.</summary>
    private static readonly HashSet<string> Vendors = new(Any) { "Google", "Microsoft", "BraveSoftware", "Mozilla", "Adobe", "Packages" };
    /// <summary>Traités à part, ou programmes installés.</summary>
    private static readonly HashSet<string> Skipped = new(Any) { "Temp", "Programs", "NVIDIA", "AMD", "Intel", "D3DSCache", "CrashDumps", "Épure" };

    private readonly string local, low, roaming, temp, windows;
    private readonly IBin bin;
    private readonly long floor;

    /// <summary>`floor` : taille en dessous de laquelle une ligne n'est pas montrée.</summary>
    public Cleaner(string local, string roaming, string temp, string windows, IBin bin, long floor = 1_000_000)
    {
        static string True(string p) => Disk.Real(p) ?? Path.GetFullPath(p).TrimEnd('\\');      // liens et noms courts dépliés une fois pour toutes
        this.local = True(local); this.roaming = True(roaming); this.temp = True(temp); this.windows = True(windows); this.bin = bin; this.floor = floor;
        low = True(Path.Combine(Path.GetDirectoryName(this.local) ?? this.local, "LocalLow"));
    }

    public static Cleaner Real() => new(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        Path.GetTempPath(), Environment.GetFolderPath(Environment.SpecialFolder.Windows), new WindowsBin());

    // Lecture d'un dossier

    /// <summary>Un élément et tout son contenu. `Sound` est faux s'il contient un lien ou une zone illisible : on n'y touche pas.</summary>
    internal sealed record Unit(List<FileInfo> Files, List<string> Folders, long Size, DateTime Newest, bool Sound);

    internal static Unit Look(string path, CancellationToken stop = default)
    {
        var files = new List<FileInfo>(); var folders = new List<string>(); long size = 0; var newest = DateTime.MinValue; var sound = true;
        void See(FileSystemInfo i)
        {
            foreach (var t in new[] { i.CreationTimeUtc, i.LastWriteTimeUtc }) if (t > newest) newest = t;      // une archive extraite garde de vieilles dates
            if (i is FileInfo f) { files.Add(f); size += f.Length; }
        }
        try
        {
            FileSystemInfo top = Directory.Exists(path) ? new DirectoryInfo(path) : new FileInfo(path);
            if (!top.Exists || Disk.IsLink(top)) return new Unit(files, folders, 0, DateTime.MaxValue, false);
            See(top);
            var todo = new Stack<string>(); if (top is DirectoryInfo) todo.Push(path);
            while (todo.TryPop(out var dir))
            {
                stop.ThrowIfCancellationRequested(); folders.Add(dir);
                try
                {
                    foreach (var i in new DirectoryInfo(dir).EnumerateFileSystemInfos())
                    {
                        if (Disk.IsLink(i)) { sound = false; continue; }
                        See(i); if (i is DirectoryInfo) todo.Push(i.FullName);
                    }
                }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { sound = false; }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { sound = false; }       // disparu pendant la lecture
        return new Unit(files, folders, size, newest, sound);
    }

    private static bool Old(Unit u) => DateTime.UtcNow - u.Newest > Age;

    internal static bool InUse(FileInfo f)
    {
        try { using var _ = new FileStream(f.FullName, FileMode.Open, f.IsReadOnly ? FileAccess.Read : FileAccess.ReadWrite, FileShare.None); return false; }
        catch (Exception e) when (e is FileNotFoundException or DirectoryNotFoundException) { return false; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return true; }
    }

    // Recherche

    /// <summary>Ne fait que lire.</summary>
    public List<Junk> Scan(CancellationToken stop = default)
    {
        var found = new List<Junk>();
        void Add(CleanKind kind, string name, string detail, IEnumerable<string> paths, Func<Unit, bool>? keep = null)
        {
            var units = new List<string>(); long size = 0;
            foreach (var p in paths)
            {
                if (!Allowed(kind, p)) continue;
                var u = Look(p, stop);
                if (u.Sound && (keep == null || keep(u))) { units.Add(p); size += u.Size; }
            }
            if (units.Count > 0 && size >= floor) found.Add(new Junk(kind, name, detail, units, size));
        }

        var (full, count) = bin.Measure();
        if (count > 0) found.Add(new Junk(CleanKind.Bin, "Contenu de la corbeille", "Suppression toujours définitive", [], full));

        Add(CleanKind.Temp, "Fichiers temporaires", "Laissés par les apps, sans changement depuis plus de 7 jours", Entries(temp), Old);

        var caches = new Dictionary<(CleanKind, string), List<string>>();
        foreach (var root in new[] { local, roaming }.Distinct(Any))
            foreach (var p in Caches(root, stop))
            {
                var key = Owner(p[(root.Length + 1)..]);
                if (!caches.TryGetValue(key, out var all)) caches[key] = all = [];
                all.Add(p);
            }
        foreach (var ((kind, name), paths) in caches)
            Add(kind, name, kind == CleanKind.Browsers ? "Copies de pages et d’images. Mots de passe, cookies et historique sont conservés" : "Cache interne de l’app, recréé au besoin", paths);

        foreach (var (folder, name, detail) in new[] { ("NVIDIA", "NVIDIA", "Recréé par les jeux et les apps, parfois plus lents au premier lancement"), ("AMD", "AMD", "Recréé par les jeux et les apps, parfois plus lents au premier lancement"),
                                                       ("Intel", "Intel", "Recréé par les jeux et les apps, parfois plus lents au premier lancement"), ("D3DSCache", "DirectX", "Recréé par les jeux et les apps, parfois plus lents au premier lancement") })
            Add(CleanKind.Graphics, name, detail, GraphicsFolders.Where(g => g.Split('\\')[0] == folder).SelectMany(g => new[] { local, low }.SelectMany(r => Entries(Path.Combine(r, g)))));

        Add(CleanKind.Reports, "Rapports d’erreur", "Enregistrés quand une app se ferme toute seule", ReportFolders.SelectMany(r => Entries(Path.Combine(local, r))));

        foreach (var (folder, name) in new[] { ("Temp", "Fichiers temporaires de Windows"), (@"SoftwareDistribution\Download", "Mises à jour déjà téléchargées"), (@"ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization", "Partage des mises à jour") })
        {
            var p = Path.Combine(windows, folder); if (!Directory.Exists(p)) continue;
            var size = Look(p, stop).Size; if (size >= floor) found.Add(new Junk(CleanKind.System, name, "À vider depuis les réglages de stockage de Windows", [p], size));
        }
        return [.. found.OrderBy(j => j.Kind).ThenByDescending(j => j.Size)];
    }

    private static IEnumerable<string> Entries(string dir) => Directory.Exists(dir) ? Disk.Children(dir).Select(i => i.FullName) : [];

    private static bool IsCache(string p)
    {
        var n = Path.GetFileName(p);
        return CacheNames.Contains(n) || Any.Equals(n, "Cache") && Directory.Exists(Path.Combine(p, "Cache_Data")) || Any.Equals(n, "cache2") && p.Contains(@"\Mozilla\Firefox\", StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>Dossiers de cache sous un dossier d'apps, sans entrer dedans.</summary>
    private static IEnumerable<string> Caches(string root, CancellationToken stop)
    {
        var todo = new Stack<(string Path, int Depth)>(); todo.Push((root, 0));
        while (todo.TryPop(out var d))
        {
            stop.ThrowIfCancellationRequested();
            foreach (var i in Disk.Children(d.Path))
            {
                if (i is not DirectoryInfo || d.Depth == 0 && Skipped.Contains(i.Name)) continue;
                if (d.Depth == 1 && i.Name.StartsWith("MicrosoftWindows.", StringComparison.OrdinalIgnoreCase)) continue;       // composants de Windows, toujours ouverts
                if (d.Depth > 0 && IsCache(i.FullName)) yield return i.FullName;
                else if (d.Depth < 9) todo.Push((i.FullName, d.Depth + 1));
            }
        }
    }

    private static (CleanKind, string) Owner(string rel)
    {
        foreach (var (folder, name) in BrowserFolders) if (rel.StartsWith(folder + "\\", StringComparison.OrdinalIgnoreCase)) return (CleanKind.Browsers, name);
        var c = rel.Split('\\');
        if (!Vendors.Contains(c[0]) || c.Length < 3) return (CleanKind.Apps, c[0]);
        return (CleanKind.Apps, Any.Equals(c[0], "Packages") ? c[1].Split('_')[0] : $"{c[0]} {c[1]}");
    }

    // Suppression

    /// <summary>Dernier garde-fou, indépendant de la recherche : l'emplacement exact est-il prévu, sans lien sur le chemin ?</summary>
    internal bool Allowed(CleanKind kind, string path)
    {
        if (!Path.IsPathFullyQualified(path) || Path.GetFullPath(path) != path || Path.GetDirectoryName(path) is not { } parent) return false;
        if (Disk.Real(parent) is not { } real || !Any.Equals(real, parent)) return false;
        string? Under(string root) => path.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase) ? path[(root.Length + 1)..] : null;
        switch (kind)
        {
            case CleanKind.Temp:
                var n = Path.GetFileName(temp);
                return Any.Equals(parent, temp) && (n.Contains("temp", StringComparison.OrdinalIgnoreCase) || n.Contains("tmp", StringComparison.OrdinalIgnoreCase));
            case CleanKind.Graphics: return GraphicsFolders.Any(g => Any.Equals(parent, Path.Combine(local, g)) || Any.Equals(parent, Path.Combine(low, g)));
            case CleanKind.Reports: return ReportFolders.Any(r => Any.Equals(parent, Path.Combine(local, r)));
            case CleanKind.Browsers or CleanKind.Apps:
                return (Under(local) ?? Under(roaming)) is { } rel && rel.Split('\\') is { Length: >= 2 } c && !Skipped.Contains(c[0]) && IsCache(path);
            default: return false;
        }
    }

    /// <summary>Retire les lignes données. Ce qui est ouvert, récent ou douteux reste en place et est signalé.</summary>
    public CleanResult Clean(IReadOnlyList<Junk> items, bool permanently)
    {
        long freed = 0; var left = new List<string>();
        // La corbeille d'abord : sinon on supprimerait ce qu'on vient d'y mettre.
        foreach (var j in items.OrderBy(j => j.Kind))
        {
            if (!j.Removable) { left.Add($"{j.Name} : géré par Windows"); continue; }
            if (j.Kind == CleanKind.Bin)
            {
                try { var before = bin.Measure().Size; bin.Empty(); freed += before - bin.Measure().Size; }
                catch (IOException e) { left.Add("Corbeille : " + e.Message); }
                continue;
            }
            int busy = 0, refused = 0;
            foreach (var p in j.Units)
            {
                if (!Disk.Exists(p)) continue;
                var u = Look(p);        // relu : les choses ont pu changer depuis la recherche
                var personal = j.Kind != CleanKind.Temp && u.Files.Exists(f => Personal.Contains(f.Name));
                if (!Allowed(j.Kind, p) || !u.Sound || personal || j.Kind == CleanKind.Temp && !Old(u)) { refused++; continue; }
                if (Disk.IsRunning(p) || u.Files.Exists(InUse)) { busy++; continue; }
                if (!permanently) { if (bin.Send(p)) freed += u.Size; else refused++; continue; }
                var (gone, whole) = Delete(u); freed += gone; if (!whole) busy++;
            }
            if (busy > 0) left.Add(j.Kind is CleanKind.Browsers or CleanKind.Apps ? $"{j.Name} : en cours d’utilisation, fermez l’app puis recommencez" : $"{j.Name} : {busy} en cours d’utilisation");
            if (refused > 0) left.Add($"{j.Name} : {refused} laissé{(refused > 1 ? "s" : "")} par prudence");
        }
        return new CleanResult(freed, left);
    }

    /// <summary>Supprime fichier par fichier ce qui a été lu, rien d'autre : un fichier arrivé entre-temps garde son dossier.</summary>
    private static (long Gone, bool Whole) Delete(Unit u)
    {
        long gone = 0; var whole = true;
        foreach (var f in u.Files)
            try { var size = f.Length; if (f.IsReadOnly) f.IsReadOnly = false; f.Delete(); gone += size; }      // la taille se perd avec le fichier
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { whole = false; }
        foreach (var d in Enumerable.Reverse(u.Folders))
            try { Directory.Delete(d, false); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { whole = false; }
        return (gone, whole);
    }
}
