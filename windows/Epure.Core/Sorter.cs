using System.Globalization;
using System.Text.RegularExpressions;

namespace Epure;

public sealed record Entry(string Path, string Name, string Ext, bool IsFolder, long Size, DateTime Date, IReadOnlyList<string> Hosts, bool Wallpaper, DateTime Written);

/// <summary>Un déplacement proposé. `Folder` est relatif à la destination, écrit avec des « / ».</summary>
public sealed class Move(Entry entry, string folder)
{
    public Entry Entry { get; } = entry;
    public string Folder { get; } = folder;
    public bool Selected { get; set; } = true;
}

public sealed class Journal
{
    public sealed class Step { public string From { get; set; } = ""; public string To { get; set; } = ""; }
    public List<Step> Steps { get; set; } = [];
    public List<string> Created { get; set; } = [];
}

/// <summary>Rangement d'un dossier selon un profil : aperçu, déplacement, annulation.</summary>
public static class Sorter
{
    public const string Other = "Autres", Mixed = "Dossiers";
    private static readonly Rules R = Rules.Shared;
    /// <summary>Présents à la racine d'un disque Windows, jamais rangés.</summary>
    private static readonly HashSet<string> WindowsFolders = ["windows", "program files", "program files (x86)", "programdata", "users", "perflogs", "msocache", "onedrivetemp", "$windows.~bt", "windows.old"];
    private static readonly Regex YearFolder = new("^[0-9]{4}$");

    // Lecture

    private static bool Under(string p, string parent)
        => parent.Length > 0 && (p.Equals(parent, StringComparison.OrdinalIgnoreCase) || p.StartsWith(parent.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase));

    /// <summary>Un dossier à ranger ne peut pas être un emplacement dont dépend Windows ou une app.</summary>
    public static bool CanSort(string path)
    {
        if (Disk.Real(path) is not { } p || !Directory.Exists(path) || Disk.IsGoogleDrive(p + "\\")) return false;
        string Known(Environment.SpecialFolder f) { var d = Environment.GetFolderPath(f); return d.Length == 0 ? "" : Disk.Real(d) ?? d; }
        var windows = Known(Environment.SpecialFolder.Windows); var home = Known(Environment.SpecialFolder.UserProfile);
        var drive = (Path.GetPathRoot(windows) ?? "").TrimEnd('\\');
        if (p.Equals(drive, StringComparison.OrdinalIgnoreCase) || p.Equals(home, StringComparison.OrdinalIgnoreCase)) return false;
        if (p.Equals(Path.GetDirectoryName(home) ?? "", StringComparison.OrdinalIgnoreCase)) return false;
        string[] bad = [windows, Known(Environment.SpecialFolder.ProgramFiles), Known(Environment.SpecialFolder.ProgramFilesX86), Known(Environment.SpecialFolder.CommonApplicationData),
                        home.Length == 0 ? "" : home + @"\AppData", drive + @"\Recovery"];
        if (bad.Any(b => Under(p, b))) return false;
        return !p.Split('\\').Any(c => c.Equals("$Recycle.Bin", StringComparison.OrdinalIgnoreCase) || c.Equals("System Volume Information", StringComparison.OrdinalIgnoreCase)
                                       || R.PackageExts.Contains(Names.Ext(c)));
    }

    private static bool Hidden(FileSystemInfo i) => i.Name.StartsWith('.') || (i.Attributes & (FileAttributes.Hidden | FileAttributes.System)) != 0;

    public static List<Entry> Read(string root, Profile profile)
    {
        if (!Directory.Exists(root)) throw new DirectoryNotFoundException("dossier introuvable");
        var own = profile.Shelves.Select(s => s.Path).Append(Other).Append(Mixed).Select(p => Names.Low(SafePath(p).Split('/')[0])).ToHashSet();
        var all = new List<Entry>();
        foreach (var i in new DirectoryInfo(root).EnumerateFileSystemInfos())
        {
            if (Hidden(i) || Disk.IsLink(i) || Disk.IsRunning(i.FullName)) continue;
            string name = Names.Nfc(i.Name), low = Names.Low(i.Name), ext = Names.Ext(name);
            if (ext is "lnk" or "url" || R.Partial.Contains(ext)) continue;                  // raccourci, ou téléchargement en cours
            var folder = i is DirectoryInfo && !R.PackageExts.Contains(ext);
            long size = i is FileInfo f ? f.Length : 0; var modified = i.LastWriteTime;
            if (i is DirectoryInfo)
            {
                if (R.Leave.Contains(low) || WindowsFolders.Contains(low) || own.Contains(low)) continue;   // système, ou déjà rangé
                // Une carte photo ou une « fournée » garde son contexte : elle n'est jamais déplacée.
                if (DiskScan.IsPhotoCard(name) || profile.Kind == Kind.calendar && YearFolder.IsMatch(name)) continue;
                var d = Dominant(i.FullName, profile.Shelves);
                size = d.Size; modified = d.Last ?? modified;
                if (folder) ext = d.Ext;
            }
            var added = i.CreationTime.Year < 1990 ? i.LastWriteTime : i.CreationTime;
            var readable = i is FileInfo && !Disk.IsOnlineOnly(i);
            all.Add(new Entry(i.FullName, name, ext, folder, size, added, readable ? Sources(i.FullName) : [], readable && IsWallpaper(i.FullName, ext), DateInName(name) ?? modified));
        }
        return all;
    }

