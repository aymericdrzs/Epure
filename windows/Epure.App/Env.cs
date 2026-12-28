using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Win32;

namespace Epure.Ui;

public sealed record Drive(string Path, string Label, long Used);

/// <summary>Tout ce qui vient de l'ordinateur. Le programme de contrôle le remplace par des dossiers factices.</summary>
public sealed class Env
{
    public required string Downloads { get; init; }
    public required string JournalPath { get; init; }
    public required ProfileStore Profiles { get; init; }
    public required Settings Settings { get; init; }
    /// <summary>Demande un ou plusieurs dossiers ; vide si on annule.</summary>
    public required Func<string, bool, string[]> Pick { get; init; }
    public required Func<List<Drive>> Drives { get; init; }
    public required Func<(long Total, long Free)> SystemDrive { get; init; }
    public required Action<string> Reveal { get; init; }
    public required Cleaner Cleaner { get; init; }
    /// <summary>Ouvre les réglages de stockage de Windows.</summary>
    public required Action OpenStorage { get; init; }
    public required Func<List<Listed>> Installed { get; init; }
    public required Leftovers Leftovers { get; init; }
    /// <summary>Ouvre le désinstalleur ; renvoie la raison s’il ne s’ouvre pas.</summary>
    public required Func<Listed, string?> StartUninstaller { get; init; }
    /// <summary>Ouvre la liste des apps dans les réglages de Windows.</summary>
    public required Action OpenApps { get; init; }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint flags, IntPtr token, out IntPtr path);

    /// <summary>Téléchargements peut avoir été déplacé sur un autre disque : c'est Windows qui sait.</summary>
    private static string DownloadsFolder()
    {
        try
        {
            SHGetKnownFolderPath(new Guid("374DE290-123F-4565-9164-39C4925E467B"), 0, IntPtr.Zero, out var p);
            try { if (Marshal.PtrToStringUni(p) is { Length: > 0 } s) return s; } finally { Marshal.FreeCoTaskMem(p); }
        }
        catch (Exception e) when (e is COMException or FileNotFoundException or DirectoryNotFoundException) { }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
    }

    public static Env Real()
    {
        var system = Path.GetPathRoot(Environment.GetFolderPath(Environment.SpecialFolder.Windows)) ?? @"C:\";
        return new Env
        {
            Downloads = DownloadsFolder(),
            JournalPath = Path.Combine(Path.GetDirectoryName(ProfileStore.DefaultPath)!, "dernier-rangement.json"),
            Profiles = new ProfileStore(ProfileStore.DefaultPath),
            Settings = new Settings(Path.Combine(Path.GetDirectoryName(ProfileStore.DefaultPath)!, "reglages.json")),
            Pick = (title, several) =>
            {
                var d = new OpenFolderDialog { Title = title, Multiselect = several };
                return d.ShowDialog() == true ? d.FolderNames : [];
            },
            Drives = () => [.. DriveInfo.GetDrives()
                .Where(d => d.DriveType is DriveType.Removable or DriveType.Fixed && !d.Name.Equals(system, StringComparison.OrdinalIgnoreCase) && d.IsReady && !Disk.IsGoogleDrive(d.Name))
                .Select(d => new Drive(d.Name, $"{(d.VolumeLabel.Length > 0 ? d.VolumeLabel : "Disque")} ({d.Name.TrimEnd('\\')})", d.TotalSize - d.TotalFreeSpace))],
            SystemDrive = () => { var d = new DriveInfo(system); return (d.TotalSize, d.AvailableFreeSpace); },
            Reveal = p => Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{p}\""))?.Dispose(),
            Cleaner = Cleaner.Real(),
            OpenStorage = () => Process.Start(new ProcessStartInfo("ms-settings:storagesense") { UseShellExecute = true })?.Dispose(),
            Installed = Programs.Installed, Leftovers = Leftovers.Real(), StartUninstaller = Programs.Start,
            OpenApps = () => Process.Start(new ProcessStartInfo("ms-settings:appsfeatures") { UseShellExecute = true })?.Dispose(),
        };
    }

    public bool IsDownloads(string p) => Path.GetFullPath(p).TrimEnd('\\').Equals(Path.GetFullPath(Downloads).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase);

    public void SaveJournal(Journal j)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(JournalPath)!);
        Disk.WriteSafely(JournalPath, JsonSerializer.SerializeToUtf8Bytes(j, Rules.Json));
    }
    public Journal? LastJournal()
    {
        try { return JsonSerializer.Deserialize<Journal>(File.ReadAllBytes(JournalPath), Rules.Json); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }
}

/// <summary>Mise en forme des textes affichés.</summary>
public static class Say
{
    /// <summary>Tailles comptées comme dans l'Explorateur de Windows (1 Go = 1 024 Mo).</summary>
    public static string Size(long n)
    {
        if (n < 1024) return $"{n} octets";
        string[] units = ["Ko", "Mo", "Go", "To"]; double v = n; var i = -1;
        do { v /= 1024; i++; } while (v >= 1000 && i < units.Length - 1);
        return $"{v.ToString(v >= 100 || i == 0 ? "0" : v >= 10 ? "0.#" : "0.##")} {units[i]}";
    }

    public static string Count(int n, string word) => $"{n:N0} {(n > 1 ? string.Join(" ", word.Split(' ').Select(w => w + "s")) : word)}";
    public static string Path(string folder) => folder.Replace("/", " › ");
    public static string Name(string path) { var n = System.IO.Path.GetFileName(path.TrimEnd('\\')); return n.Length > 0 ? n : path; }
    /// <summary>« Non déplacés (3) : … », cinq raisons au plus.</summary>
    public static string Left(List<string> errors) => $"Restés en place ({errors.Count}) :\n" + string.Join("\n", errors.Take(5)) + (errors.Count > 5 ? "\n…" : "");
}
