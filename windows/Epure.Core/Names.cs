using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Epure;

/// <summary>Comparaison et écriture des noms de fichiers.</summary>
public static class Names
{
    /// <summary>« é » s'écrit de deux façons selon les disques : une seule ici.</summary>
    public static string Nfc(string s)
    {
        try { return s.Normalize(NormalizationForm.FormC); } catch (ArgumentException) { return s; }   // nom abîmé, laissé tel quel
    }

    /// <summary>Forme de comparaison : écriture unique, minuscules.</summary>
    public static string Low(string s) => Nfc(s).ToLowerInvariant();

    private static bool Inside(char c) => char.IsLetterOrDigit(c) || char.IsNumber(c)
        || char.GetUnicodeCategory(c) is UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark;

    public static List<string> Tokens(string s)
    {
        var all = new List<string>(); var now = new StringBuilder();
        foreach (var c in s)
        {
            if (Inside(c)) now.Append(c);
            else if (now.Length > 0) { all.Add(now.ToString()); now.Clear(); }
        }
        if (now.Length > 0) all.Add(now.ToString());
        return all;
    }

    /// <summary>Sans accents, en minuscules.</summary>
    public static string Plain(string s)
    {
        string d;
        try { d = s.Replace('’', '\'').Normalize(NormalizationForm.FormD); } catch (ArgumentException) { return s.ToLowerInvariant(); }
        var b = new StringBuilder(d.Length);
        foreach (var c in d) if (char.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) b.Append(c);
        return b.ToString().Normalize(NormalizationForm.FormC).ToLowerInvariant();
    }

    /// <summary>Sans accents ni ponctuation : « Capture_d’écran-2 » → « capture d ecran 2 ».</summary>
    public static string Spaced(string s) => string.Join(" ", Tokens(Plain(s)));

    /// <summary>« meme » ne doit pas trouver « même » : l'accent n'est ignoré que si le mot-clé en porte un.</summary>
    public static bool Matches(string word, string name, IReadOnlyCollection<string> hosts)
    {
        var w = Low(word);
        if (w.Length == 0) return false;
        if (w.Any(c => !Inside(c))) return $" {Spaced(name)} ".Contains($" {Spaced(w)} ", StringComparison.Ordinal);
        if (hosts.Contains(w)) return true;
        var tokens = Tokens(name.ToLowerInvariant());
        if (tokens.Contains(w)) return true;
        var p = Plain(w);
        return p != w && tokens.Any(t => Plain(t) == p);
    }

    /// <summary>Extension en minuscules, sans le point ; vide pour « .cache » ou « nom. ».</summary>
    public static string Ext(string name)
    {
        var i = name.LastIndexOf('.');
        return i <= 0 || i == name.Length - 1 ? "" : name[(i + 1)..].ToLowerInvariant();
    }

    private static readonly Regex Reserved = new(@"^(con|prn|aux|nul|com[0-9¹²³]|lpt[0-9¹²³])(\..*)?$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    /// <summary>Nom de dossier accepté par Windows : un profil venu d'un Mac peut contenir « ? » ou « : ».</summary>
    public static string Safe(string part)
    {
        var b = new StringBuilder(part.Length);
        foreach (var c in part) b.Append(c < 32 || "<>:\"/\\|?*".Contains(c) ? '-' : c);
        var s = b.ToString().TrimEnd(' ', '.');
        return s.Length == 0 ? "_" : Reserved.IsMatch(s) ? "_" + s : s;
    }

    /// <summary>Ordre de l'Explorateur : « 2 » avant « 10 », sans tenir compte des majuscules.</summary>
    public static int Natural(string a, string b)
    {
        var c = CultureInfo.GetCultureInfo("fr-FR").CompareInfo.Compare(a, b, CompareOptions.IgnoreCase | CompareOptions.NumericOrdering);
        return c != 0 ? c : string.CompareOrdinal(a, b);
    }
}
