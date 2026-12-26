using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Epure;

/// <summary>Une façon de ranger : une arborescence et la manière de s'en servir.</summary>
public sealed class Profile
{
    public string Id { get; set; } = "";
    public string Name { get; set; } = "";
    public Kind Kind { get; set; } = Kind.rules;
    public List<Shelf> Shelves { get; set; } = [];
    public DateMode Dates { get; set; } = DateMode.None;

    // Lues à la demande : les profils d'origine sont eux-mêmes chargés avec les règles.
    private static Rules R => Rules.Shared;
    private static readonly Lazy<Regex> Machine = new(() => new Regex(R.Machine, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant));

    /// <summary>Copies neuves : les modifier ne change pas les profils d'origine.</summary>
    public static List<Profile> Builtins => [.. R.Builtins.Select(p => p.Clone())];
    public static Profile Builtin(string id) => Builtins.First(p => p.Id == id);

    public Profile Clone() => JsonSerializer.Deserialize<Profile>(JsonSerializer.Serialize(this, Rules.Json), Rules.Json)!;
    public bool Same(Profile o) => JsonSerializer.Serialize(this, Rules.Json) == JsonSerializer.Serialize(o, Rules.Json);

    // Copie d'un disque

    /// <summary>Nom lisible partout : les disques exFAT d'un Mac notent « / » et l'espace final avec des caractères invisibles.</summary>
    private static string Readable(string s)
    {
        var b = new StringBuilder();
        foreach (var c in Names.Nfc(s))
        {
            if (c is '\uF028' or '\uF029' || char.IsControl(c)) continue;
            b.Append(c is >= '\uF000' and <= '\uF0FF' ? '-' : c);
        }
        return b.ToString().Trim();
    }

    private static readonly Regex Ranked = new("^([0-9]{1,2}[_.-]|0[0-9] )");

    /// <summary>« 05_FOND D'ÉCRAN 2026 » → « fond d ecran » : sans numéro, accents, ponctuation ni année.
    /// `loose` retire aussi un numéro suivi d'une espace : « 10 Projets » est un rang, mais « 23 Rue Haute » est un nom.</summary>
    private static string Key(string name, bool loose = true, bool year = false)
    {
        var t = Names.Tokens(Names.Plain(name));
        if ((loose || Ranked.IsMatch(name)) && t.Count > 1 && char.IsNumber(name[0]) && t[0].Length <= 2 && t[0].All(char.IsNumber)) t.RemoveAt(0);
        if (!year && t.Count > 1 && t[^1].Length == 4 && (t[^1].StartsWith("20", StringComparison.Ordinal) || t[^1].StartsWith("19", StringComparison.Ordinal)) && t[^1].All(char.IsAsciiDigit)) t.RemoveAt(t.Count - 1);
        return string.Join(" ", t);
    }

    private static List<DirectoryInfo> Folders(string dir) =>
        [.. Disk.Children(dir).OfType<DirectoryInfo>().Where(d => !d.Name.StartsWith('.') && (d.Attributes & (FileAttributes.Hidden | FileAttributes.System)) == 0 && !Machine.Value.IsMatch(Names.Nfc(d.Name)))
            .OrderBy(d => d.Name, Comparer<string>.Create(Names.Natural))];

