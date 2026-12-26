using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using Epure.Ui;
using static Epure.Rendus.Program;

namespace Epure.Rendus;

/// <summary>Essaie le fichier remis aux gens, tel quel : lancé depuis une clé, piloté de l'extérieur comme par un lecteur d'écran.
/// Il range le vrai dossier Téléchargements : seulement sur les machines jetables de GitHub.</summary>
internal static class Essai
{
    private static Process app = null!;
    private static AutomationElement window = null!;
    private static string output = "";

    private static bool Until(Func<bool> done, double max = 15)
    {
        for (var end = DateTime.Now.AddSeconds(max); DateTime.Now < end; Thread.Sleep(100))
            try { if (done()) return true; } catch (ElementNotAvailableException) { }
        return false;
    }
    private static AutomationElement? Find(ControlType type, Func<string, bool> name)
        => window.FindAll(TreeScope.Descendants, new AndCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, type), new PropertyCondition(AutomationElement.IsEnabledProperty, true)))
            .Cast<AutomationElement>().FirstOrDefault(e => name(e.Current.Name));
    private static bool Shows(string s) => Until(() => Find(ControlType.Text, n => n.Contains(s)) != null);

    private static void Click(string text, string end = "")
    {
        AutomationElement? b = null;
        if (!Until(() => (b = Find(ControlType.Button, n => end.Length > 0 ? n.StartsWith(text) && n.EndsWith(end) : n == text)) != null)) { var seen = window.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button)).Cast<AutomationElement>().Select(e => e.Current.Name); throw new InvalidOperationException($"bouton « {text} » introuvable parmi {string.Join(" | ", seen)}"); }
        ((InvokePattern)b!.GetCurrentPattern(InvokePattern.Pattern)).Invoke(); Thread.Sleep(300);
    }

    private static void Choose(string list, string item)
    {
        var l = window.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.NameProperty, list)) ?? throw new InvalidOperationException($"liste « {list} » introuvable");
        ((ExpandCollapsePattern)l.GetCurrentPattern(ExpandCollapsePattern.Pattern)).Expand(); AutomationElement? i = null; List<string> all = [];
        if (!Until(() =>
            {
                var items = l.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.ListItem)).Cast<AutomationElement>().ToList();
                all = items.ConvertAll(e => e.Current.Name); return (i = items.Find(e => e.Current.Name.StartsWith(item))) != null;
            }, 6)) throw new InvalidOperationException($"« {item} » absent de {string.Join(" | ", all)}");
        ((SelectionItemPattern)i!.GetCurrentPattern(SelectionItemPattern.Pattern)).Select(); Thread.Sleep(300);
        try { ((ExpandCollapsePattern)l.GetCurrentPattern(ExpandCollapsePattern.Pattern)).Collapse(); } catch (Exception e) when (e is InvalidOperationException or ElementNotEnabledException or ElementNotAvailableException) { }
    }

    /// <summary>Une app oubliée ouverte bloquerait la machine de test.</summary>
    internal static void Kill() { try { if (app is { HasExited: false }) app.Kill(); } catch (InvalidOperationException) { } }

    private static double Launch(string exe)
    {
        var clock = Stopwatch.StartNew();
        app = Process.Start(new ProcessStartInfo(exe) { UseShellExecute = false, Environment = { ["DOTNET_ROOT"] = "" } })!;
        if (!Until(() => { app.Refresh(); return app.HasExited || app.MainWindowHandle != 0; }, 40) || app.HasExited) throw new InvalidOperationException("l'app ne s'ouvre pas");
        var seconds = clock.Elapsed.TotalSeconds; window = AutomationElement.FromHandle(app.MainWindowHandle);
        Check(Shows("Que voulez-vous faire"), $"accueil affiché depuis {Path.GetPathRoot(exe)}");
        Check(window.Current.BoundingRectangle.Top >= SystemParameters.WorkArea.Top, $"barre de titre visible (haut de la fenêtre à {window.Current.BoundingRectangle.Top:0})");
        return seconds;
    }
    private static void Close()
    {
        app.CloseMainWindow();
        if (!app.WaitForExit(8000)) { app.Kill(); Check(false, "l'app reste ouverte après fermeture"); }
        Check(Process.GetProcessesByName(app.ProcessName).Length == 0, "rien ne reste en arrière-plan");
    }

    public static void Run(string exe, string images)
    {
        if (!OnGitHub) { Check(false, "cet essai range le vrai dossier Téléchargements : il ne se lance que sur GitHub"); return; }
        output = images; var key = Path.GetPathRoot(Path.GetFullPath(exe))!; var downloads = Env.Real().Downloads; Directory.CreateDirectory(downloads);
        Put(downloads, "Facture internet 2026-03-14.pdf", 184_000); Put(downloads, "photo de vacances.jpg", 380_000); Put(downloads, "notes.txt", 2000); Put(downloads, "Typo Libre/a.otf", 80_000);
        Put(key, "Vidéos/vacances.mp4", 8_000_000, 1); Put(key, "a supprimer/vacances.mp4", 8_000_000, 1); Put(key, "Documents/rapport.pdf", 1_800_000, 8);

        var drives = Env.Real().Drives().ConvertAll(d => d.Path);
        Check(drives.Contains(key) && !drives.Contains(@"V:\") && Directory.Exists(@"V:\") && !Sorter.CanSort(@"V:\") && Sorter.CanSort(key), $"disque nommé Google Drive jamais proposé ({string.Join(" ", drives)})");

        // Depuis la clé, sans se servir du .NET installé sur la machine
        var first = Launch(exe); Thread.Sleep(4000); app.Refresh();
        Check(!app.Modules.Cast<ProcessModule>().Any(m => m.FileName.Contains(@"\dotnet\", StringComparison.OrdinalIgnoreCase)), "l'app se suffit à elle-même"); Photo("essai-accueil");
        var cpu = app.TotalProcessorTime.TotalSeconds; Thread.Sleep(8000); app.Refresh();
        double idle = (app.TotalProcessorTime.TotalSeconds - cpu) / 8 * 100, own = app.PrivateMemorySize64 / 1048576.0, all = app.WorkingSet64 / 1048576.0;
        Check(idle < 1, $"au repos : {idle:0.0} % d'un processeur");
        Sort(downloads); Photo("essai-ranger"); Undo(downloads);

        Click("Accueil"); Click("Disque dur. Voir son contenu, ses doublons, et le ranger"); Choose("Disque ou dossier", "CLE (U:)"); Check(Shows("CLE (U:)"), "la clé exFAT est proposée"); Click("Analyser"); Check(Shows("Par type"), "contenu de la clé");
        var full = Tree(key); Click("Chercher les doublons"); Click("Mettre 1 doublon de côté"); Click("Mettre de côté"); Check(Shows("1 doublon mis de côté"), "doublon mis de côté");
        Check(File.Exists(Path.Combine(key, "_À vérifier", "Doublons", "a supprimer", "vacances.mp4")), "déplacé sur la clé"); Click("OK"); Photo("essai-disque");
        Click("Remettre les doublons"); Click("Remettre en place"); Check(Shows("Doublons remis en place"), "doublon remis"); Click("OK"); Check(Tree(key).SequenceEqual(full), "clé revenue à l'identique"); Close();

        // Depuis Téléchargements, comme après un téléchargement : l'app ne doit pas se ranger elle-même
        var here = Path.Combine(downloads, Path.GetFileName(exe)); File.Copy(exe, here, true); var second = Launch(here);
        Sort(downloads); Check(File.Exists(here), "l'app reste à sa place"); Undo(downloads); Click("Accueil"); Click("Disque dur. Voir son contenu, ses doublons, et le ranger"); Choose("Disque ou dossier", "CLE (U:)"); Check(Shows("Prêt à analyser"), "et continue de marcher"); Close();

        // Erreur imprévue : son dossier de réglages est impossible à créer
        var data = Path.GetDirectoryName(ProfileStore.DefaultPath)!; if (Directory.Exists(data)) Directory.Delete(data, true);
        File.WriteAllText(data, ""); Launch(here); Click("Ranger Téléchargements");
        Shows("à ranger"); Choose("Profil de rangement", "Études");
        var told = Until(() => Find(ControlType.Text, n => n.Contains("a rencontré un problème")) != null); Check(told, "une erreur imprévue s'explique");
        if (told) { Console.WriteLine($"::notice title=Message d'erreur::{Find(ControlType.Text, n => n.Contains("a rencontré un problème"))!.Current.Name.Replace("\r", "").Replace("\n", "%0A")}"); Photo("essai-erreur"); Click("OK"); }
        Check(app.WaitForExit(8000), "puis l'app se ferme"); if (!app.HasExited) app.Kill();
        File.Delete(data); File.Delete(here);

        var left = new DirectoryInfo(Path.Combine(Path.GetTempPath(), ".net")); var size = left.Exists ? left.EnumerateFiles("*", SearchOption.AllDirectories).Sum(f => f.Length) / 1048576.0 : 0;
        Console.WriteLine($"::notice title=Mesures::{new FileInfo(exe).Length / 1048576.0:0} Mo, ouverte en {first:0.0} s la première fois puis {second:0.0} s, {own:0} Mo privés, {all:0} Mo en tout, {idle:0.0} % au repos, {size:0} Mo dans les fichiers temporaires");
    }

    private static List<string> before = [];
    private static void Sort(string downloads)
    {
        before = Tree(downloads); Click("Ranger Téléchargements"); Click("Ranger ", "éléments"); Click("Ranger"); Check(Shows("éléments rangés"), "Téléchargements rangé");
        Check(File.Exists(Path.Combine(downloads, "Important", "Facture internet 2026-03-14.pdf")) && File.Exists(Path.Combine(downloads, "Typographies", "Typo Libre", "a.otf")), "fichiers à leur nouvelle place"); Click("OK");
    }
    private static void Undo(string downloads)
    {
        Click("Annuler le dernier rangement"); Click("Remettre en place"); Check(Shows("Rangement annulé"), "rangement annulé"); Click("OK"); Check(Tree(downloads).SequenceEqual(before), "Téléchargements revenu à l'identique");
    }

    [DllImport("user32.dll")] private static extern IntPtr GetDC(IntPtr w);
    [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr w, IntPtr dc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int w, int h);
    [DllImport("gdi32.dll")] private static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")] private static extern bool BitBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int fx, int fy, int op);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr o);

    /// <summary>Photo de l'écran à l'endroit de la fenêtre : ce qu'on voit vraiment, barre de titre comprise.</summary>
    internal static void Photo(string name)
    {
        if (window == null) return;
        Thread.Sleep(700); var r = window.Current.BoundingRectangle; int w = (int)r.Width, h = (int)r.Height;
        IntPtr screen = GetDC(0), dc = CreateCompatibleDC(screen), bitmap = CreateCompatibleBitmap(screen, w, h), old = SelectObject(dc, bitmap);
        BitBlt(dc, 0, 0, w, h, screen, (int)r.X, (int)r.Y, 0x40CC0020); SelectObject(dc, old);
        var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(Imaging.CreateBitmapSourceFromHBitmap(bitmap, 0, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions())));
        DeleteObject(bitmap); DeleteDC(dc); _ = ReleaseDC(0, screen);
        using var f = File.Create(Path.Combine(output, name + ".png")); e.Save(f);
    }
}
