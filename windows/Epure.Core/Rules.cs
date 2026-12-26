using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Epure;

/// <summary>Un dossier de l'arborescence et ce qui doit y aller. « / » crée un sous-dossier.</summary>
public sealed class Shelf
{
    public string Path { get; set; } = "";
    public List<string> Exts { get; set; } = [];
    public List<string> Words { get; set; } = [];
    /// <summary>Accepte aussi les grandes images au format écran.</summary>
    public bool Wallpaper { get; set; }

    /// <summary>Chemin sûr sous Windows, ou null : ni « .. », ni chemin absolu, ni partie vide ou cachée.</summary>
    public static string? Clean(string s)
    {
        var parts = s.Split(['/', '\\'], StringSplitOptions.RemoveEmptyEntries).Select(p => p.Trim()).ToArray();
        if (parts.Length == 0 || parts.Any(p => p.Length == 0 || p.StartsWith('.'))) return null;
        return string.Join("/", parts.Select(Names.Safe));
    }
}

[JsonConverter(typeof(JsonStringEnumConverter<Kind>))]
public enum Kind
{
    /// <summary>Dossiers par type et mots-clés, « Autres » pour le reste.</summary>
    rules,
    /// <summary>Copie d'un disque : règle la plus précise d'abord, ce qui n'a pas de place reste où il est.</summary>
    mirror,
    /// <summary>La date d'abord ; seuls les types listés sont rangés.</summary>
    calendar,
}

public enum DateMode { None, Year, Month, Week }

/// <summary>Règles communes aux versions Mac et Windows, lues dans partage/regles.json.</summary>
public sealed class Rules
{
    public sealed class KindRule { public string Name { get; set; } = ""; public List<string> Exts { get; set; } = []; }
    public sealed class Known
    {
        public HashSet<string> Names { get; set; } = [];
        public List<string> Exts { get; set; } = [];
        public List<string> Words { get; set; } = [];
        public bool Type { get; set; }
        public bool Wallpaper { get; set; }
    }

    public HashSet<string> Images { get; set; } = [];
    public HashSet<string> Videos { get; set; } = [];
    public HashSet<string> Fonts { get; set; } = [];
    public HashSet<string> Raw { get; set; } = [];
    public HashSet<string> Projects { get; set; } = [];
    public HashSet<string> Partial { get; set; } = [];
    public HashSet<string> Leave { get; set; } = [];
    public List<KindRule> Kinds { get; set; } = [];
    public HashSet<string> ProjectExts { get; set; } = [];
    public HashSet<string> PackageExts { get; set; } = [];
    public List<string> Drafts { get; set; } = [];
    public string Machine { get; set; } = "";
    public string Sensitive { get; set; } = "";
    public string Card { get; set; } = "";
    public HashSet<string> Vague { get; set; } = [];
    [JsonPropertyName("known")] public List<Known> KnownFolders { get; set; } = [];
    public List<Profile> Builtins { get; set; } = [];

    /// <summary>Même écriture que sur Mac, pour échanger profils et journaux entre les deux.</summary>
    public static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static readonly Rules Shared = Load();

    private static Rules Load()
    {
        using var s = typeof(Rules).Assembly.GetManifestResourceStream("regles.json") ?? throw new InvalidOperationException("regles.json absent");
        return JsonSerializer.Deserialize<Rules>(s, Json) ?? throw new InvalidOperationException("regles.json illisible");
    }
}