    /// <summary>Même arborescence que celle des disques donnés, réunis en un seul profil. Lecture seule ; aucun nom de fichier n'est retenu.</summary>
    public static Profile CopyOf(IEnumerable<string> roots, string name, int depth = 3)
    {
        var paths = new List<string>(); var seen = new Dictionary<string, string>();
        var raw = new Dictionary<string, Dictionary<string, int>>(); var total = new Dictionary<string, int>();

        void Count(string dir, string path)
        {
            foreach (var f in Disk.Children(dir).OfType<FileInfo>())
            {
                var e = Names.Ext(f.Name);
                if (f.Name.StartsWith('.') || e.Length == 0) continue;
                var top = path.Split('/')[0];
                total[top] = total.GetValueOrDefault(top) + 1;
                if (!R.Raw.Contains(e)) continue;
                if (!raw.TryGetValue(e, out var by)) raw[e] = by = new();
                by[top] = by.GetValueOrDefault(top) + 1;
            }
        }
        void Visit(string dir, string rel, int level)
        {
            foreach (var d in Folders(dir))
            {
                if (Shelf.Clean(Readable(d.Name)) is not { } c || c.Contains('/')) continue;
                // Un dossier InDesign assemblé est un document, pas un rangement.
                if (level == 1 && Directory.Exists(Path.Combine(d.FullName, "Document fonts")) && Directory.Exists(Path.Combine(d.FullName, "Links"))) continue;
                var p = rel.Length == 0 ? c : rel + "/" + c;
                if (seen.TryGetValue(p.ToLowerInvariant(), out var same)) p = same; else { seen[p.ToLowerInvariant()] = p; paths.Add(p); }
                if (level < depth) Visit(d.FullName, p, level + 1);
                if (level <= 2) Count(d.FullName, p);
                if (level == 2) foreach (var s in Folders(d.FullName)) Count(s.FullName, p);
            }
        }
        foreach (var r in roots) Visit(r, "", 1);

        // Ordre de l'Explorateur, chaque dossier suivi de ses sous-dossiers
        paths.Sort((a, b) =>
        {
            string[] x = a.Split('/'), y = b.Split('/');
            for (var i = 0; i < Math.Min(x.Length, y.Length); i++) if (x[i] != y[i]) return Names.Natural(x[i], y[i]);
            return x.Length.CompareTo(y.Length);
        });
        var shelves = paths.ConvertAll(p => new Shelf { Path = p });
        // Le dossier le moins profond l'emporte, puis le premier de la liste.
        var given = new HashSet<int>(); var words = new HashSet<string>();
        foreach (var s in shelves.OrderBy(s => s.Path.Count(c => c == '/')).ToList())
        {
            var last = s.Path[(s.Path.LastIndexOf('/') + 1)..]; var level = s.Path.Count(c => c == '/') + 1;
            string full = Key(last, false, true), k = Key(last, false), bare = Key(last);
            var i = R.KnownFolders.FindIndex(x => x.Names.Contains(bare));
            if (i >= 0)
            {
                var rule = R.KnownFolders[i];
                if ((level <= 2 || !rule.Type) && given.Add(i))
                {
                    s.Exts = [.. rule.Exts]; s.Words = [.. rule.Words]; s.Wallpaper = rule.Wallpaper;
                    words.UnionWith(rule.Words.Select(Names.Spaced));
                    continue;
                }
                k = full;                       // « CV 2026 » dans « CV » : l'année fait la différence
                if (k == bare) continue;
            }
            if (words.Contains(k)) k = full;
            // Au troisième niveau, seuls les noms numérotés ou composés sont assez parlants.
            if (k.Length < 3 || !k.Any(char.IsLetter) || R.Vague.Contains(k) || level >= 3 && !k.Contains(' ') && !char.IsNumber(last[0]) || !words.Add(k)) continue;
            s.Words = [k];
        }
        // Les photos RAW vont dans le dossier d'appareil photo, celui qui en contient le plus.
        foreach (var (e, by) in raw.OrderBy(x => x.Key, StringComparer.Ordinal))
        {
            var top = by.OrderByDescending(x => x.Value).ThenBy(x => x.Key, StringComparer.Ordinal).First();
            if (top.Value * 3 >= total.GetValueOrDefault(top.Key)) shelves.Find(s => s.Path == top.Key)?.Exts.Add(e);
        }
        return new Profile { Id = Guid.NewGuid().ToString().ToUpperInvariant(), Name = name, Kind = Kind.mirror, Shelves = shelves };
    }
}

/// <summary>Profils enregistrés sur cet ordinateur, jamais envoyés ailleurs. Même fichier que sur Mac.</summary>
public sealed class ProfileStore
{
    private sealed class Content
    {
        public string Downloads { get; set; } = "epure";
        public string Others { get; set; } = "epure";
        public List<Profile> Saved { get; set; } = [];
    }
    private readonly string path;
    private Content file = new();

    public static string DefaultPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Épure", "profils.json");

    public ProfileStore(string path)
    {
        this.path = path;
        if (!File.Exists(path)) return;
        try { file = JsonSerializer.Deserialize<Content>(File.ReadAllBytes(path), Rules.Json) ?? new(); }
        catch (JsonException)
        {
            // Ne jamais écraser un fichier qu'on ne sait pas lire.
            var aside = Path.ChangeExtension(path, ".illisible.json");
            for (var n = 2; File.Exists(aside); n++) aside = Path.ChangeExtension(path, $".illisible {n}.json");
            File.Move(path, aside);
        }
    }

    public List<Profile> All =>
        [.. Profile.Builtins.Select(b => file.Saved.Find(s => s.Id == b.Id)?.Clone() ?? b), .. file.Saved.Where(s => !Profile.Builtins.Exists(b => b.Id == s.Id)).Select(s => s.Clone())];

    public Profile Current(bool downloads) { var id = downloads ? file.Downloads : file.Others; return All.Find(p => p.Id == id) ?? All[0]; }
    public void Select(string id, bool downloads) { if (downloads) file.Downloads = id; else file.Others = id; Write(); }

    public void Save(Profile p)
    {
        file.Saved.RemoveAll(s => s.Id == p.Id);
        if (Profile.Builtins.Find(b => b.Id == p.Id)?.Same(p) != true) file.Saved.Add(p.Clone());
        file.Saved.Sort((a, b) => Names.Natural(a.Name, b.Name));
        Write();
    }

    public void Delete(string id)
    {
        file.Saved.RemoveAll(s => s.Id == id);
        if (file.Downloads == id) file.Downloads = "epure";
        if (file.Others == id) file.Others = "epure";
        Write();
    }

    private void Write()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        Disk.WriteSafely(path, JsonSerializer.SerializeToUtf8Bytes(file, Rules.Json));
    }
}