    /// <summary>Type principal d'un dossier : il est déplacé entier, jamais éclaté.</summary>
    private static (string Ext, long Size, DateTime? Last) Dominant(string dir, List<Shelf> shelves)
    {
        var bytes = new Dictionary<string, long>(); var sample = new Dictionary<string, string>();
        int fonts = 0, count = 0; long total = 0; string project = ""; DateTime? last = null;
        foreach (var f in Disk.Files(dir, d => !Hidden(d)))
        {
            if (Hidden(f)) continue;
            var x = Names.Ext(f.Name); var s = f.Length;
            if (last == null || f.LastWriteTime > last) last = f.LastWriteTime;
            count++; total += s;
            if (R.Fonts.Contains(x)) fonts++;
            if (R.Projects.Contains(x)) project = x;
            var k = ByType(x, shelves) ?? Other;
            bytes[k] = bytes.GetValueOrDefault(k) + s; sample[k] = x;
            if (count >= 5000) break;
        }
        // Un projet assemblé (InDesign, After Effects…) embarque ses polices : ce n'est pas une typo.
        if (project.Length > 0 && ByType(project, shelves) != null && fonts > 0) return (project, total, last);
        // Une typo arrive souvent avec des images d'exemple plus lourdes qu'elle.
        if (fonts > 0 && fonts * 5 >= count) return ("otf", total, last);
        if (bytes.Count == 0) return ("", total, last);
        var top = bytes.MaxBy(b => b.Value);
        return top.Key == Other || top.Value * 10 < total * 6 ? ("", total, last) : (sample[top.Key], total, last);
    }

    /// <summary>Date écrite dans le nom : « 2026-03-14 », « 20260314_1012 », « 14.03.2026 », si elle est plausible.</summary>
    public static DateTime? DateInName(string name)
    {
        foreach (var (pattern, y, m, d) in Forms)
            foreach (Match x in pattern.Matches(name))
            {
                int year = int.Parse(x.Groups[y].Value, CultureInfo.InvariantCulture), month = int.Parse(x.Groups[m].Value, CultureInfo.InvariantCulture), day = int.Parse(x.Groups[d].Value, CultureInfo.InvariantCulture);
                if (year < 1990 || day > DateTime.DaysInMonth(year, month)) continue;
                var date = new DateTime(year, month, day, 12, 0, 0, DateTimeKind.Local);
                if (date < DateTime.Now.AddDays(1)) return date;
            }
        return null;
    }
    private static readonly (Regex, int, int, int)[] Forms =
    [
        (new(@"(?<![0-9])((?:19|20)[0-9]{2})([-_.]?)(0[1-9]|1[0-2])\2(0[1-9]|[12][0-9]|3[01])(?=$|[^0-9]|[0-9]{4}(?:[0-9]{2})?(?:$|[^0-9]))"), 1, 3, 4),
        (new(@"(?<![0-9])(0[1-9]|[12][0-9]|3[01])([-_.])(0[1-9]|1[0-2])\2((?:19|20)[0-9]{2})(?![0-9])"), 4, 3, 1),
    ];

