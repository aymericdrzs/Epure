using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Epure;

public sealed class Progress { public long Files, Bytes; public volatile bool Cancel; }

public sealed class DiskReport
{
    public List<(string Name, int Count, long Size)> Kinds { get; init; } = [];
    public List<(string Path, long Size)> Folders { get; init; } = [];
    public List<(string Path, long Size)> Biggest { get; init; } = [];
    public List<string> Sensitive { get; init; } = [];
    public int Files { get; init; }
    public int Denied { get; init; }
    public long Total { get; init; }
}

/// <summary>Un fichier en trop et l'exemplaire identique qui reste en place.</summary>
public sealed class Duplicate
{
    internal Duplicate(string path, string twin, long size, DateTime stamp, DateTime twinStamp) { Path = path; Twin = twin; Size = size; Stamp = stamp; TwinStamp = twinStamp; }
    public string Path { get; }
    public string Twin { get; }
    public long Size { get; }
    public bool Selected { get; set; } = true;
    internal DateTime Stamp { get; }
    internal DateTime TwinStamp { get; }
}

/// <summary>Analyse d'un disque ou d'un dossier. Tout reste sur cet ordinateur ; la lecture ne modifie rien.</summary>
public sealed class DiskScan
{
    public const string Quarantine = "_À vérifier";
    private const string JournalName = "journal-epure.json";
    private static readonly Rules R = Rules.Shared;
    private const RegexOptions Options = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
    private static readonly Regex Card = new(R.Card, Options), SensitiveNames = new(R.Sensitive, Options);
    private static readonly Dictionary<string, int> KindOf = Kinds();

    private readonly string root, prefix;
    private readonly long minSize;
    private List<string> large = [];                                                         // candidats aux doublons
    private HashSet<string> wholes = new(StringComparer.OrdinalIgnoreCase);                  // dossiers formant un tout
    public Progress Progress { get; } = new();
    public long ToRead { get; private set; }

    public DiskScan(string root, long minSize = 1_000_000)
    {
        this.root = Path.GetFullPath(root).TrimEnd('\\');
        if (this.root.EndsWith(':')) this.root += "\\";
        prefix = this.root.EndsWith('\\') ? this.root : this.root + "\\";
        this.minSize = minSize;
    }

    private static Dictionary<string, int> Kinds()
    {
        var d = new Dictionary<string, int>();
        for (var i = 0; i < R.Kinds.Count; i++) foreach (var e in R.Kinds[i].Exts) d.TryAdd(e, i);
        return d;
    }

    /// <summary>Dossier de carte mémoire ou lot extrait d'une carte.</summary>
    public static bool IsPhotoCard(string name) => Card.IsMatch($"/{Names.Nfc(name)}/");
    public static bool IsSensitive(string name) => SensitiveNames.IsMatch(Names.Nfc(name));

    private string Rel(string path) => path[prefix.Length..];

    private static bool Ignored(string top) => top.StartsWith('.') || Names.Low(top) is "$recycle.bin" or "system volume information" || Names.Low(top) == Names.Low(Quarantine);

    /// <summary>Null si l'analyse a été interrompue.</summary>
    public DiskReport? Scan()
    {
        Progress.Files = Progress.Bytes = 0; Progress.Cancel = false;
        var kinds = new (int Count, long Size)[R.Kinds.Count + 1]; var folders = new Dictionary<string, long>();
        var big = new List<(string, long)>(); var sensitive = new List<string>(); var whole = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var candidates = new List<string>();
        int files = 0, denied = 0; long total = 0;
        foreach (var f in Disk.Files(root, d => !(d.FullName.Length > prefix.Length && !Rel(d.FullName).Contains('\\') && Ignored(d.Name)), _ => denied++))
        {
            if (Progress.Cancel) return null;
            var rel = Rel(f.FullName); var size = f.Length; var at = rel.IndexOf('\\');
            if (f.Name.StartsWith("._", StringComparison.Ordinal) || Names.Low(f.Name) is ".ds_store" or "thumbs.db" or "desktop.ini" || at < 0 && f.Name.StartsWith('.')) continue;
            var ext = Names.Ext(f.Name);
            files++; total += size; Progress.Files = files; Progress.Bytes = total;
            var k = KindOf.GetValueOrDefault(ext, R.Kinds.Count);
            kinds[k] = (kinds[k].Count + 1, kinds[k].Size + size);
            if (at > 0) { var top = prefix + rel[..at]; folders[top] = folders.GetValueOrDefault(top) + size; }
            if (at > 0 && R.ProjectExts.Contains(ext)) whole.Add(f.DirectoryName!);
            if (size >= minSize) { big.Add((f.FullName, size)); if (!Disk.IsOnlineOnly(f)) candidates.Add(f.FullName); }
            if (IsSensitive(f.Name)) sensitive.Add(f.FullName);
        }
        large = candidates; wholes = whole;
        sensitive.Sort(StringComparer.OrdinalIgnoreCase);
        return new DiskReport
        {
            Files = files, Total = total, Denied = denied, Sensitive = sensitive,
            Kinds = [.. kinds.Select((x, i) => (Name: i < R.Kinds.Count ? R.Kinds[i].Name : "Autres", x.Count, x.Size)).Where(x => x.Count > 0).OrderByDescending(x => x.Size)],
            Folders = [.. folders.OrderByDescending(x => x.Value).Take(30).Select(x => (x.Key, x.Value))],
            Biggest = [.. big.OrderByDescending(x => x.Item2).Take(30)],
        };
    }

