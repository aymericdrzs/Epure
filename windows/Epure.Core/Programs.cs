using System.ComponentModel;
using System.Diagnostics;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace Epure;

/// <summary>Un logiciel tel que Windows le déclare.</summary>
public sealed record Listed(string Id, string Name, string Publisher = "", string Folder = "", string Command = "", string Icon = "", long Size = 0, bool Msi = false);

public enum ProgramKind { App, Game, Shared }

public sealed record Software(Listed Listed, ProgramKind Kind, string? Folder, long Size);

/// <summary>Liste des logiciels et lancement de leur désinstalleur. Ne supprime rien.</summary>
public static partial class Programs
{
    /// <summary>Déclaration d’Épure par son installateur (AppId dans Epure.iss) : elle ne se propose pas elle-même.</summary>
    public const string Self = "{8D2B6E0C-3B0F-4C57-9E43-6A1F0C5D7E21}_is1";

    // Lecture

    public static List<Listed> Installed()
    {
        var all = new List<Listed>();
        foreach (var (hive, view, tag) in new[] { (RegistryHive.LocalMachine, RegistryView.Registry64, "M64"), (RegistryHive.LocalMachine, RegistryView.Registry32, "M32"), (RegistryHive.CurrentUser, RegistryView.Default, "U") })
        {
            using var root = RegistryKey.OpenBaseKey(hive, view); using var list = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall");
            foreach (var n in (list?.GetSubKeyNames() ?? []).Where(n => n != Self))
                try
                {
                    using var k = list!.OpenSubKey(n); if (k == null) continue;
                    string S(string v) => (k.GetValue(v) as string ?? "").Trim(); bool On(string v) => k.GetValue(v) is int and not 0;
                    if (S("DisplayName").Length == 0 || S("UninstallString").Length == 0 || On("SystemComponent") || On("NoRemove") || S("ParentKeyName").Length > 0) continue;
                    all.Add(new Listed(tag + "\\" + n, S("DisplayName"), S("Publisher"), S("InstallLocation").Trim('"').Replace('/', '\\').TrimEnd('\\'), S("UninstallString"), S("DisplayIcon"), k.GetValue("EstimatedSize") is int kb and > 0 ? kb * 1024L : 0, On("WindowsInstaller")));
                }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { }
        }
        return all;
    }

    [GeneratedRegex(@"\b(redistributable|runtime|sdk|drivers?|pilotes?|framework|webview|bonjour|npcap|winfsp|gameinput|license support|xbox service|compatibility fix)\b|^microsoft (\.net|edge|asp\.net)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex SharedName();
    [GeneratedRegex(@"steam://uninstall/|com\.epicgames\.launcher://|--uninstall-product=(?!riot_client)", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex GameCommand();
    [GeneratedRegex(@"\\steamapps\\common\\|\\gog galaxy\\games\\|\\gog games\\|\\epic games\\(?!launcher)", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex GameFolder();

    public static ProgramKind KindOf(Listed e)
        => GameCommand().IsMatch(e.Command) || GameFolder().IsMatch(e.Folder + "\\") ? ProgramKind.Game : SharedName().IsMatch(e.Name) ? ProgramKind.Shared : ProgramKind.App;

    /// <summary>Le dossier déclaré, s'il n'est qu'à ce logiciel : plusieurs apps Adobe déclarent « C:\Software Files\Adobe ».</summary>
    public static string? OwnFolder(Listed e, IEnumerable<Listed> all)
    {
        var f = e.Folder;
        if (!Path.IsPathFullyQualified(f) || f.Split('\\', StringSplitOptions.RemoveEmptyEntries).Length < 3 || !Directory.Exists(f)) return null;
        return all.Any(o => o.Id != e.Id && (o.Folder + "\\").StartsWith(f + "\\", StringComparison.OrdinalIgnoreCase)) ? null : f;
    }

    /// <summary>Du plus lourd au plus léger, par catégorie. Mesure le dossier de ceux qui ne disent pas leur taille.</summary>
    public static List<Software> List(List<Listed> all, CancellationToken stop = default)
        => [.. all.Select(e => { var f = OwnFolder(e, all); return new Software(e, KindOf(e), f, e.Size > 0 && KindOf(e) != ProgramKind.Game ? e.Size : f != null ? Cleaner.Look(f, stop).Size : e.Size); })
            .OrderBy(p => p.Kind).ThenByDescending(p => p.Size).ThenBy(p => p.Listed.Name, StringComparer.CurrentCultureIgnoreCase)];

    // Lancement

    /// <summary>Sépare le programme de ses options. `exists` permet de comprendre « C:\Software Files\x.exe /S » écrit sans guillemets.</summary>
    public static (string File, string Arguments)? Split(string command, Func<string, bool> exists)
    {
        var c = Environment.ExpandEnvironmentVariables(command.Trim()); string file, rest;
        if (c.StartsWith('"'))
        {
            var end = c.IndexOf('"', 1); if (end < 2) return null;
            file = c[1..end]; rest = c[(end + 1)..].Trim();
        }
        else
        {
            var cut = Regex.Matches(c, @"\.exe(?=\s|$)", RegexOptions.IgnoreCase).Select(m => m.Index + 4).Cast<int?>().FirstOrDefault(i => exists(c[..i!.Value])) ?? (c.IndexOf(' ') is > 0 and var s ? s : c.Length);
            file = c[..cut]; rest = c[cut..].Trim();
        }
        var name = Path.GetFileNameWithoutExtension(file).ToLowerInvariant();
        if (!Path.IsPathFullyQualified(file))
        {
            // Sans chemin, seulement les outils de Windows : un autre programme du même nom pourrait se glisser à leur place.
            if (Path.GetFileName(file) != file) return null;
            if (name is "msiexec" or "rundll32") file = Path.Combine(Environment.SystemDirectory, name + ".exe");
            else if (name == "winget") file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Microsoft\WindowsApps\winget.exe");
            else return null;
        }
        else if (!exists(file)) return null;
        // « /I » ouvre la réparation : « /X » désinstalle, et Windows demande toujours confirmation.
        if (name == "msiexec") rest = Regex.Replace(rest, @"^/I(?=\s*\{)", "/X", RegexOptions.IgnoreCase);
        return (file, rest);
    }

    /// <summary>Ouvre le désinstalleur. Renvoie la raison si rien ne s'est ouvert.</summary>
    public static string? Start(Listed e)
    {
        if (Split(e.Command, File.Exists) is not var (file, arguments)) return "Son désinstalleur est introuvable. Essayez depuis les réglages de Windows.";
        try { Process.Start(new ProcessStartInfo(file, arguments) { UseShellExecute = true })?.Dispose(); return null; }
        catch (Win32Exception x) when (x.NativeErrorCode == 1223) { return "Vous avez refusé l’autorisation demandée par Windows."; }
        catch (Exception x) when (x is Win32Exception or IOException) { return "Windows n’a pas pu ouvrir son désinstalleur : " + x.Message; }
    }
}
