using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace Epure;

/// <summary>Accès aux fichiers : sans suivre les liens, sans télécharger du cloud, sans jamais remplacer.</summary>
public static class Disk
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(SafeFileHandle h, StringBuilder path, uint size, uint flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle h, out Info info);

#pragma warning disable CS0649, CS0169      // champs remplis par Windows
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct Info
    {
        public uint Attributes; public long Created, Accessed, Written;
        public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
    }
#pragma warning restore CS0649, CS0169

    /// <summary>Ouvre un fichier ou un dossier sans demander le droit de lire son contenu.</summary>
    private static SafeFileHandle Open(string p, bool follow)
        => CreateFileW(Long(p), 0, 7, IntPtr.Zero, 3, 0x02000000u | (follow ? 0u : 0x00200000u), IntPtr.Zero);

    /// <summary>Préfixe des chemins de plus de 260 caractères, pour les appels directs à Windows.</summary>
    private static string Long(string p)
    {
        var f = Path.GetFullPath(p);
        return f.StartsWith(@"\\", StringComparison.Ordinal) ? f : @"\\?\" + f;
    }

    /// <summary>Vrai chemin : liens suivis, noms courts « PROGRA~1 » dépliés, sans barre finale. Null s'il n'existe pas.</summary>
    public static string? Real(string p)
    {
        using var h = Open(p, true);
        if (h.IsInvalid) return null;
        var b = new StringBuilder(32768);
        var n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0);
        if (n == 0 || n >= b.Capacity) return null;
        var s = b.ToString();
        if (s.StartsWith(@"\\?\UNC\", StringComparison.Ordinal)) s = @"\\" + s[8..];
        else if (s.StartsWith(@"\\?\", StringComparison.Ordinal)) s = s[4..];
        return s.TrimEnd('\\');
    }

    /// <summary>Volume et numéro d'un fichier qui porte plusieurs noms (lien physique), sinon null.</summary>
    public static (uint Volume, ulong Index)? Shared(string p)
    {
        using var h = Open(p, false);
        return !h.IsInvalid && GetFileInformationByHandle(h, out var i) && i.Links > 1 ? (i.Volume, (ulong)i.IndexHigh << 32 | i.IndexLow) : null;
    }

    private static readonly string? Self = Environment.ProcessPath is { } p ? Real(p) : null;
    /// <summary>L'app en cours, ou un dossier qui la contient : la déplacer pendant qu'elle tourne la casserait.</summary>
    public static bool IsRunning(string p)
        => Self != null && Real(p) is { } r && (Self.Equals(r, StringComparison.OrdinalIgnoreCase) || Self.StartsWith(r + "\\", StringComparison.OrdinalIgnoreCase));

    public static bool IsLink(FileSystemInfo i)
    {
        try { return (i.Attributes & FileAttributes.ReparsePoint) != 0 && i.LinkTarget != null; }
        catch (IOException) { return true; } catch (UnauthorizedAccessException) { return true; }
    }

    /// <summary>Fichier OneDrive ou autre, présent seulement en ligne : le lire le téléchargerait.</summary>
    public static bool IsOnlineOnly(FileSystemInfo i) => ((int)i.Attributes & (0x1000 | 0x40000 | 0x400000)) != 0;

    /// <summary>Contenu direct d'un dossier, liens exclus. `denied` reçoit les dossiers que Windows refuse d'ouvrir.</summary>
    public static List<FileSystemInfo> Children(string dir, Action<string>? denied = null)
    {
        var all = new List<FileSystemInfo>();
        try { foreach (var i in new DirectoryInfo(dir).EnumerateFileSystemInfos()) if (!IsLink(i)) all.Add(i); }
        catch (UnauthorizedAccessException) { denied?.Invoke(dir); }
        catch (IOException) { denied?.Invoke(dir); }
        return all;
    }

    /// <summary>Tous les fichiers sous un dossier. `enter` décide des sous-dossiers à visiter.</summary>
    public static IEnumerable<FileInfo> Files(string dir, Func<DirectoryInfo, bool>? enter = null, Action<string>? denied = null)
    {
        var todo = new Stack<string>(); todo.Push(dir);
        while (todo.Count > 0)
            foreach (var i in Children(todo.Pop(), denied))
            {
                if (i is FileInfo f) yield return f;
                else if (i is DirectoryInfo d && (enter == null || enter(d))) todo.Push(d.FullName);
            }
    }

    /// <summary>Google Drive se présente comme un disque ordinaire : y ranger changerait le Drive en ligne, y lire téléchargerait tout.</summary>
    public static bool IsGoogleDrive(string path)
    {
        try
        {
            var root = Path.GetPathRoot(Path.GetFullPath(path)) ?? "";
            return root.Length == 3 && (new DriveInfo(root).VolumeLabel.Contains("Google Drive", StringComparison.OrdinalIgnoreCase) || Directory.Exists(root + ".shortcut-targets-by-id"));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { return false; }
    }

    public static bool Exists(string p) => File.Exists(p) || Directory.Exists(p);

    /// <summary>Un nom écrit « é » d'une façon peut être enregistré de l'autre sur le disque : renvoie celui qui existe.</summary>
    public static string Child(string dir, string name)
    {
        var p = Path.Combine(dir, name);
        if (Exists(p)) return p;
        foreach (var form in new[] { NormalizationForm.FormC, NormalizationForm.FormD })
            try { var q = Path.Combine(dir, name.Normalize(form)); if (Exists(q)) return q; } catch (ArgumentException) { }
        return p;
    }

    private static string Volume(string p)
    {
        var d = p;
        while (d != null && !Directory.Exists(d)) d = Path.GetDirectoryName(d);
        return (Path.GetPathRoot(Path.GetFullPath(d ?? p)) ?? "").ToUpperInvariant();
    }

    /// <summary>Déplace un fichier ou un dossier sans jamais remplacer. Renvoie un avertissement si l'original n'a pas pu être entièrement retiré.</summary>
    public static string? Move(string from, string to)
    {
        if (Exists(to)) throw new IOException("un élément du même nom existe déjà");
        var dir = Directory.Exists(from);
        if (!dir && !File.Exists(from)) throw new FileNotFoundException("introuvable");
        if (Volume(from) == Volume(to))
            try { if (dir) Directory.Move(from, to); else File.Move(from, to, false); return null; }
            catch (IOException e) when ((e.HResult & 0xFFFF) == 17) { }      // autre disque monté dans un dossier : on copie
        return Transfer(from, to, dir);
    }

    /// <summary>D'un disque à l'autre : copie sous un nom provisoire, vérification, puis seulement retrait de l'original.</summary>
    private static string? Transfer(string from, string to, bool dir)
    {
        var temp = to + ".epure-en-cours";
        if (Exists(temp)) throw new IOException("une copie interrompue existe déjà : " + Path.GetFileName(temp));
        try
        {
            if (dir) CopyTree(from, temp); else CopyFile(new FileInfo(from), temp);
            if (dir) Directory.Move(temp, to); else File.Move(temp, to, false);
        }
        catch
        {
            try { if (Directory.Exists(temp)) Remove(temp); else if (File.Exists(temp)) { File.SetAttributes(temp, FileAttributes.Normal); File.Delete(temp); } }
            catch (IOException) { } catch (UnauthorizedAccessException) { }
            throw;
        }
        try { if (dir) Remove(from); else { File.SetAttributes(from, FileAttributes.Normal); File.Delete(from); } return null; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return "copié, mais l’original n’a pas pu être entièrement retiré"; }
    }

    private static void CopyFile(FileInfo f, string to)
    {
        File.Copy(f.FullName, to, false);
        var c = new FileInfo(to);
        if (c.Length != f.Length) throw new IOException("copie incomplète");
        var readOnly = c.IsReadOnly;
        if (readOnly) c.IsReadOnly = false;
        c.CreationTimeUtc = f.CreationTimeUtc; c.LastWriteTimeUtc = f.LastWriteTimeUtc;
        if (readOnly) c.IsReadOnly = true;
    }

    private static void CopyTree(string from, string to)
    {
        var source = new DirectoryInfo(from);
        Directory.CreateDirectory(to);
        foreach (var i in source.EnumerateFileSystemInfos())        // sans filtre : un oubli serait une perte
        {
            if (IsLink(i)) throw new IOException($"contient un lien ({i.Name}), à déplacer vous-même");
            var t = Path.Combine(to, i.Name);
            if (i is DirectoryInfo) CopyTree(i.FullName, t); else CopyFile((FileInfo)i, t);
        }
        Directory.SetCreationTimeUtc(to, source.CreationTimeUtc); Directory.SetLastWriteTimeUtc(to, source.LastWriteTimeUtc);
    }

    /// <summary>Retire un dossier dont la copie est vérifiée, fichiers en lecture seule compris.</summary>
    private static void Remove(string dir)
    {
        foreach (var i in new DirectoryInfo(dir).EnumerateFileSystemInfos("*", SearchOption.AllDirectories).ToList())
            if ((i.Attributes & FileAttributes.ReadOnly) != 0) i.Attributes &= ~FileAttributes.ReadOnly;
        Directory.Delete(dir, true);
    }

    /// <summary>Écriture en deux temps : l'ancien fichier reste entier si l'ordinateur s'arrête.</summary>
    public static void WriteSafely(string path, byte[] data)
    {
        var temp = path + ".tmp";
        using (var f = new FileStream(temp, FileMode.Create, FileAccess.Write, FileShare.None)) { f.Write(data); f.Flush(true); }
        File.Move(temp, path, true);
    }
}
