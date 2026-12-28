using System.Diagnostics;
using System.Text;
using Epure;
using Epure.Tests;

// Tests sur des dossiers factices : aucun fichier personnel n'est touché.
Console.OutputEncoding = Encoding.UTF8;
var tmp = Path.Combine(Disk.Real(Path.GetTempPath())!, "epure-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(tmp);
try
{
    foreach (var (name, test) in new (string, Action<string>)[]
             { ("commun", Shared.Run), ("tri", Sorting.Run), ("profils", Profiles.Run), ("doublons", Copies.Run), ("nettoyage", Cleaning.Run), ("désinstallation", Uninstalling.Run), ("windows", WindowsOnly.Run) })
        try { test(Path.Combine(tmp, name)); }
        catch (Exception e) { T.Check(false, $"{name} : arrêt inattendu, {e.GetType().Name} : {e.Message} {e.StackTrace?.Split('\n').FirstOrDefault(l => l.Contains("Epure"))?.Trim()}"); }
}
finally { try { Directory.Delete(@"\\?\" + tmp, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
Console.WriteLine(T.Failures == 0 ? $"TOUT PASSE ({T.Count} vérifications)" : $"{T.Failures} échec(s) sur {T.Count}");
if (T.OnGitHub) Console.WriteLine($"::notice title=Tests Windows::{T.Count - T.Failures} réussies, {T.Failures} échouées");
return T.Failures == 0 ? 0 : 1;

namespace Epure.Tests
{
    internal static class T
    {
        public static int Failures, Count;
        public static readonly bool OnGitHub = Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true";

        public static void Check(bool ok, string what)
        {
            Count++; Console.WriteLine((ok ? "ok    " : "ÉCHEC ") + what);
            if (ok) return;
            Failures++;
            if (OnGitHub) Console.WriteLine("::error title=Test::" + what.Replace("%", "%25").Replace("\r", "").Replace("\n", "%0A"));
        }

        public static void Same<K>(IEnumerable<K> got, IEnumerable<K> want, string what)
        {
            List<K> g = [.. got], w = [.. want];
            T.Check(g.SequenceEqual(w), g.SequenceEqual(w) ? what : $"{what} : en trop [{string.Join(", ", g.Except(w))}], manquants [{string.Join(", ", w.Except(g))}]");
        }

        public static string Put(string dir, string rel, int size = 100, byte value = 7, string? date = null, int? odd = null)
        {
            var p = Path.Combine(dir, rel.Replace('/', '\\'));
            Directory.CreateDirectory(Path.GetDirectoryName(p)!);
            var d = new byte[size]; Array.Fill(d, value);
            if (odd is { } o) d[o] ^= 0xFF;
            File.WriteAllBytes(p, d);
            if (date != null) File.SetLastWriteTime(p, Day(date));
            return p;
        }
        public static DateTime Day(string s) => DateTime.SpecifyKind(DateTime.ParseExact(s, "yyyy-MM-dd", null).AddHours(12), DateTimeKind.Local);

        public static List<string> Tree(string dir) =>
            [.. Directory.EnumerateFileSystemEntries(dir, "*", SearchOption.AllDirectories).Select(p => p[(dir.Length + 1)..].Replace('\\', '/')).Order(StringComparer.Ordinal)];

        public static Dictionary<string, string> Plan(string dir, Profile p) => Sorter.Plan(Sorter.Read(dir, p), p).ToDictionary(m => m.Entry.Name, m => m.Folder);

        public static int Command(string file, params string[] args)
        {
            using var p = Process.Start(new ProcessStartInfo(file, args) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true })!;
            p.StandardOutput.ReadToEnd(); p.WaitForExit(); return p.ExitCode;
        }
    }
}