    // Doublons

    /// <summary>Projet, application ou carte photo : on n'en retire jamais un fichier isolé.</summary>
    public bool IsProtected(string path)
    {
        if (Disk.IsRunning(path)) return true;
        var dir = Path.GetDirectoryName(path)!;
        if (dir.Length <= root.Length) return false;
        if (Card.IsMatch("/" + Names.Nfc(Rel(dir)).Replace('\\', '/') + "/")) return true;
        for (var d = dir; d != null && d.Length > root.Length; d = Path.GetDirectoryName(d))
            if (wholes.Contains(d) || R.PackageExts.Contains(Names.Ext(Path.GetFileName(d)))) return true;
        return false;
    }

    private static (long Size, DateTime Written)? Look(string p)
    {
        try { var f = new FileInfo(p); return f.Exists && !Disk.IsLink(f) && !Disk.IsOnlineOnly(f) ? (f.Length, f.LastWriteTimeUtc) : null; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    /// <summary>Empreinte de cinq extraits, ou du fichier entier. Null si illisible, en cours d'écriture ou interrompu.</summary>
    private string? Digest(string p, long size, bool full)
    {
        try
        {
            using var h = File.OpenHandle(p, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete, full ? FileOptions.SequentialScan : FileOptions.RandomAccess);
            using var sum = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var b = new byte[full ? 1 << 20 : 32768];
            if (!full)
            {
                foreach (var o in new SortedSet<long> { 0, size / 4, size / 2, size / 4 * 3, Math.Max(0, size - 32768) }) sum.AppendData(b, 0, RandomAccess.Read(h, b, o));
                return Convert.ToHexString(sum.GetHashAndReset());
            }
            long seen = 0;
            while (true)
            {
                if (Progress.Cancel) return null;
                var n = RandomAccess.Read(h, b, seen);
                if (n == 0) break;
                sum.AppendData(b, 0, n); seen += n; Progress.Bytes += n;
            }
            return seen == size ? Convert.ToHexString(sum.GetHashAndReset()) : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    private List<List<string>>? Group(IEnumerable<string> paths, long size, bool full)
    {
        var by = new Dictionary<string, List<string>>();
        foreach (var p in paths)
        {
            var d = Digest(p, size, full);
            if (Progress.Cancel) return null;
            if (d == null) continue;
            if (!by.TryGetValue(d, out var l)) by[d] = l = [];
            l.Add(p);
        }
        return [.. by.Values.Where(l => l.Count > 1)];
    }

    /// <summary>Taille, puis extraits, puis contenu intégral : seul un fichier strictement identique est retenu.</summary>
    public List<Duplicate>? Duplicates()
    {
        Progress.Files = Progress.Bytes = 0; Progress.Cancel = false; ToRead = 0;
        var stamps = new Dictionary<string, DateTime>(); var sizes = new Dictionary<long, List<string>>();
        foreach (var p in large)
            if (Look(p) is { } i)
            {
                stamps[p] = i.Written;
                if (!sizes.TryGetValue(i.Size, out var l)) sizes[i.Size] = l = [];
                l.Add(p);
            }
        var groups = new List<(long Size, List<string> Paths)>();
        foreach (var (size, paths) in sizes.Where(s => s.Value.Count > 1))
        {
            if (Group(paths, size, false) is not { } same) return null;
            foreach (var g in same)
            {
                // Deux noms d'un même fichier (lien physique) n'occupent la place qu'une fois.
                var once = g.DistinctBy(p => Disk.Shared(p) is { } i ? $"{i.Volume}:{i.Index}" : p).ToList();
                if (once.Count > 1 && once.Exists(p => !IsProtected(p))) groups.Add((size, once));
            }
        }
        ToRead = groups.Sum(g => g.Size * g.Paths.Count);
        var all = new List<Duplicate>();
        foreach (var (size, paths) in groups)
        {
            if (Group(paths, size, true) is not { } same) return null;
            foreach (var g in same)
            {
                var free = g.Where(p => !IsProtected(p)).OrderBy(p => R.Drafts.Count(w => Names.Low(Rel(p)).Contains(w, StringComparison.Ordinal))).ThenBy(p => p.Count(c => c == '\\')).ThenBy(p => p, StringComparer.Ordinal).ToList();
                if ((g.Find(IsProtected) ?? free.FirstOrDefault()) is not { } twin) continue;
                all.AddRange(free.Where(p => p != twin).Select(p => new Duplicate(p, twin, size, stamps[p], stamps[twin])));
            }
        }
        return [.. all.OrderByDescending(d => d.Size)];
    }

    // Mise à l'écart

    private static string Base(string root) => Disk.Child(Path.GetFullPath(root), Quarantine);
    private static string JournalPath(string root) => Path.Combine(Base(root), JournalName);
    public static bool CanUndo(string root) => File.Exists(JournalPath(root));

    private static Journal? ReadJournal(string root)
    {
        try { return JsonSerializer.Deserialize<Journal>(File.ReadAllBytes(JournalPath(root)), Rules.Json); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }

    /// <summary>Déplace les copies dans « _À vérifier/Doublons » du même disque. Ne supprime et ne remplace rien.</summary>
    public (int Moved, List<string> Errors) SetAside(IReadOnlyList<Duplicate> items)
    {
        var errors = new List<string>(); var home = Base(root); var moved = 0;
        if (CanUndo(root) && ReadJournal(root) == null) return (0, ["Le journal des doublons déjà mis de côté est illisible : rien n’a été déplacé."]);
        var journal = ReadJournal(root) ?? new Journal();
        void Save() => Disk.WriteSafely(Path.Combine(home, JournalName), JsonSerializer.SerializeToUtf8Bytes(journal, Rules.Json));
        var steps = new List<(Duplicate Item, string To, Journal.Step Step)>();
        foreach (var d in items)
        {
            var rel = Rel(d.Path).Replace('\\', '/');                                          // même écriture que sur Mac : le disque peut passer de l'un à l'autre
            var step = new Journal.Step { From = rel, To = Path.GetFileName(home) + "/Doublons/" + rel };
            steps.Add((d, Path.Combine(home, "Doublons", Rel(d.Path)), step)); journal.Steps.Add(step);
        }
        try { Directory.CreateDirectory(home); Save(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return (0, ["Journal impossible à écrire : " + Sorter.Reason(e)]); }
        foreach (var (d, to, step) in steps)
        {
            string? why = null;
            if (Look(d.Path) is not { } a || a != (d.Size, d.Stamp) || Look(d.Twin) is not { } b || b != (d.Size, d.TwinStamp)) why = "modifié depuis l’analyse";
            else
                try { Directory.CreateDirectory(Path.GetDirectoryName(to)!); why = Disk.Move(d.Path, to); moved++; if (why != null) { errors.Add($"{step.From} : {why}"); continue; } }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { why = Sorter.Reason(e); }
            if (why != null) { journal.Steps.Remove(step); errors.Add($"{step.From} : {why}"); }
        }
        try { Save(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { errors.Add("Journal : " + Sorter.Reason(e)); }
        return (moved, errors);
    }

    /// <summary>Chemin relatif du journal, ou null s'il sort du disque : ce fichier vient d'un disque externe, on ne lui fait pas confiance.</summary>
    private static string? Within(string root, string rel)
    {
        var parts = rel.Split('/', '\\');
        if (parts.Any(p => p.Length == 0 || p is "." or ".." || p.Contains(':'))) return null;
        return parts.Aggregate(Path.GetFullPath(root), Disk.Child);
    }

    public static List<string> Undo(string root)
    {
        if (ReadJournal(root) is not { } j) return ["Journal illisible"];
        var errors = new List<string>(); var steps = new List<Journal.Step>(); var home = Base(root) + "\\";
        foreach (var s in j.Steps)
        {
            if (Within(root, s.From) is not { } from || Within(root, s.To) is not { } to || !to.StartsWith(home, StringComparison.OrdinalIgnoreCase)) { errors.Add($"{s.From} : emplacement refusé"); continue; }
            steps.Add(new Journal.Step { From = from, To = to });
        }
        errors.AddRange(Sorter.Undo(new Journal { Steps = steps }));
        if (errors.Count > 0) return errors;
        File.Delete(JournalPath(root));
        Prune(Path.Combine(Base(root), "Doublons"));
        try { if (Directory.Exists(Base(root)) && !Directory.EnumerateFileSystemEntries(Base(root)).Any()) Directory.Delete(Base(root)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return errors;
    }

    /// <summary>Retire les dossiers vides laissés par la remise en place.</summary>
    private static void Prune(string dir)
    {
        if (!Directory.Exists(dir)) return;
        try
        {
            foreach (var d in Disk.Children(dir).OfType<DirectoryInfo>()) Prune(d.FullName);
            if (!Directory.EnumerateFileSystemEntries(dir).Any()) Directory.Delete(dir);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
