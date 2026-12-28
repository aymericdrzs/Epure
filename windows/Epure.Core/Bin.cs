using System.Runtime.InteropServices;

namespace Epure;

/// <summary>La corbeille. Les tests en fournissent une fausse.</summary>
public interface IBin
{
    (long Size, long Count) Measure();
    /// <summary>Vide la corbeille, sans retour possible.</summary>
    void Empty();
    /// <summary>Envoie un fichier ou un dossier à la corbeille. Faux s'il est resté en place.</summary>
    bool Send(string path);
}

/// <summary>La corbeille de Windows, tous disques confondus.</summary>
public sealed class WindowsBin : IBin
{
    [StructLayout(LayoutKind.Sequential)]
    private struct State { public int Bytes; public long Size, Count; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct Operation
    {
        public IntPtr Window; public uint Action;
        [MarshalAs(UnmanagedType.LPWStr)] public string From;
        [MarshalAs(UnmanagedType.LPWStr)] public string? To;
        public ushort Flags; [MarshalAs(UnmanagedType.Bool)] public bool Aborted;
        public IntPtr Names; [MarshalAs(UnmanagedType.LPWStr)] public string? Title;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern int SHQueryRecycleBinW(string? root, ref State s);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern int SHEmptyRecycleBinW(IntPtr window, string? root, uint flags);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern int SHFileOperationW(ref Operation o);

    public (long Size, long Count) Measure()
    {
        var s = new State { Bytes = Marshal.SizeOf<State>() };
        return SHQueryRecycleBinW(null, ref s) == 0 ? (s.Size, s.Count) : (0, 0);
    }

    public void Empty()
    {
        if (Measure().Count == 0) return;
        var r = SHEmptyRecycleBinW(IntPtr.Zero, null, 1 | 2 | 4);       // sans question, sans fenêtre, sans son
        if (r != 0 && Measure().Count > 0) throw new IOException("Windows n’a pas pu la vider entièrement");
    }

    public bool Send(string path)
    {
        // 0x4000 : si la corbeille ne peut pas le recevoir, Windows demande avant de supprimer pour de bon.
        var o = new Operation { Action = 3, From = path + "\0", Flags = 0x4000 | 0x0400 | 0x0040 | 0x0010 | 0x0004 };
        return SHFileOperationW(ref o) == 0 && !o.Aborted && !Disk.Exists(path);
    }
}
