using System.Text.Json;

namespace Epure.Tests;

/// <summary>Les 123 exemples produits par la version Mac doivent donner exactement le même rangement ici.</summary>
internal static class Shared
{
    private sealed class Example
    {
        public string Name { get; set; } = "";
        public bool Folder { get; set; }
        public List<string> Hosts { get; set; } = [];
        public bool Wallpaper { get; set; }
        public string Date { get; set; } = "";
        public string Written { get; set; } = "";
        public Dictionary<string, string> To { get; set; } = [];
    }

    public static void Run(string dir)
    {
        using var s = typeof(Shared).Assembly.GetManifestResourceStream("exemples.json")!;
        var all = JsonSerializer.Deserialize<List<Example>>(s, Rules.Json)!;
        T.Check(all.Count > 100 && Profile.Builtins.Count == 4, $"{all.Count} exemples du Mac, {Profile.Builtins.Count} profils d'origine");
        var wrong = new List<string>();
        foreach (var e in all)
        {
            string name = Names.Nfc(e.Name), type = e.Folder ? e.To["type"] : Names.Ext(name);
            var written = Sorter.DateInName(name) ?? T.Day(e.Date);
            if (written.ToString("yyyy-MM-dd") != e.Written) wrong.Add($"{name} : date {written:yyyy-MM-dd} au lieu de {e.Written}");
            var x = new Entry("", name, type, e.Folder, 1, T.Day(e.Date), e.Hosts, e.Wallpaper, written);
            foreach (var p in Profile.Builtins)
            {
                string got = Sorter.Plan([x], p).FirstOrDefault()?.Folder ?? "reste", want = e.To.GetValueOrDefault(p.Id, "reste");
                if (got != want) wrong.Add($"{p.Id}, {name} → {got} au lieu de {want}");
            }
        }
        T.Check(wrong.Count == 0, "même rangement que sur Mac" + (wrong.Count == 0 ? "" : $" : {wrong.Count} écarts, dont {string.Join(" ; ", wrong.Take(8))}"));
        T.Check(Profile.Builtins.SelectMany(p => p.Shelves).All(x => x.Path.Length == 0 || Shelf.Clean(x.Path) == x.Path), "les dossiers des profils sont tous acceptés par Windows");
    }
}