    /// <summary>Sites d'où vient le fichier : Windows les note dans un flux attaché au téléchargement.</summary>
    public static IReadOnlyList<string> Sources(string file)
    {
        try
        {
            using var f = new FileStream(file + ":Zone.Identifier", FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            if (f.Length > 65536) return [];
            using var r = new StreamReader(f);
            return r.ReadToEnd().Split('\n').Select(l => l.Trim())
                .Where(l => l.StartsWith("HostUrl=", StringComparison.OrdinalIgnoreCase) || l.StartsWith("ReferrerUrl=", StringComparison.OrdinalIgnoreCase))
                .Select(l => Uri.TryCreate(l[(l.IndexOf('=') + 1)..], UriKind.Absolute, out var u) ? u.Host.ToLowerInvariant() : "")
                .SelectMany(h => h.Split('.', StringSplitOptions.RemoveEmptyEntries)).ToArray();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or NotSupportedException or ArgumentException) { return []; }
    }

    /// <summary>Grande image au format écran, qui ne vient pas d'un appareil photo.</summary>
    private static bool IsWallpaper(string file, string ext)
    {
        if (ext is not ("jpg" or "jpeg" or "png" or "webp" or "avif")) return false;
        try
        {
            using var f = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            return Picture.Read(f) is { Camera: false, Width: >= 2560, Height: > 0 } h && (double)h.Width / h.Height is >= 1.59 and <= 2.4;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    // Classement

    private static string? ByType(string ext, List<Shelf> shelves)
        => ext.Length == 0 ? null : shelves.Find(s => s.Words.Count == 0 && !s.Wallpaper && s.Exts.Contains(ext))?.Path;

    /// <summary>Les règles à mots-clés passent avant celles qui ne regardent que le type.</summary>
    private static string Ruled(Entry e, List<Shelf> shelves)
    {
        foreach (var s in shelves)
        {
            if (s.Words.Count == 0 && !s.Wallpaper || s.Exts.Count > 0 && !s.Exts.Contains(e.Ext)) continue;
            if (s.Wallpaper && e.Wallpaper || s.Words.Any(w => Names.Matches(w, e.Name, e.Hosts))) return s.Path;
        }
        return ByType(e.Ext, shelves) ?? (e.IsFolder ? Mixed : Other);
    }

    /// <summary>Dans la copie d'un disque, le nom le plus long l'emporte, puis le dossier le moins profond ; les types servent en dernier.</summary>
    private static string? Mirrored(Entry e, List<Shelf> shelves)
    {
        (int Length, int Shallow, string Path)? best = null;
        foreach (var s in shelves)
        {
            if (s.Words.Count == 0 && !s.Wallpaper) continue;
            // Un dossier d'appareil photo a un nom et des types RAW : l'un ou l'autre suffit.
            var camera = s.Exts.Count > 0 && s.Exts.All(R.Raw.Contains);
            if (s.Exts.Count > 0 && !camera && !s.Exts.Contains(e.Ext)) continue;
            var length = s.Words.Where(w => Names.Matches(w, e.Name, e.Hosts)).Select(w => w.Length).DefaultIfEmpty(0).Max();
            if (length == 0 && (s.Wallpaper && e.Wallpaper || camera && s.Exts.Contains(e.Ext))) length = 1;
            var shallow = -s.Path.Count(c => c == '/');
            if (length > 0 && (best == null || (length, shallow).CompareTo((best.Value.Length, best.Value.Shallow)) > 0)) best = (length, shallow, s.Path);
        }
        return best?.Path ?? ByType(e.Ext, shelves);
    }

    /// <summary>Dossier d'arrivée, ou null si l'élément n'a pas de place dans ce profil et reste où il est.</summary>
    private static string? Place(Entry e, Profile p)
    {
        if (p.Kind == Kind.mirror) return Mirrored(e, p.Shelves);
        if (p.Kind == Kind.rules) return Ruled(e, p.Shelves);
        if (!p.Shelves.Any(s => s.Exts.Contains(e.Ext))) return null;
        var r = Ruled(e, p.Shelves);
        return r is Other or Mixed ? "" : r;
    }

    private static readonly string[] Months = ["Janvier", "Février", "Mars", "Avril", "Mai", "Juin", "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre"];

    /// <summary>« Du 21 au 27 (semaine 52) » : du lundi au dimanche, sans sortir du mois, pour que l'ordre alphabétique suive le calendrier.</summary>
    public static string Week(DateTime d)
    {
        int monday = ((int)d.DayOfWeek + 6) % 7, from = Math.Max(1, d.Day - monday), to = Math.Min(DateTime.DaysInMonth(d.Year, d.Month), d.Day - monday + 6);
        return (from == to ? $"Le {from:00}" : $"Du {from:00} au {to:00}") + $" (semaine {ISOWeek.GetWeekOfYear(d)})";
    }

    public static string SafePath(string p) => string.Join("/", p.Split('/').Select(c => c.Length == 0 ? c : Names.Safe(c)));

    public static List<Move> Plan(IEnumerable<Entry> entries, Profile p)
    {
        var all = new List<Move>();
        foreach (var e in entries)
        {
            if (Place(e, p) is not { } place) continue;
            var f = new List<string>();
            if (p.Kind == Kind.calendar)
            {
                var d = e.Written;
                f.Add($"{d.Year:0000}");
                if (p.Dates != DateMode.Year) f.Add($"{d.Month:00} {Months[d.Month - 1]}");
                if (p.Dates == DateMode.Week) f.Add(Week(d));
                if (place.Length > 0) f.Add(SafePath(place));
            }
            else
            {
                var d = e.Date;
                f.Add(SafePath(place));
                if (p.Dates != DateMode.None) f.Add($"{d.Year:0000}");
                if (p.Dates is DateMode.Month or DateMode.Week) f.Add($"{d.Year:0000}-{d.Month:00}");
                if (p.Dates == DateMode.Week) f.Add(Week(d));
            }
            all.Add(new Move(e, string.Join("/", f)));
        }
        return [.. all.OrderBy(m => m.Folder, StringComparer.Ordinal).ThenByDescending(m => m.Entry.Date)];
    }

    // Déplacement

    /// <summary>Déplace sans jamais remplacer : en cas d'homonyme, un numéro est ajouté. `save` reçoit le journal complet avant le premier
    /// déplacement : même après une coupure de courant, tout peut être annulé.</summary>
    public static (Journal Journal, List<string> Errors) Run(IReadOnlyList<Move> moves, string root, Action<Journal> save)
    {
        var journal = new Journal(); var errors = new List<string>(); var taken = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var steps = new List<(Move Move, Journal.Step Step)>();
        foreach (var m in moves)
        {
            var dir = root;
            foreach (var part in m.Folder.Split('/', StringSplitOptions.RemoveEmptyEntries))
            {
                dir = Disk.Child(dir, part);
                if (!Directory.Exists(dir) && !journal.Created.Contains(dir)) journal.Created.Add(dir);
            }
            var step = new Journal.Step { From = m.Entry.Path, To = Free(dir, Path.GetFileName(m.Entry.Path), m.Entry.IsFolder, taken) };
            taken.Add(step.To); steps.Add((m, step)); journal.Steps.Add(step);
        }
        save(journal);
        foreach (var (m, step) in steps)
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(step.To)!);
                if (Disk.Move(step.From, step.To) is { } warning) errors.Add($"{m.Entry.Name} : {warning}");
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or NotSupportedException or ArgumentException)
            {
                journal.Steps.Remove(step); errors.Add($"{m.Entry.Name} : {Reason(e)}");
            }
        journal.Created.RemoveAll(d => !Directory.Exists(d));
        save(journal);
        return (journal, errors);
    }

    /// <summary>Raison en clair, plutôt que le message technique de Windows.</summary>
    public static string Reason(Exception e) => (e.HResult & 0xFFFF) switch
    {
        32 or 33 => "ouvert dans un autre programme",
        112 => "plus assez de place sur le disque",
        5 => "Windows a refusé l’accès",
        _ => e.Message,
    };

    private static string Free(string dir, string name, bool folder, HashSet<string> taken)
    {
        var dot = folder ? -1 : name.LastIndexOf('.');
        string b = dot > 0 ? name[..dot] : name, x = dot > 0 ? name[dot..] : "", p = Path.Combine(dir, name);
        for (var n = 2; taken.Contains(p) || Disk.Exists(Disk.Child(dir, Path.GetFileName(p))); n++) p = Path.Combine(dir, $"{b} {n}{x}");
        return p;
    }

    /// <summary>Remet tout en place, puis retire les dossiers créés s'ils sont redevenus vides.</summary>
    public static List<string> Undo(Journal j)
    {
        var errors = new List<string>();
        foreach (var s in Enumerable.Reverse(j.Steps))
        {
            if (!Disk.Exists(s.To)) continue;
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(s.From)!);
                if (Disk.Move(s.To, s.From) is { } warning) errors.Add($"{Path.GetFileName(s.To)} : {warning}");
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or NotSupportedException or ArgumentException) { errors.Add($"{Path.GetFileName(s.To)} : {Reason(e)}"); }
        }
        foreach (var d in Enumerable.Reverse(j.Created))
            try { if (Directory.Exists(d) && !Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }                  // dossier ouvert ailleurs : il restera, vide
        return errors;
    }

    /// <summary>Crée les dossiers du profil qui manquent, vides.</summary>
    public static (int Created, List<string> Errors) CreateTree(Profile p, string root)
    {
        var n = 0; var errors = new List<string>();
        foreach (var s in p.Shelves)
        {
            if (Shelf.Clean(s.Path) is not { } path) continue;
            var dir = root;
            foreach (var part in path.Split('/'))
            {
                dir = Disk.Child(dir, part);
                if (Directory.Exists(dir)) continue;
                try { Directory.CreateDirectory(dir); n++; }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { errors.Add($"{s.Path} : {Reason(e)}"); break; }
            }
        }
        return (n, errors);
    }
}
